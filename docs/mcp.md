# The MCP server

[Back to the README](../README.md)

`TimepassMCP` is how another program reads what Timepass saved. It is a
[Model Context Protocol](https://modelcontextprotocol.io) server that ships inside the
app. Timepass has no other API, and nothing in it listens on the network.

[Timepass and AI](ai.md) says what an assistant can do with it. This page is the reference.

## Connect a client

The server talks over standard input and output, one JSON message per line. It takes no
arguments and needs no key. Most MCP clients accept a block like this in their settings:

```json
{
  "mcpServers": {
    "timepass": {
      "command": "/Applications/TimepassPanel.app/Contents/MacOS/TimepassMCP"
    }
  }
}
```

It reads the saved files itself, so it answers when the panel is closed too. It speaks
protocol versions `2025-06-18`, `2025-03-26` and `2024-11-05`.

## Tools

Every answer is plain text written for a model to read, not JSON.

The same list as the server gives it to a client, with the full input schemas, is in
[mcp-tools.json](mcp-tools.json).

| Tool | Arguments | Answer |
| --- | --- | --- |
| `get_planning_facts` | none | From the last 28 days: how much work a usual day holds, the best and weak hours, where you drift, how planned tasks went, and what is planned for the next 7 days |
| `get_last_hour` | none | The last 60 minutes in order, each app or site marked work, distraction or not sorted |
| `get_day` | `date` (`YYYY-MM-DD`, default today) | Totals, top apps and sites, each planned task with what happened during it, and a timeline |
| `get_days` | `days` (1 to 60, default 7) | Totals per day, top apps and sites, and the hour with the most distraction |
| `get_stretches` | `app` (optional), `days` (1 to 28, default 7) | Stretches of time with the task and the apps around them. Without `app`, only time that is not sorted yet |
| `list_labels` | none | The labels saved so far, each with the id that undoes it |
| `set_label` | `app`, `label`, `applies_to`, `user_agreed`, and for some cases `task`, `date`, `from`, `to` | Saves what an app or site counts as |
| `undo_label` | `id` (from `list_labels`) | Removes one label |

For `set_label`:

- `app` is an id as the other tools print it in square brackets, such as `site:figma.com`,
  or the name.
- `label` is `work`, `distraction`, `personal` or `planned break`.
- `applies_to` is `always`, `task` (then give `task`, the name of the planned task) or
  `stretch` (then give `date` as `YYYY-MM-DD`, and `from` and `to` as `HH:MM`, 24 hours).
- `user_agreed` must be `true`. Without it nothing is saved.

## What it can change

Six of the eight tools only read. `set_label` and `undo_label` write to one file,
`labels.json`, which is laid over the recorded days when they are read. The days
themselves are never changed, so undoing a label brings a day back as it was.

The server never returns page names. It returns app, site and task names with times, and
those go to whichever AI the client uses.

## Try it from Terminal

```bash
printf '%s\n' \
  '{"jsonrpc":"2.0","id":1,"method":"tools/list"}' \
  '{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"get_day","arguments":{}}}' \
  | /Applications/TimepassPanel.app/Contents/MacOS/TimepassMCP
```

The first line of the reply lists the tools with their input schemas. The second holds the
day as text. On a Mac with nothing recorded yet it reads:

```
# 2026-12-31 (today, up to 12:44)
No time recorded.

Plan: none known
```

A call that cannot be answered comes back with `"isError": true` and a sentence that says
why, such as `date must look like 2026-12-15`.

The code is in `Sources/FocusCore/TimeMCP.swift`, with its tests in
`Sources/FocusCoreTests/TimeMCPTests.swift`. A test in `MCPDocsTests.swift` fails when this
page or `mcp-tools.json` falls behind the server.
