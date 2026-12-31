# The time map

[Back to the README](../README.md)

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
  <source media="(prefers-color-scheme: dark)" srcset="screens/time-map-week-dark.webp">
  <img src="screens/time-map-week-light.webp" alt="The Week tab: time by kind of work, interruptions by day, and a heat map of focus and drift for each day">
</picture>

The week in the picture is made up.

The app sees apps and hours, not which task the work was for, so the pages never say
that a task was finished; "done" is only what you ticked off. The panel and the time map
share `garden.js` (trees and land), `story.js` (the day in words, topic colours) and
`icons.js`; the icons of your own apps come from the Mac.
