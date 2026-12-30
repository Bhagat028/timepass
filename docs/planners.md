# Where your plan comes from

[Back to the README](../README.md)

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
