# What Timepass sees and saves

[Back to the README](../README.md)

## What the Mac will ask you

The first time it opens, Timepass shows three screens: what it is, what it would like
to read and why, and a first task. Nothing there is required, and **Set up again…** in
the menu brings the screens back.

Timepass never records the screen, the keyboard, the camera or the microphone. It asks
the Mac for this, and you can say no to each one:

| To do this | It needs | When the Mac asks |
| --- | --- | --- |
| See which app is in front | Nothing | Never |
| See which website is open | Automation, for each browser | The first time it reads that browser |
| Read your plan from Structured | Data from other apps | When you pick **Connect Structured data folder…** under **Structured Sync** |
| Read your plan from Calendar or Reminders | Calendars, or Reminders | When you turn it on under **Other planners** |
| Fill in past days | Full Disk Access | Only if you press **Fill in past days**. You can turn it off again afterwards |
| Open at login | A login item | The first time it runs |

Todoist needs no permission from the Mac, only its token. Without Automation it still
counts the browser, only not the site. Without Structured it
uses the tasks you add in the panel. You can change every answer later in System Settings
→ Privacy & Security.

## What is counted

After 90 minutes without a five-minute break the panel tells you to stand up. It counts
the app in front; for browsers it counts the site, once you allow that. Right-click →
**My time today** lists each app; click one to say what it counts as, or turn the
tracking off. Everything stays in
`~/Library/Application Support/TimepassPanel/activity`, one small file per day.

Websites need Automation permission for the
browser (Safari, Brave or Chrome). The site is saved with the name of the page, never its
address. Page names are in a list of their own (`pages` in the day's file), which only the
Day page reads: `TimepassMCP` and the Week page never get them. Chats and mail are saved
without them (`PageName`). In a Brave or Chrome incognito window not even the site is saved:
the time counts as the browser. Safari cannot tell an app that a window is private, so its
private windows are saved like any other; **Pause 1 hour** keeps an hour out of the record.
Blocking works in all of them.

**The panel follows a switch at once.** macOS says when another app comes forward; a
browser's tab is reread for three seconds after a click or a pause in typing. Every visit is
saved, however short, but one under ten seconds does not end a run of work
(`LivePlace.glance`). A page that changes by itself, like the next video, is seen within
fifteen seconds.

**A video on another screen** is seen too, in Safari, Brave and Chrome. While you type or
move the mouse, the time belongs to the app in front, and the video is only noted beside
it. When your hands rest for two minutes, the time since they stopped is the video's, and
counts as the video's site does. No minute is counted twice. A video left running stops
counting after three hours. This needs no new permission: the browser itself tells macOS to
keep the screen on while a video plays in view. So a paused video, a hidden tab or sound
alone is not seen, nor is a video in an incognito window. With several browser windows
open it must be on a known video site (`videoSites` in VideoWatch.swift).

What is sent when you turn on AI sorting is in [Timepass and AI](ai.md).
