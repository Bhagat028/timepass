# Contributing to Timepass

Bug reports, ideas and pull requests are all welcome.

## Report a bug or suggest something

Open an [issue](https://github.com/Bhagat028/timepass/issues). For a bug, say what you did,
what you expected, what happened instead, and which macOS you are on.

A picture of the panel or the time map shows your day. Blur it, or leave it out, if you
would not want it public.

A security problem does not belong in an issue: see [SECURITY.md](SECURITY.md).

## Change the code

1. Build the app. It needs Apple's command line tools and nothing else.

   ```bash
   ./mac/build.sh
   ```

2. Make the change. [Working on Timepass](../docs/development.md) says where things are.
   Logic goes in `Sources/FocusCore`, which has no AppKit, so it can be tested on its own.

3. Run every test. It runs beside an installed Timepass and never touches its data.

   ```bash
   ./mac/test.sh
   ```

4. Format the Swift code. This uses the formatter that ships with Swift 6 and the
   settings in `.swift-format`.

   ```bash
   ./mac/format.sh
   ```

5. Open a pull request that does one thing, and say what it changes and why. If it changes
   how something looks, add a picture from before and after, with a made-up day.

Timepass has no dependencies and its pages have no build step. If a change needs either,
open an issue first so we can talk about it.

## Licence

Timepass is under the [GNU General Public License, version 3](../LICENSE). By sending a
pull request you agree that your change is under the same licence.
