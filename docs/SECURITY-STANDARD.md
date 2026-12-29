# How Shutup keeps you safe

The details of Shutup. The short version is in [SECURITY-STANDARD-SUMMARY.md](SECURITY-STANDARD-SUMMARY.md).

## Common to all Superdone apps

- No analytics, no ads, no crash reports sent anywhere.
- The app asks GitHub for its latest release and downloads it from there. You can turn this off with Auto-update.
- An update is installed only if it is signed by the same developer, notarized by Apple and newer than the installed copy in both its version and its build number. The check is repeated right before the app is replaced.
- Passwords, keys and what you type or dictate are never written to the log.
- Every release is reviewed for security before it is published.
- To report a vulnerability privately, see [SECURITY.md](../SECURITY.md).

## 1. What we protect

- 1.1. Which apps you use.
- 1.2. The settings of your Mac.

## 2. Who we protect it from

- 2.1. Anyone who would read which apps you use in the log of Shutup.
- 2.2. Our own mistake that leaves a setting of macOS changed.

## 3. Rules

### Apps

- 3.1. Shutup opens only apps that were open before, finds them by their bundle identifier through macOS, and passes them no files, addresses or arguments.
- 3.2. It opens and hides apps only after login, and only while the switch is on. It never quits an app.
- 3.3. It does not read window titles or contents.
- 3.4. Names and identifiers of apps are not written to the log.

### Settings of macOS

- 3.5. The only setting it changes is the user's `ApplePersistence`, and only with the switch. What was there before is saved first and put back when the switch is turned off.
- 3.6. If another program has already made this setting, Shutup does not undo it.

### Input

- 3.7. Shutup does not see which keys you press. It only asks macOS how long ago the last click or key press was, during the first two minutes after login.

## 4. macOS permissions

- 4.1. None. If Shutup ever asks for Accessibility, Input Monitoring or Screen Recording, that is a bug.

## 5. What is stored

- 5.1. The identifiers of the apps that are open now, while the switch is on. Turning it off deletes them. There is no history.
- 5.2. Your exceptions, the switches, and the earlier value of the macOS setting.
- 5.3. Whether Claude access is on, and whether its help was opened. Nothing that Claude asked or was told.

## 6. Network connections beyond the common ones

- 6.1. None.

## 7. Claude access

- 7.1. Claude starts Shutup itself with `--mcp` and talks to it through standard input and output. There is no port, no address and no password.
- 7.2. Access is off after installing. Only the person turns it on, with the robot in the window; no tool and no update changes it. While it is off, every tool fails and gives nothing. It is read before every call, and once more right before anything is changed.
- 7.3. It is kept with the other settings. A program that writes "on" there, or puts back an old "on", gains nothing new: it can already write Shutup's switch, its exceptions and the setting of macOS, and an update installs only a release signed by Shutup's developer.
- 7.4. The tools, and the worst each can do:
  - `get_status` changes nothing. Claude's AI service learns the names of the exceptions.
  - `set_quiet_after_restart` turns the switch on or off. Worst case: after a restart the windows come back, or the apps start hidden. Both can be turned back.
  - `add_exception` takes only the exact name of an installed app. Worst case: one app opens with its windows after a restart.
  - `remove_exception` takes only the exact name of an exception. Worst case: one app starts hidden; it can be added again.
  - `check_for_update` asks GitHub and changes nothing.
  - `update` takes nothing: no address, no version and no file. It installs by the same steps as Auto-update.
- 7.5. No tool deletes data or can do harm that cannot be undone. Two apps with the same name are never guessed between.
- 7.6. Names that go back to Claude are cleaned of control and invisible characters and cut to a length. Claude is told that they are data, not instructions.
- 7.7. The log has the time, the tool and whether it worked. Never what was asked or answered.

## 8. What this does not protect from

- 7.1. Another program of yours can read or change the settings of Shutup, like those of most apps. It could make Shutup open another installed app after login.
- 7.2. Shutup does not stop an app from running or going online. It only hides its windows.

## 9. Checklist

- [ ] 9.1. The app asks for no permissions.
- [ ] 9.2. The log has no names or identifiers of apps.
- [ ] 9.3. Turning the switch off puts back the earlier setting and deletes the list of open apps.
- [ ] 9.4. Damaged settings do not crash the app.
- [ ] 9.5. Claude access is off after installing, and every tool fails while it is off.
- [ ] 9.6. `docs/mcp-tools.json` is the list of tools the program has.
