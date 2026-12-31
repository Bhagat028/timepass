# Installing, updating and uninstalling

[Back to the README](../README.md)

Timepass runs on macOS 13 or later, on Apple silicon and Intel Macs.

## Install with Terminal

```bash
curl -L -o /tmp/TimepassPanel.zip https://github.com/Bhagat028/timepass/releases/latest/download/TimepassPanel.zip
unzip -oq /tmp/TimepassPanel.zip -d /Applications
open /Applications/TimepassPanel.app
```

This is the easy way, because macOS does not stop an app that Terminal downloaded.

## Install with a browser

1. Download `TimepassPanel.zip` from the [latest release](https://github.com/Bhagat028/timepass/releases/latest).
2. Open the zip and move **TimepassPanel** to your Applications folder.
3. macOS blocks an app from a browser unless its maker pays Apple to check it, and Timepass
   does not. Tell macOS that you trust it:

   ```bash
   xattr -dr com.apple.quarantine /Applications/TimepassPanel.app
   ```

4. Open TimepassPanel.

To be sure the download is the one that was published, compare its checksum with the one
in the release notes:

```bash
shasum -a 256 ~/Downloads/TimepassPanel.zip
```

## Build it yourself

It needs Apple's command line tools and nothing else: no Xcode, no project file and no
signing certificate.

```bash
xcode-select --install        # only if you don't have the tools yet
git clone https://github.com/Bhagat028/timepass.git
cd timepass
./mac/build.sh
cp -R build/TimepassPanel.app /Applications/
open /Applications/TimepassPanel.app
```

`./mac/build.sh` makes `build/TimepassPanel.app` with an ad-hoc signature, for the kind of
Mac that built it. To try a build without installing it, run
`./mac/build.sh && open build/TimepassPanel.app`.

## The first time it opens

An hourglass appears in the menu bar and the panel opens. Timepass shows three screens:
what it is, what it would like to read and why, and a first task.

It signs itself up to open at login the first time it runs, so it comes back on its own
after a restart. The **Open at login** menu item turns that off and on again.

Run it from `/Applications` rather than from `build/`: the login item records the path
it was registered from, so an app that later moves or gets rebuilt away won't launch.

## Updating

Quit Timepass: right-click the hourglass and choose **Quit Timepass Panel**. Then run the
three Terminal lines above again. If you built it yourself, run `git pull` in the
`timepass` folder, then `./mac/build.sh` and the `cp` line again.

## Uninstalling

1. Turn off **Open at login** in the menu, then quit Timepass.
2. Delete the app:

   ```bash
   rm -rf /Applications/TimepassPanel.app
   ```

3. Delete what it saved, which is your recorded days and your settings:

   ```bash
   rm -rf ~/Library/Application\ Support/TimepassPanel
   defaults delete com.bhagat.timepasspanel
   ```

4. If you gave it a key for OpenRouter, Structured or Todoist, take it out of the Keychain:

   ```bash
   security delete-generic-password -s "TimepassPanel OpenRouter" -a openrouter
   security delete-generic-password -s "TimepassPanel Structured" -a structured
   security delete-generic-password -s "TimepassPanel Todoist" -a todoist
   ```

5. Take back the permissions you gave it:

   ```bash
   tccutil reset All com.bhagat.timepasspanel
   ```

If an AI assistant was pointed at `TimepassMCP`, remove that entry from its settings too.
