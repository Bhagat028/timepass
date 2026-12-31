# Design

These are design drafts for the next version, made on 25 December 2026. The app has moved
on in places since then: the time map now has a different look, as the pictures in the
[README](../../README.md) show.

| Screen | Picture |
| --- | --- |
| Widget, five states | [screens/widget.webp](screens/widget.webp) |
| Dashboard, Day | [screens/dashboard-day.webp](screens/dashboard-day.webp) |
| Dashboard, Week | [screens/dashboard-week.webp](screens/dashboard-week.webp) |
| Dashboard, Garden | [screens/dashboard-garden.webp](screens/dashboard-garden.webp) |
| Dashboard, Garden, Stages | [screens/dashboard-garden-stages.webp](screens/dashboard-garden-stages.webp) |

[user-flow.html](user-flow.html) walks through a day step by step. Under each step it says
what the code could already do on 25 December 2026: ready, partly, or missing.

The day in the pictures is made up.

The third tab is called **Garden**.

## Rules

- **Colours** are bright and few: green `#58CC02` and `#58A700`, pale green `#D7FFB8`,
  blue `#1CB0F6`, red `#FF4B4B` and `#EA2B2B`, yellow `#FFC800`. Text is `#4B4B4B`,
  `#777777` and `#AFAFAF`. Lines are `#E5E5E5`.
- **The font** in the pictures is Atkinson Hyperlegible Next, chosen because it is easy
  to read. The app does not bundle it yet.
- **The widget keeps the layout the app has.** One thing changes colour, the ring: green
  on the task, yellow at the first warning, red at the second. Nothing else changes colour.
- **Warning times.** Yellow after 2 minutes of drifting, with one beep. Red after 10
  minutes, with two beeps. On a short task red comes sooner: when half of the drifting the
  plant can take is used up, so red always comes before the plant dries. The plant dries
  when a quarter of the task has gone to distractions. Going back to work clears the warning.
- **The circle shows today's garden**, not the whole garden and not one plant alone.
- **The garden keeps growing.** Every plant kept alive stays for good. A plant that dried
  up does not count, and takes nothing away.
- **Flowers are for short tasks, trees for long ones**, as the app does now.

## Not built when this was written

- A moment when a new stage opens.
- Saving each plant once, with its kind and what took it. Today plants are worked out
  again from old days, so an old plant can change.
- Warnings that add up over a whole task. Today the warning follows the drift that is
  going on now, and starts again after any work in between.
- Done for a task that came from Structured.
- The new colours and the font on the rest of the window. The Day and Week pages have
  them; the green frame around them, the Garden tab and the Topics tab do not yet.
- The Garden tab as one land. Today the app shows the plants month by month.
