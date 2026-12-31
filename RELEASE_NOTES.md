BatteryBar v0.4.0 for macOS 13 or later on Apple silicon and Intel Macs.

- New **Keep Awake with Lid Closed** option in the menu lets downloads, builds and other background tasks continue with the lid closed, on battery or plugged in.
- The battery outline turns cyan while Keep Awake is on.

Keep Awake disables sleep for the whole Mac, even after you quit BatteryBar, and macOS asks for administrator approval to change it. Keep the Mac ventilated and turn the option off before putting it in a bag. To restore normal sleep manually, run `sudo pmset -a disablesleep 0`.

Download BatteryBar-0.4.0.zip and move BatteryBar to Applications. The app is ad-hoc signed and unnotarized. macOS may block it on first launch.

Verify the download with `shasum -a 256 -c BatteryBar-0.4.0.zip.sha256` in the folder containing both files.
