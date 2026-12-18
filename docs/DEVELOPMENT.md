# Development

You need Xcode and `brew install xcodegen`. Put your team into `Config/Local.xcconfig` (see `Config/Signing.xcconfig`).

| Command | What it does |
| --- | --- |
| `scripts/build.sh` | Builds the app. Add `--install` to copy it to Applications, `--unsigned` to build without an Apple account. |
| `scripts/build.sh --test` | Runs the tests. They use made-up settings and open no apps. |
| `scripts/screenshot.sh OUTPUT.png` | Draws the window off screen. |
| `scripts/build.sh --release` | Signs, notarizes and writes `build/Shutup.zip`. |

## How it works

- **macOS.** The login window writes down the open apps all the time and opens them after login, also with "Reopen windows
  when logging back in" off (seen on macOS 27.0). It skips this when the user's global `ApplePersistence` setting is false.
  Apple does not document this setting. The switch sets it and puts back what was there before.
- **Last apps.** `OpenApps` writes down the apps with a Dock icon whenever one starts or ends. An app that ends is taken off
  the list ten seconds later, and not at all while the Mac shuts down, so the list survives a restart.
- **After login** `QuietStart` opens these apps with `OpenConfiguration.hides`. For two minutes it also hides every other app
  with a Dock icon that starts by itself. An app that starts within two seconds of a click or a key press belongs to the user.
- **Stubborn apps** show themselves anyway. `Arrivals` hides them again, for 20 seconds and at most ten times, unless the
  user clicks and the app comes back. The watched `NSRunningApplication` objects must be kept, or macOS crashes the app.
- **Exceptions** are opened as usual and never hidden.
- **Unsaved documents.** With `ApplePersistence` false, AppKit still asks about an unsaved, untitled document when an app quits,
  and brings its autosaved copy back after the app was killed. Tried with a small `NSDocument` app on macOS 27.0.
- **Updates** are downloaded at once, in ten minutes at most, and replace the app when its window is closed or has not been
  touched for five minutes, but never during the two minutes after login. `Reopen` then makes sure that the new copy runs.
- **The window** opens when a person opens Shutup, but not at login or after an update.
