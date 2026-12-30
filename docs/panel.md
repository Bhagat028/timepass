# Using the panel

[Back to the README](../README.md)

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

Use the view picker for the
**Task timer** or **Clock**. The clock's green ring shows what's left of the
current hour in five-minute segments. Clock also shows how much of the hour has
passed and the time left until your configured day ends. Set **Day ends** to
**12a** for a countdown to midnight.
