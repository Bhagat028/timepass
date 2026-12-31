# Security

Timepass keeps a record of what you do on your Mac, and it holds the keys you give it for
OpenRouter, Todoist and Structured. A fault that exposes either one is a security problem.

## Report a problem

Please do not open a public issue. Go to the repository's **Security** tab and choose
**Report a vulnerability**. Only the maintainer sees the report.

Say what the problem is, how to make it happen, and which commit you tried it on. This is
a one-person project, so a reply can take a few days.

## What counts

- Another app, a website or the name of a page reading or changing what Timepass saved.
- Anything that makes Timepass run code it was not meant to run.
- A key leaving the Keychain, or showing up in a file or a log.
- Timepass sending something that [What Timepass sees and saves](../docs/tracking.md) and
  [Timepass and AI](../docs/ai.md) do not mention.

## Which version

There are no releases yet. Fixes go to `main`, so check against the newest commit there.
