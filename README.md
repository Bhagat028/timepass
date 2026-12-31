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

An hourglass appears in the menu bar and the panel opens. Timepass opens at login by
itself; **Open at login** in the menu turns that off.
[Installing, updating and uninstalling](docs/install.md) has the rest.

## What it connects to

Nothing has to be connected. Each of these is optional, and you turn it on from the menu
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

Timepass only reads your plan from the planners. More in
[Where your plan comes from](docs/planners.md) and [Timepass and AI](docs/ai.md).

## The time map

**··· → Open time map** in the panel opens a window with four tabs: Day, Week, Garden and
Topics. These are Week and Garden.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screens/time-map-week-dark.webp">
  <img src="docs/screens/time-map-week-light.webp" alt="The Week tab: time by kind of work, interruptions by day, and a heat map of focus and drift for each day">
</picture>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screens/time-map-garden-dark.webp">
  <img src="docs/screens/time-map-garden-light.webp" alt="The Garden tab: this month's garden with the plant for each task, the next plant to open, and the animals">
</picture>

[The time map](docs/time-map.md) describes each tab, and [Using the panel](docs/panel.md)
has every control, setting and plant rule.

## Privacy

- Timepass sees which app is in front. If you allow it, it also sees which website is
  open, and saves the site and the page name, never the address.
- It never records the screen, the keyboard, the camera or the microphone.
- Everything is saved in `~/Library/Application Support/TimepassPanel/activity`, one
  small file per day.
- Your time stays on the Mac unless you turn on AI sorting, use the Ask box or connect an
  AI assistant. Then names of apps, sites and tasks go to that AI.
  [Timepass and AI](docs/ai.md) says exactly what is sent.
- In a Brave or Chrome incognito window not even the site is saved. Safari cannot tell an
  app that a window is private, so use **Pause 1 hour** there.

[What Timepass sees and saves](docs/tracking.md) lists every permission and what is counted.

## More

- [Installing, updating and uninstalling](docs/install.md)
- [Using the panel](docs/panel.md)
- [The time map](docs/time-map.md)
- [What Timepass sees and saves](docs/tracking.md)
- [Where your plan comes from](docs/planners.md)
- [Timepass and AI](docs/ai.md)
- [The MCP server](docs/mcp.md): the settings block, every tool and its arguments
- [Working on Timepass](docs/development.md): tests, the browser version and the file layout
- [Contributing](.github/CONTRIBUTING.md) and [reporting a security problem](.github/SECURITY.md)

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

Design drafts for the next version are in [docs/design](docs/design/README.md).

## Licence

Copyright (c) 2026 inatom.surya

The code is under the [GNU General Public License, version 3](LICENSE). You may use it,
change it and sell it. If you pass on a changed version, you must publish your source under
the same licence, so every improvement comes back to everyone.

The garden pictures stay under CC BY 4.0, as their makers ask: keep
[garden-trees-CREDITS.md](garden-trees-CREDITS.md) with them. The icons keep their own
licences, noted at the top of `icons.js`.
