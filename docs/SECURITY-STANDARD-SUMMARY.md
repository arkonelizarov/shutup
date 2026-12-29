# How Shutup keeps you safe, in short

The details are in [SECURITY-STANDARD.md](SECURITY-STANDARD.md).

## Common to all Superdone apps

- No analytics, no ads, no crash reports sent anywhere.
- The app asks GitHub for its latest release and downloads it from there. You can turn this off with Auto-update.
- An update is installed only if it is signed by the same developer, notarized by Apple and newer than the installed copy in both its version and its build number. The check is repeated right before the app is replaced.
- Passwords, keys and what you type or dictate are never written to the log.
- Every release is reviewed for security before it is published.
- To report a vulnerability privately, see [SECURITY.md](../SECURITY.md).

## 1. What we protect

- 1.1. Which apps you use, and the settings of your Mac.

## 2. How it is protected

- 2.1. Shutup opens only apps that were open before, and never quits one.
- 2.2. It does not see which keys you press and does not read windows.
- 2.3. It changes one setting of macOS, and puts it back when you turn the switch off.

## 3. What is stored

- 3.1. Which apps are open now, your exceptions, the switches and the earlier macOS setting. There is no history.

## 4. Permissions

- 4.1. None.

## 5. Network connections

- 5.1. None besides GitHub, as described above.

## 6. Claude access

- 6.1. Off until you turn it on with the robot in the window. Claude can then read and change the switch and the exceptions, and update Shutup.
- 6.2. What Claude reads goes to its AI service: the switches, the version and the names of your exceptions.
- 6.3. No tool can delete data or do harm that cannot be undone.

## 7. What this does not protect from

- 7.1. Hidden apps still run and can go online.
