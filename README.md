# Timepass

Timepass is a small Mac app that shows where your time goes while you work.

- A panel stays on your screen with the task you are on, the minutes left on it, and the
  hours left in your day.
- Each task grows a plant. Stay on the task and it lives. Drift for too long and it dries up.
- The time map shows the day and the week afterwards: what you worked on, what pulled you
  away, and when.
- Everything is saved on your Mac. Timepass never records the screen, the keyboard, the
  camera or the microphone.

It is free and open source, and runs on macOS 13 or later.

<p align="center">
  <img src="docs/screens/panel.webp" width="380" alt="The panel: the time, the current task with 16 minutes left, a tree growing inside a ring, the next task, and the hours left in the day">
</p>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screens/time-map-day-dark.webp">
  <img src="docs/screens/time-map-day-light.webp" alt="The Day tab of the time map: what you are on now, time tracked, time by activity, and the plan beside what happened">
</picture>

The day in the pictures is made up.

## Install

There is no download yet, so you build the app on your own Mac. It needs Apple's command
line tools and nothing else: no Xcode, no project file and no signing certificate.

1. Install the command line tools, if you don't have them. Open Terminal and run:

   ```bash
   xcode-select --install
   ```

2. Get the code and build the app:

   ```bash
   git clone https://github.com/Bhagat028/timepass.git
   cd timepass
   ./mac/build.sh
   ```

   This makes `build/TimepassPanel.app`, with an ad-hoc signature.

3. Move it to Applications and open it:

   ```bash
   cp -R build/TimepassPanel.app /Applications/
   open /Applications/TimepassPanel.app
   ```

An hourglass appears in the menu bar and the panel opens. The first time, Timepass shows
three screens: what it is, what it would like to read and why, and a first task.

It signs itself up to open at login the first time it runs, so it comes back on its own
after a restart. The **Open at login** menu item turns that off and on again.

Run it from `/Applications` rather than from `build/`: the login item records the path
it was registered from, so an app that later moves or gets rebuilt away won't launch.
To try a build without installing it, run `./mac/build.sh && open build/TimepassPanel.app`.

To update, quit Timepass (right-click the hourglass and choose **Quit Timepass Panel**),
run `git pull` in the `timepass` folder, then `./mac/build.sh` and step 3 again.

## What it connects to

Nothing has to be connected. Timepass works with the tasks you add in the panel and the
apps it sees in front. Each of these is optional, and you turn it on from the menu
(right-click the panel or the menu bar hourglass):

| Connect | What you get | How |
| --- | --- | --- |
| Structured | Your Structured tasks in the panel | **Structured Sync → Connect Structured data folder…** |
| Calendar | Events with a start and an end become tasks, Google and Outlook calendars included | **Other planners → Tasks from Calendar**. The Mac asks once |
| Reminders | Reminders with a time of day become tasks | **Other planners → Tasks from Reminders**. The Mac asks once |
| Todoist | Tasks with a time of day | **Other planners → Connect Todoist…**, then paste your API token |
| Safari, Brave, Chrome | The website you are on, not only the browser | Say yes when the Mac asks for Automation, the first time Timepass reads that browser |
| An AI assistant | Ask about your time, or have it plan a day from your own numbers | Point any MCP client at `/Applications/TimepassPanel.app/Contents/MacOS/TimepassMCP` |
| OpenRouter | New apps and sites sorted into work or distraction for you | **My time today → Set OpenRouter key…**, then **Sort apps and sites with AI** |

