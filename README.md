# Timepass

> The Mac panel that shows your task, the time left, and a plant that grows while you stay on it.

- See the task you are on and the minutes left, always on screen.
- Grow a plant for every task. Stay on it and it lives. Drift too long and it dries up.
- See where your day and your week went: what you worked on, what pulled you away, and when.
- Block the sites that pull you away, for as long as the task needs.
- Bring your plan from Structured, Calendar, Reminders or Todoist.

<p align="center">
  <img src="docs/screens/panel.webp" width="380" alt="The panel: the time, the current task with 16 minutes left, a tree growing inside a ring, the next task, and the hours left in the day">
</p>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screens/time-map-day-dark.webp">
  <img src="docs/screens/time-map-day-light.webp" alt="The Day tab of the time map: what you are on now, time tracked, time by activity, and the plan beside what happened">
</picture>

> Ask an AI about your time. [Connect your assistant](docs/ai.md) and ask:

- "When do I do my best work, and what breaks it?"
- "Plan tomorrow from how my last four weeks went."
- "Figma was work during my design task. Count it that way."

> It stays on your Mac.

- Everything is saved in a folder on your Mac. There is no account and no server.
- Timepass never records the screen, the keyboard, the camera or the microphone.
- Your time stays on the Mac unless you turn on an AI feature. Then names of apps, sites
  and tasks go to that AI. [See exactly what is sent](docs/ai.md).
- Read every line of it. Timepass is open source.

## Install

Timepass runs on macOS 13 or later, on Apple silicon and Intel Macs. Open Terminal and run:

```bash
curl -L -o /tmp/TimepassPanel.zip https://github.com/Bhagat028/timepass/releases/latest/download/TimepassPanel.zip
unzip -oq /tmp/TimepassPanel.zip -d /Applications
open /Applications/TimepassPanel.app
```

An hourglass appears in the menu bar and the panel opens.

To download it in a browser, or to build it yourself, follow the [install guide](docs/install.md).

## What it connects to

Nothing has to be connected. Turn on what you want from the menu: right-click the panel
or the hourglass.

| Connect | What you get |
| --- | --- |
| Structured, Calendar, Reminders, Todoist | Your planned tasks in the panel. Timepass only reads them |
| Safari, Brave, Chrome | The website you are on, not only the browser |
| An AI assistant | Answers about your time, and a day planned from your own numbers |
| OpenRouter | New apps and sites sorted into work or distraction for you |

[Bring your plan from another planner](docs/planners.md) and [use Timepass with AI](docs/ai.md)
say how to turn each one on.

## Your garden

Every task you stay on adds a plant to this month's garden. As it grows, new plants open
and animals move in.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screens/time-map-garden-dark.webp">
  <img src="docs/screens/time-map-garden-light.webp" alt="The Garden tab: this month's garden with the plant for each task, the next plant to open, and the animals">
</picture>

The days in the pictures are made up.

## Docs

- [Install, update and uninstall](docs/install.md)
- [Use the panel](docs/panel.md)
- [Read the time map](docs/time-map.md)
- [See what Timepass sees and saves](docs/tracking.md)
- [Bring your plan from another planner](docs/planners.md)
- [Use Timepass with AI](docs/ai.md)
- [Connect to the MCP server](docs/mcp.md)
- [Work on Timepass](docs/development.md)
- [Contribute](.github/CONTRIBUTING.md) or [report a security problem](.github/SECURITY.md)

## Thanks

The idea of a plant that grows while you focus comes from the Forest app. Timepass isn't
connected to Forest.

The garden pictures are rendered from free models by [Polyfork](https://polyfork.dev), under
CC BY 4.0. Every model is listed in [garden-trees-CREDITS.md](garden-trees-CREDITS.md). The
icons are [Phosphor Icons](https://phosphoricons.com), MIT, and
[Simple Icons](https://simpleicons.org). Brand marks belong to their owners and only show
which app or site is meant.

## Licence

[GNU General Public License, version 3](LICENSE). Copyright (c) 2026 inatom.surya.

The garden pictures stay under CC BY 4.0, and the icons keep their own licences, noted at
the top of `icons.js`.
