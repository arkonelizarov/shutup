# Development

You need Xcode and `brew install xcodegen`. Put your team into `Config/Local.xcconfig` (see `Config/Signing.xcconfig`).

| Command | What it does |
| --- | --- |
| `scripts/build.sh` | Builds the app. Add `--install` to copy it to Applications, `--unsigned` to build without an Apple account. |
| `scripts/build.sh --test` | Runs the tests. They use made-up settings and open no apps. |
| `scripts/test-mcp-process.sh` | Runs the `--mcp` processes for real, with a stand-in program in a temporary folder: ended by force, by signals and by a closed input, and three writers of one list at once. Touches nothing of Shutup's. |
| `scripts/screenshot.sh OUTPUT.png` | Draws the window off screen. |
| `scripts/build.sh --release` | Signs, notarizes and writes `build/Shutup.dmg`, which people download, and `build/Shutup.zip`, which updates use. Both hold the same app, and a release needs both. Keep `symbols/<build number>`: only with it can a crash report be read. |

**Versions.** A version is written with its build number in brackets, as Apple does: `1.0.0 (4)`. That is how the app shows it and how a
release is named on GitHub, `Shutup 1.0.0 (4)`. The tag and the files have no brackets: `v1.0.0`, `Shutup.dmg`, `Shutup.zip`. The build number
(`CURRENT_PROJECT_VERSION` in `project.yml`) is the release's place among all releases on GitHub: every release adds exactly 1, and the number
never starts again.

## Architecture

Shutup is one app in the menu bar, with the person's own rights. It has no helper and no libraries of others.

```mermaid
flowchart LR
    Login["macOS at login"] -- starts --> App["Shutup.app<br>the person's own rights"]
    App -- "opens and hides" --> Apps["The person's apps"]
    App -- "ApplePersistence" --> Setting["Setting of macOS"]
    App <-- "switches, exceptions, open apps" --> Store["Shutup's settings"]
    App -- "new releases" --> GitHub
    Claude["Claude"] -- "starts, stdin and stdout" --> Mode["Shutup --mcp<br>no window, no icon"]
    Mode -- "switch and exceptions, under a lock" --> Store
    Mode -- "ApplePersistence" --> Setting
    Mode -. "read again, update now: no content" .-> App
```

**Parts.** The window knows `AppModel`, `AppModel` knows the core, and the core knows neither.

| Part | What it does |
| --- | --- |
| `ShutupApp`, `MenuWindow`, `PanelView` | The icon, the window and what is in it |
| `AppModel` | The switches, the exceptions and the messages |
| `OpenApps`, `QuietStart` | Write down the open apps; open and hide them after login |
| `OneCopy` | Lets only the copy that was started last run, for example not also one from Downloads |
| `Updater` | Looks for a new version and installs it. `UpdateSteps` are the one way to install, for the app and for Claude |
| `ClaudeMode` | Shutup as Claude starts it, with `--mcp` |
| `ShutupCore/MCP.swift` | The protocol, the same file in every Superdone app written in Swift |
| `ClaudeTools`, `ClaudeSettings`, `ClaudeUpdate` | The tools Claude sees, and what they do |
| `Sources/ShutupCore` | Everything that can be decided and tested without a window or the real Mac |

**Process.** macOS starts Shutup at login, or a person does. Nothing starts it again if it ends: apps stay as they are, and macOS still
opens none after the next restart. After an update, a short `/bin/sh` script waits for the old copy to end and opens the new one.

Claude starts the same program with the single argument `--mcp`. That is checked first in `main()`, before another copy is looked for:
the program then shows no icon and no window, asks nothing of macOS and opens no port. It starts a second process in a session of its
own, which does the work, so that what has begun is finished even when Claude ends the first one by force. It ends when its input
closes, when it is asked to, or when the first process is gone. macOS does not count it as the app, and the script after an update looks
for the app's own command line, so neither takes it for the app.

It changes the switch and the exceptions itself, with the same `Choice` as the window, under `settings.lock`, from the list as it is on
the disk at that moment. The window changes them under the same lock and reads the list again before it writes. Then it tells the
open app, with a notification that has no content, to read its settings again. For an update it asks the open app, which installs by
its own rules; when Shutup is closed, it installs by itself under `update.lock`, and leaves Shutup closed.

**Data.** All of it is in `~/Library/Preferences/co.superdone.shutup.plist`, written by macOS (`UserDefaults`), which lets only this person read the
file. Other programs of the same person can read and change it too, so nothing in it is trusted: a missing or damaged value counts as empty, an
identifier is only looked up among the installed apps, and no value ever becomes a command. Time Machine backs the file up. On a new
Mac the switch and the exceptions come along, and Shutup makes its setting of macOS again at its first start.