Timepass only reads your plan from these. The one thing it sends out is a task you add
with **Add to Structured** in the task form, after you sign in to Structured once. The
details are under
[Where your plan comes from](#where-your-plan-comes-from),
[What the Mac will ask you](#what-the-mac-will-ask-you) and
[Ask an AI about your time](#ask-an-ai-about-your-time).

## Mac menu bar app

The panel floats above your other windows, on every Space, and stays put until you
hide it. Drag it anywhere and it remembers where you put it. The menu bar hourglass
shows time left in its tooltip, with optional countdown text next to the icon.

- **Drag** the top handle or the space beside the header controls to move the panel.
- **Drag either corner** at the bottom of Garden to adjust width and height independently.
  A curved mark appears when you hover over a corner. Drag a side edge to change
  width, or the bottom edge to change height. Normal dragging allows 227–540 px
  in width and 150–640 px in height at 100% zoom. The panel also fits within
  the usable area of the current display.
- **Choose Make square** in the Garden menu (···) to match the height to the width.
  Choose **Fit content** to restore automatic height. Short panels scroll below the clock.
- **Double-click either bottom corner** to switch between 150 × 150 mini mode
  and the previous normal size.
- **Right-click** the panel or the menu bar item for settings.
- **Click** the menu bar hourglass to hide or show the panel.

Settings persist in `UserDefaults` and are injected into the same `index.html`:

| Setting | Notes |
| --- | --- |
| Day starts / Day ends | Half-hour steps, or **Exact time…** for anything else (`7:35a`, `19:05`) |
| Panel size | 50–200% zoom, default 100%. The panel remembers its width and Garden height |
| Grey out weekends | Mutes weekend cells in the year grid |
| Show countdown text | Off by default. Turn it on to show time left next to the menu bar hourglass |
| Five-minute visual cue | On by default. A green dot appears briefly at each five-minute mark during your configured day, including on the Task timer ring |
| Glass background | Lets a blurred view of what is behind the panel show through. Follows macOS Reduce Transparency until you choose a setting for Timepass |
| Keep Structured running in background | Under **Structured Sync**. On by default. Structured only pulls iCloud changes onto this Mac while it runs, so Timepass keeps it open, hidden, and reopens it hidden if it quits |
| Open at login | On by default. Registered with `SMAppService`, so it appears under System Settings → General → Login Items |

**Garden** is the default view. **Now** shows the local time. **Current task** shows
the planned task and the time left on its ring. Between tasks, the countdown and
ring show how long until the next task starts. The green ring pulses white in
the final ten minutes. Yellow and red warnings take priority over this cue.
When nothing else is planned, the ring is empty. **Next** names the next unfinished task. The day strip below it
shows the hours left in your day. Each block is an hour and the current one drains.

After your day ends, Garden shows **Your day is complete** when no task or break
is running and nothing else is scheduled today. **Add task** then starts on
tomorrow at your configured day start. You can still select **Today**.

**+** opens the task form, even at the mini size. Open **···** for task actions,
the time map, view picker and theme. During a distraction warning, the task
and countdown stay visible above the message.

During a ten-minute break, the ring and countdown both show the time left on
the break. **Next** shows the first unfinished task that will still be available
when the break ends. The schedule keeps running. Choose **End break** in the header
to return early. On narrow panels this button shows just the play icon.

**One task is one plant.** Under 25 minutes it is a flower, longer it is a tree. It grows
on the land inside the ring while the task runs, and stays there afterwards. A plant that
died says where its time went; click it to read which task it was. Time outside the plan
has no plant; **··· → Make this a task** gives it one. A task away from the Mac was not seen, so
it gets its plant when you tick it off.

**Plants open one by one.** There are 18, in five stages. Pine and daisy are there from
the start; each plant kept alive counts towards the next one, and a dead one takes none
away. A plant that has just opened goes to the next task that fits. The **Garden** page of
the time map shows what is open and how far the next one is.

**Animals move in with the stages.** A butterfly comes with the first plant kept alive, a
rabbit at 3, an owl at 12, a deer at 32 and a fox at 85. While the last three plants in a
row are dead the newest one stays away; the next plant kept alive brings it back. The
panel shows the newest one, the **Garden** page all of them. Nothing about them is saved:
they are worked out from the plants.

**Each task remembers its apps.** Choose **··· → Its apps** to pick or change the
apps that belong to the current task. From then on any other app counts as random
during that task, including on other days. Finder, System Settings, Structured and a
browser whose site can't be read are never held against a task. Until a task has its
apps, only distractions count.

**The plant has three messages while it is alive.**

- **I am growing** means the task is on track.
- **Come back to me** appears after two continuous minutes of distraction.
  The plant wilts, the ring turns yellow and the Mac beeps once.
- **Go back, or I will wither** appears when the ring turns red. The sky dims
  and the Mac beeps twice. This happens after one eighth of the scheduled
  task length spent distracted in a row, with a minimum of three minutes
  and a maximum of ten. Returning to the task can still save the plant.

If the app counts at least a quarter of the task as distraction, the plant dies
and the bubble names what took its time. **Warning sounds** in the menu turns
the beeps off. The minutes it names are the ones in a row; when the whole day there is at
least five more, that is named beside them ("1h 41m today"). There are three answers:

- **Go back** hides that app and brings your last other app forward.
- **It's work** adds the app to the task, if the task has its apps. A distraction also
  counts as work until the planned task ends (an hour if nothing is planned), including
  the minutes just spent.
- **A break** gives you ten minutes, after which it asks again.

**··· → Done** ticks off a task made in the panel. Tasks from Structured can only be ticked
off there, so for those the button opens Structured.

**+** in the Garden view opens a small form, and **Add to Structured** puts the task in
your Structured account. The first time, Structured's own sign-in page opens in the
browser. The task goes through [Structured's service for other apps](https://help.structured.app/en/articles/9871042),
never into Structured's files. Without internet the task stays in the panel, with
**Try again**. The sign-in key is kept in the Mac's keychain. **Sign out of Structured** is
under **Structured Sync**.

After 90 minutes without a five-minute break the panel tells you to stand up. It counts
the app in front; for browsers it counts the site, once you allow that. Right-click →
**My time today** lists each app; click one to say what it counts as, or turn the
tracking off. Everything stays in
`~/Library/Application Support/TimepassPanel/activity`, one small file per day.

The time map (**··· → Open time map**) has four tabs. The three dots at its top left work as on any Mac
window: red closes it, yellow sends it to the Dock, and green makes it fill the screen (press
it again for the usual size).

- **Day** starts with what you are on now and the day's numbers: time tracked, time by
  activity in 15 minute blocks, and the plan beside what happened. **Block distractions**
  blocks everything marked as a distraction, for as long as the task needs; **Add a task**
  opens the panel's own form. Further down, the **Activity log** stays folded until you
  open it. It tells the day in order: what you were on, for how long, and what was lost.
  Each row covers its full time; click it to see every visit in it. **Every visit** lists
  the whole day to the second, by hour, with the total of each app and site. The three
  dots beside a visit delete it, or stop saving that app, site or its page names.
- **Week** shows where the week went: time by kind of work, interruptions by day, and a
  heat map of focus and drift. Select a day in the heat map to open it on Day. Below the
  charts, **Planning from last week** looks back on the last full week (on a Sunday, the
  one that is ending) and turns it into two things to do. **Add for tomorrow** plans a deep
  work task in the 90 minutes that held the most of it, with a site rule for that date that
  blocks what is switched on under "What pulled you away". The other button plans two set
  times for the messages you open all day. Both can be undone, and neither goes on top of a
  task that is there. Deep work is 25 minutes or more of coding, design, writing, learning
  or AI tools without a drift; a drift is 2 minutes or more in a row on a distraction. The
  site rules, the year and the focus history are below.
- **Garden** has every tree of this month and the months before, as far back as the
  saved plans go, the animals, and all plants by stage.
- **Topics** shows what the last hour, today or the last seven days went to, by topic,
  then by app and website. Click an app there to change its topic,
  or to say if it is work or a distraction. Your choice always wins over the AI's.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screens/time-map-week-dark.webp">
  <img src="docs/screens/time-map-week-light.webp" alt="The Week tab: time by kind of work, interruptions by day, and a heat map of focus and drift for each day">
</picture>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screens/time-map-garden-dark.webp">
  <img src="docs/screens/time-map-garden-light.webp" alt="The Garden tab: this month's garden with the plant for each task, the next plant to open, and the animals">
</picture>

The app sees apps and hours, not which task the work was for, so the pages never say
that a task was finished; "done" is only what you ticked off. The panel and the time map
share `garden.js` (trees and land), `story.js` (the day in words, topic colours) and
`icons.js`; the icons of your own apps come from the Mac.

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

**Sort apps and sites with AI** (right-click → My time today) asks the Jev model
on OpenRouter whether something new is work or a distraction, and a 35B Qwen model
where Jev is not sure. The second model also names what each thing is about (Coding,
Learning, Music, Social media…); on YouTube, LinkedIn, Reddit and X it goes
by the page title, so a song and a coding talk are told apart. That works from the
moment it is on, so older YouTube time stays "Video & films". A name
the model is not sure of goes under "Everything else", for you to sort. It sends the app or
site name; private and local addresses are never sent. YouTube, Reddit,
LinkedIn and X can be either, so there it also sends the page title and the planned
task: music while the plan says music is a planned break, not a distraction. What you
search for and message pages are never sent, so Google is sorted by its name alone, or by you.
**Stop sending names** (Day → Activity log → Every visit → What is saved and sent) keeps the other titles on the Mac too.
It stops asking for the day once it has spent $3. Unsure
answers are left for you, and your own choice always wins. The key is in the
Keychain. **Fill in past days** (time map → Topics → Last 7 days) reads macOS's own history once;
it needs Full Disk Access, which can be turned off again afterwards.

Use the view picker for the
**Task timer** or **Clock**. The clock's green ring shows what's left of the
current hour in five-minute segments. Clock also shows how much of the hour has
passed and the time left until your configured day ends. Set **Day ends** to
**12a** for a countdown to midnight.

## Where your plan comes from

Add tasks in the panel, or let Timepass read them from a planner you already use. It
only reads: nothing is ever written to any of these. All are under **Other planners** in
the menu, except Structured, which has its own.

| Planner | What becomes a task | How to connect |
| --- | --- | --- |
| Structured | Every task with a time | **Structured Sync → Connect Structured data folder…** |
| Calendar | Every event with a start and an end. Not whole-day events, and not ones you declined | **Tasks from Calendar**. The Mac asks once |
| Reminders | Every reminder with a time of day, as half an hour | **Tasks from Reminders**. The Mac asks once |
| Todoist | Every task with a time of day, with its own length, or half an hour if it has none | **Connect Todoist…**, then paste your API token (Todoist → Settings → Integrations → Developer). It is kept in the Keychain |

Calendar on the Mac also shows Google and Outlook calendars once the account is added in
System Settings, so those come in the same way. A task that two planners hold (the same
name at the same time) is one task and one plant. A task from Reminders or Todoist is
ticked off there; an event just ends. Todoist is asked every five minutes.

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

## Review the Garden across a week

Run `swift tests/garden-week/main.swift` from the project root, then open
`build/garden-week/index.html`. The size picker shows the same seven sample
days at six sizes. The checks also cover widths and heights between these examples.
The preview runs the panel in WebKit with a local test clock and synthetic tasks.

To preview a draft before changing the app, pass a directory containing the draft
`index.html` and its scripts and images as the last argument. The full test suite
regenerates the preview from the project version.

## Run in a browser

Open `index.html`. No build step, no dependencies.

## Layout

```
index.html                        the panel: plain JavaScript, no build step
time-map.html                     the time map: Day, Week, Garden and Topics
dashboard.js  dashboard.css       the charts on Day and Week
block.html                        the page shown in place of a blocked site
welcome.html                      the first run: what it is, permissions, a first task
garden.js  story.js  icons.js     shared by the panel and the time map
habits.js  planner.js             the numbers behind the Week page and planning
add-task.js                       the form that adds a task
Sources/FocusCore/                the logic, in Swift, with no AppKit
Sources/FocusCoreTests/           its tests
Sources/TimepassMCP/              the MCP server
mac/Sources/                      AppKit + WKWebView host (main.swift, AppDelegate.swift)
mac/Info.plist                    LSUIElement bundle: menu bar only, no Dock icon
mac/build.sh                      builds the menu bar app
mac/test.sh                       runs every test, beside the app and without its data
tests/                            the tests of the pages, of plans from other planners, and of the whole chain
```

The Mac app doesn't reimplement the panel. It bundles the same `index.html` and
loads it in a `WKWebView`, injecting `html.embed` (drops the page chrome) and
`window.TIMEPASS_PROPS` (the settings) before the page script runs. The page reports
its natural size back over a `panelSize` message so the panel fits it exactly.

## Ask an AI about your time

`TimepassMCP`, inside the app, is an MCP server. Four tools tell your time:
`get_planning_facts`, `get_last_hour`, `get_day` and `get_days`. Four more say what it counts
as: `get_stretches`, `set_label`, `list_labels` and `undo_label`. Point any MCP client at

    /Applications/TimepassPanel.app/Contents/MacOS/TimepassMCP

`get_planning_facts` is the one to plan a day or a week with: a usual day's work, best and
weak hours, drifts, how planned tasks went and the next 7 days. Its numbers come from
`habits.js`, told by `planner.js`. The server never changes what was recorded. An AI that also has
the Structured connector can add the plan there, and the panel picks it up.

The same app can be work at one time and personal at another. An AI can suggest work,
distraction, personal or planned break for an app, for an app during a planned task, or for
one stretch of a day, and saves it once you agree. Labels are kept in `labels.json` and laid
over the days when they are read, so undoing one brings the day back as it was. What you
pick on the Topics page wins over a rule for the whole app. Personal time is neither work
nor lost, but during a planned task it counts against the tree, unless that time or that
task was itself called personal.

It reads the files on this Mac and needs no key. Whatever it returns (app, site and
task names with times) goes to the AI that client uses. The Ask box in the time map
does the same through OpenRouter, inside the daily limit.

## Where the garden idea comes from

The idea of a plant that grows while you focus comes from the Forest app. I tried other
ideas first: animals, gems, stones, pets and pixel art. I came back to plants because
everyone cares about them. Timepass is not connected to Forest.

## Credits

The garden pictures, `garden-trees.webp` and `garden-animals.webp`, are rendered from free
models by [Polyfork](https://polyfork.dev), under CC BY 4.0. Every model is listed in
[garden-trees-CREDITS.md](garden-trees-CREDITS.md).

Topic and button icons are [Phosphor Icons](https://phosphoricons.com), MIT. Brand icons are
from [Simple Icons](https://simpleicons.org). The notices are at the top of `icons.js`. Brand
marks belong to their owners and only show which app or site is meant.

The design for the next version is in [docs/design](docs/design/README.md).

## Licence

Copyright (c) 2026 inatom.surya

The code is under the [GNU General Public License, version 3](LICENSE). You may use it,
change it and sell it. If you pass on a changed version, you must publish your source under
the same licence, so every improvement comes back to everyone.

The garden pictures stay under CC BY 4.0, as their makers ask: keep
[garden-trees-CREDITS.md](garden-trees-CREDITS.md) with them. The icons keep their own
licences, noted at the top of `icons.js`.
