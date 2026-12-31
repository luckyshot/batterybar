BatteryBar v0.5.0 for macOS 13 or later on Apple silicon and Intel Macs.

- **Keep Awake with Lid Closed** now lets you choose how long it stays on: 15 minutes to 8 hours, your own number of minutes, or until you turn it off.
- The menu shows the time left and when it ends.
- When the time is up, normal sleep returns by itself, even if you have quit BatteryBar. If the lid is still closed and no external display is in use, the Mac goes to sleep.

Keep Awake disables sleep for the whole Mac, and macOS asks for administrator approval to change it. If you restart the Mac before the time is up, the timer is lost and sleep may stay disabled: choose **Off** in the menu. Keep the Mac ventilated and choose **Off** before putting it in a bag. To restore normal sleep manually, run `sudo pmset -a disablesleep 0`.

Download BatteryBar-0.5.0.zip and move BatteryBar to Applications. The app is ad-hoc signed and unnotarized. macOS may block it on first launch.

Verify the download with `shasum -a 256 -c BatteryBar-0.5.0.zip.sha256` in the folder containing both files.
