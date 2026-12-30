# Installing and updating

[Back to the README](../README.md)

The three steps to build and install Timepass are in the README. This is what happens after them.

An hourglass appears in the menu bar and the panel opens. The first time, Timepass shows
three screens: what it is, what it would like to read and why, and a first task.

It signs itself up to open at login the first time it runs, so it comes back on its own
after a restart. The **Open at login** menu item turns that off and on again.

Run it from `/Applications` rather than from `build/`: the login item records the path
it was registered from, so an app that later moves or gets rebuilt away won't launch.
To try a build without installing it, run `./mac/build.sh && open build/TimepassPanel.app`.

To update, quit Timepass (right-click the hourglass and choose **Quit Timepass Panel**),
run `git pull` in the `timepass` folder, then `./mac/build.sh` and step 3 again.
