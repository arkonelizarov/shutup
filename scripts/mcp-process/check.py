"""Drives the stand-in from main.swift as Claude Code would, and checks what is left. Run by scripts/test-mcp-process.sh."""
import json, os, plistlib, signal, subprocess, sys, time

work = sys.argv[1]
program = os.path.join(work, "mcp-process")
failures = []


def check(condition, what):
    print(("ok   " if condition else "FAIL ") + what)
    if not condition:
        failures.append(what)


def message(id, method, params=None):
    body = {"jsonrpc": "2.0", "id": id, "method": method}
    if params is not None:
        body["params"] = params
    return (json.dumps(body) + "\n").encode()


START = message(1, "initialize", {"protocolVersion": "2025-11-25", "capabilities": {}, "clientInfo": {"name": "check", "version": "1"}})


def call(id, arguments):
    return message(id, "tools/call", {"name": "add_exceptions", "arguments": arguments})


def start():
    return subprocess.Popen([program, "--mcp"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE)


def workers():
    found = subprocess.run(["pgrep", "-f", program + " --mcp"], capture_output=True, text=True).stdout.split()
    return [int(pid) for pid in found]


def wait_gone(limit=20):
    end = time.time() + limit
    while time.time() < end:
        if not workers():
            return True
        time.sleep(0.1)
    return False


def only_protocol(out, what):
    lines = [line for line in out.decode(errors="replace").split("\n") if line]
    fine = all(json.loads(line).get("jsonrpc") == "2.0" for line in lines)
    check(fine, what + ": stdout holds only protocol messages")
    return [json.loads(line) for line in lines]


def exceptions(folder):
    """The saved list, or None if the file is not whole."""
    path = os.path.join(folder, "settings.plist")
    if not os.path.exists(path):
        return []
    try:
        return json.loads(plistlib.load(open(path, "rb"))["exceptions"])
    except Exception:
        return None


def extra(folder):
    return sorted(set(os.listdir(folder)) - {"settings.plist", "settings.lock"}) if os.path.isdir(folder) else []


# 1. SIGKILL of the first process, before the work begins and in the middle of it, then Claude closes the input.
for case, wait in (("killed before it began", 600), ("killed while adding", 0)):
    folder = os.path.join(work, "kill-" + str(wait))
    process = start()
    process.stdin.write(START + call(2, {"folder": folder, "count": 20, "name": "k", "wait": wait, "pause": 30}))
    process.stdin.flush()
    time.sleep(0.3)
    process.kill()
    process.stdin.close()
    check(wait_gone(), case + ": the second process ends")
    saved = exceptions(folder)
    check(saved is not None and not extra(folder), case + ": the list is whole, no temporary file (%s saved)" % (len(saved) if saved is not None else "?"))

# 2. The input closes while an action runs: the call is answered, it stops between two whole exceptions, the next never begins.
folder = os.path.join(work, "closed")
process = start()
process.stdin.write(START + call(2, {"folder": folder, "count": 5, "name": "a", "wait": 200})
                    + call(3, {"folder": folder, "count": 5, "name": "b"}))
process.stdin.close()
out, err = process.communicate(timeout=60)
answers = only_protocol(out, "input closed")
check([answer.get("id") for answer in answers] == [1, 2], "input closed: the call that had begun is answered, the next one never begins")
saved = exceptions(folder) or []
check(len(saved) <= 5 and all(app["name"].startswith("a-") for app in saved) and not extra(folder),
      "input closed: only whole exceptions of the first call, none of the second (%d saved)" % len(saved))
check(wait_gone(), "input closed: the second process ends")

# 3. SIGINT, then SIGTERM after 100 ms, as Claude Code does: nothing is left half written.
folder = os.path.join(work, "signals")
process = start()
process.stdin.write(START + call(2, {"folder": folder, "count": 20, "name": "s", "wait": 100, "pause": 30}))
process.stdin.flush()
time.sleep(0.3)
process.send_signal(signal.SIGINT)
time.sleep(0.1)
process.send_signal(signal.SIGTERM)
time.sleep(0.4)
process.kill()
process.stdin.close()
check(wait_gone(), "signals: the second process ends")
check(exceptions(folder) is not None and not extra(folder), "signals: the list is whole, no temporary file")

# 4. Three writers of one list at once, as two programs for Claude and the open window would be. Claude keeps the input
# open until it has the answer.
folder = os.path.join(work, "writers")
processes = [start() for _ in range(3)]
for number, process in enumerate(processes):
    process.stdin.write(START + call(2, {"folder": folder, "count": 40, "name": "w%d" % number}))
    process.stdin.flush()
added = 0
for number, process in enumerate(processes):
    lines = [process.stdout.readline() for _ in range(2)]
    process.stdin.close()
    rest, err = process.communicate(timeout=120)
    for answer in only_protocol(b"".join(lines) + rest, "writer %d" % number):
        added += answer.get("result", {}).get("structuredContent", {}).get("added", 0)
saved = exceptions(folder) or []
check(added == 120 and len(saved) == 120 and len({app["id"] for app in saved}) == 120,
      "three writers: all 120 exceptions are kept (%d answered, %d in the list)" % (added, len(saved)))
check(not extra(folder), "three writers: no temporary file")

# 5. Nothing but protocol on stdout, whatever comes in.
process = start()
noise = START + b"not json\n" + bytes(range(256)) + b"\n" + b"\xff\xfe\n" + b"[]\n" + b"{\"jsonrpc\":\"2.0\",\"id\":9,\"method\":\"tools/list\"}\n"
out, err = process.communicate(noise, timeout=30)
only_protocol(out, "noise")

print("%d failed" % len(failures) if failures else "all passed")
sys.exit(1 if failures else 0)