| Key | What it is |
| --- | --- |
| `isOn` | The person's choice. The setting of macOS never stands for it |
| `autoUpdate` | Whether new versions are installed |
| `autoLaunch` | That Auto-launch was set once. Its real state is always asked from macOS |
| `exceptions` | JSON, a list of `id` and `name` |
| `damagedExceptions1`, … | A list of exceptions that could not be read, kept as it was |
| `damagedExceptionsUntold` | That the window still has to say so |
| `lastApps` | The identifiers of the open apps, only while the switch is on |
| `reopeningBefore` | What `ApplePersistence` was before, while Shutup blocks it |
| `claudeAccess` | Whether Claude may use Shutup. Only a real `true` is on |
| `claudeConnectShown` | That Show How was pressed, so the window no longer says how to connect Claude |

The locks are empty files in `~/Library/Application Support/co.superdone.shutup`, a folder only this person can open.

**Network.** Only GitHub. Shutup asks `github.com/<owner>/<repository>/releases/latest` where it leads, reads the version from that address and
does not go there. An update is installed only if both its version and its build number are larger than those of the installed copy.
The download starts at `github.com` too, and GitHub sends it on to its file server. `api.github.com` is not used: without an account it answers 60 questions an hour for everybody behind one address together.

**Temporary files.** An update is downloaded and unpacked in `Shutup-update-…` in the person's own temporary folder. The folder is removed after the
update and after every failure.

**From start to end.** Of several copies only the one started last stays, and the settings are read after the others have ended. Shutup turns Auto-launch on at the very first start, but not while it runs from the disk image: then it asks to be moved. If the switch is on, it makes sure that `ApplePersistence` is false. If it is off, it
puts back what was there, in case the app ended before it could, and deletes the list of open apps.
After a login it opens the last apps and hides what appears for two minutes. Only then does it write down the open apps again, so the old
list survives if the power fails in between. A minute after the start, and then every hour, it looks for an update. Quitting changes no setting.

**Where data from others is checked.**

| From | Checked in |
| --- | --- |
| Its own settings | `Choice.swift`, `Reopening.swift`, `ChosenApp.swift`, `LastApps.swift` |
| GitHub's answer | `Release.swift` |
| The download | `Download.swift` and `Unpack.swift`, then `Signature.swift` and the version, twice |
| Claude | `MCP.swift` checks every message and argument; `ClaudeSettings.swift` takes only exact names from the lists it has |

**Like the other Superdone apps.** `Unpack` is the same file in all of them, and `Reopen`, `Version` and `AutoLaunch` work the same way. In Shutup, `Updater`
only leads through the steps: `Release`, `Download` and `Install` in the core do them, so tests reach them without the app.

**Decisions that are hard to undo.**

- `ApplePersistence`, although Apple does not document it: the login window opens the apps by itself, and nothing else was found that
  stops it. The setting covers all apps, so the earlier value is saved first.
- Shutup opens the apps itself: macOS would open them with their windows.
- Hiding through `NSRunningApplication`, not Accessibility: a window may flash, but Shutup needs no permission.

## How it works

- **macOS.** The login window writes down the open apps all the time and opens them after login, also with "Reopen windows
  when logging back in" off (seen on macOS 27.0). It skips this when the user's global `ApplePersistence` setting is false.
  Apple does not document this setting. The switch sets it and puts back what was there before. If
  nobody knows that any more, or someone else made the setting, Shutup leaves it, turns off all the same and says so.
- **Last apps.** `OpenApps` writes down the apps with a Dock icon whenever one starts or ends. An app that ends is taken off
  the list ten seconds later, and not at all while the Mac shuts down, so the list survives a restart.
- **After login** `QuietStart` opens these apps with `OpenConfiguration.hides`. For two minutes it also hides every other app
  with a Dock icon that starts by itself. An app that starts within two seconds of a click or a key press belongs to the user.
- **Stubborn apps** show themselves anyway. `Arrivals` hides them again, for 20 seconds and at most ten times, unless the
  user clicks and the app comes back. The watched `NSRunningApplication` objects must be kept, or macOS crashes the app.
- **Exceptions** are opened as usual and never hidden.
- **Unsaved documents.** With `ApplePersistence` false, AppKit still asks about an unsaved, untitled document when an app quits,
  and brings its autosaved copy back after the app was killed. Tried with a small `NSDocument` app on macOS 27.0.
- **Updates** are downloaded at once, in ten minutes at most, and unpacked within 50 MB and one minute. They replace the app
  when its window is closed or has not been touched for five minutes, but never during the two minutes after login. `Reopen`
  then makes sure that the new copy runs.
- **Copies.** `scripts/build.sh` makes macOS forget the copies that it builds. Otherwise one of them could open at login.
- **The window** opens when a person opens Shutup, but not at login or after an update. If the icon is hidden, it
  opens in the top right corner of the main screen. The file dialog closes it, so it opens again afterwards, also after
  Cancel.
