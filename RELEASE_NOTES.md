BatteryBar v0.2.0 is the first downloadable universal build for Apple silicon and Intel Macs running macOS 13 or later.

- New glass battery app icon with all ten standard and Retina sizes.
- Auto learns a charge limit after 20 seconds of stable readings. Opening the menu repeatedly no longer sets a false limit.
- Improved time estimates and handling of missing battery data.
- Fewer menu bar redraws and charger queries.

Download **BatteryBar-0.2.0.zip**, unzip it and move BatteryBar to Applications. The app is ad-hoc signed and has not been notarized by Apple. macOS may block it on first launch. You can also build from the tagged source using the README.

To verify the download, put the ZIP and its matching checksum in the same folder and run `shasum -a 256 -c BatteryBar-0.2.0.zip.sha256` there.
