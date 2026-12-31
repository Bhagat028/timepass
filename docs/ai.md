# Timepass and AI

[Back to the README](../README.md)

## Ask an AI about your time

`TimepassMCP`, inside the app, is an MCP server. Four tools tell your time:
`get_planning_facts`, `get_last_hour`, `get_day` and `get_days`. Four more say what it counts
as: `get_stretches`, `set_label`, `list_labels` and `undo_label`. Point any MCP client at

    /Applications/TimepassPanel.app/Contents/MacOS/TimepassMCP

[The MCP server](mcp.md) has the settings block for a client, every tool with its arguments,
and a way to try it from Terminal.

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

## Sorting apps and sites with AI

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
