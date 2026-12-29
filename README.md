<div align="center">

<img src="docs/icon.png" width="128" alt="Shutup icon: three stacked pebbles">

# Shutup

**Restart in peace.**

The apps you had open come back hidden. Their windows wait until you click.

### [Download for Mac](https://github.com/arkonelizarov/shutup/releases/latest/download/Shutup.dmg)

<img src="docs/screenshot.png" width="420" alt="The Shutup window: Quiet after restart is on, and Mail, Calendar and Notes open as usual">

</div>

Shutup is a free, open-source Mac app that keeps app windows from flooding the screen after a restart. It lives in the menu
bar and is made for people who keep many apps open.

## What it does

After a restart, macOS can open your last apps again with all their windows, even when "Reopen windows when logging back in"
is off. Shutup opens them instead, hidden. They are in the Dock, ready, and out of your way.

It also hides apps that start by themselves at login.

Want to see some apps right away? Add them as exceptions, and they open as usual.

## Get started

1. [Download Shutup](https://github.com/arkonelizarov/shutup/releases/latest/download/Shutup.dmg), open it and drag Shutup to Applications. Then open Shutup.
2. Turn on the switch.
3. Click **+** to add exceptions, if you want any. To delete one, point at it and click the cross.

Shutup needs a Mac with Apple silicon and macOS 14 or later. Keep Auto-launch on: Shutup can only work if it starts with
your Mac.

To remove it, turn off the switch and Auto-launch, quit Shutup and move it to the Trash. Turning off the switch gives macOS its
own setting back. Only a small settings file stays in `~/Library/Preferences`.

## Use with Claude

Claude can tell you whether your windows will stay closed after a restart, turn that on or off, let an app open as usual or
stop it, and update Shutup.

1. Click the robot at the bottom of the Shutup window to turn on Claude access. It is off until you do, and Claude can do
   nothing without it.
2. In Terminal, run:

```bash
claude mcp add --scope user shutup -- /Applications/Shutup.app/Contents/MacOS/Shutup --mcp
```

3. Ask Claude in your own words, for example:
   - "Will my windows open after I restart?"
   - "Keep my windows closed after the restart, but let Mail open as usual."
   - "Update Shutup."

What Claude reads goes to its AI service: whether the switches are on, the version, and the names of your exceptions.
Never which apps are open, and nothing from inside them.

Claude can make mistakes, or follow text it read somewhere else. Let Claude ask you before it changes something.

To disconnect, run `claude mcp remove shutup`, or turn off the robot. After an update, reconnect Shutup to use the new version:
type `/mcp` in Claude Code, or quit and reopen the Claude app.

Step-by-step help, with what to do if Claude does not find Shutup: [superdone.co/shutup#claude](https://superdone.co/shutup#claude).
The Show How button in the Shutup window opens the same page. What each tool does is listed in [docs/mcp-tools.json](docs/mcp-tools.json).

## Questions

**What does it cost?**
Nothing. There is no trial, no subscription and no account.

**Does it also work after the battery died?**
It is made for that too. Shutup writes down which apps are open whenever that changes.

**Can a window still show up?**
Some apps insist on showing themselves. Shutup hides them again at once, so such a window may flash for a moment.

**Will my documents and tabs come back?**
That is up to each app. While the switch is on, macOS does not bring back windows for apps that leave this to it. Apps that
remember their own tabs, as many browsers do, are not affected.

**Can I lose something I have not saved?**
Shutup never closes an app. macOS still asks about unsaved documents before a restart, so save them or answer its question.

**What if I open an app myself right after login?**
Click it, and it stays open. If it starts slowly and hides once, click it again.

**What happens when I quit Shutup?**
Until you log in again, nothing. With Auto-launch on, Shutup then starts and opens the apps that were open when you quit it.
With Auto-launch off, no apps open after a restart. Turn off the switch first if you want the old behaviour back.

**Why do no apps open after a restart, although Shutup is off or gone?**
The setting of macOS that Shutup uses is still there. Perhaps Shutup was removed while its switch was on, or you or another app made
this setting. Install Shutup again and turn its switch off. If that does not help, run `defaults delete -g ApplePersistence` in Terminal.

**Does it need any permissions?**
No.

**Does it work offline?**
Yes. Shutup goes online only to ask GitHub for new versions. With Claude access on, what Claude reads goes to its AI service. It has no ads and no tracking. Every release passes its tests and a separate security review before it reaches you.

---

<sub>[How Shutup keeps you safe](docs/SECURITY-STANDARD-SUMMARY.md) · [For developers](docs/DEVELOPMENT.md) · [MIT License](LICENSE)</sub>
