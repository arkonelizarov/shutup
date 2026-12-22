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

## 6. Network connections beyond the common ones

- 6.1. None.

## 7. What this does not protect from

- 7.1. Another program of yours can read or change the settings of Shutup, like those of most apps. It could make Shutup open another installed app after login.
- 7.2. Shutup does not stop an app from running or going online. It only hides its windows.

## 8. Checklist

- [ ] 8.1. The app asks for no permissions.
- [ ] 8.2. The log has no names or identifiers of apps.
- [ ] 8.3. Turning the switch off puts back the earlier setting and deletes the list of open apps.
- [ ] 8.4. Damaged settings do not crash the app.
