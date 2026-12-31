<img src="docs/icon.png" width="128" height="128" align="right" alt="BatteryBar app icon">

# BatteryBar

**The battery details macOS doesn't show you, in a tiny native menu bar icon.**

The built-in battery icon tells you a percentage and not much else. BatteryBar shows how fast you're charging, how long until you hit your charge limit, and how long you've got left on battery, all at a glance, in an icon that still looks like a battery.

<p align="center">
  <img src="docs/states.png" width="320" alt="Outlined BatteryBar with an attached tip in light and dark menu bars, with CPU and GPU load rings: charging, at the charge limit, on battery, Low Power Mode, low battery and a cyan outline for Keep Awake">
</p>

## What you get

- 🔋 **Percentage, big and clear**, on the top line
- ⏱️ **Time to full, or to your charge limit:** charging to 80%? It counts down to 80%, not 100%
- ⏳ **Time left on battery**, when you're unplugged
- ⚡ **Charging wattage** shows the power going into the battery
- 🍃 **Low Power Mode indicator**, a small leaf, no distracting color change
- 🎯 **Smart charge limit:** set it in the menu, or leave it on **Auto** and BatteryBar learns the level where your Mac stops charging (macOS's limit, AlDente, etc.). At the limit the battery shows as **Full**
- 🔴 **Low battery warning:** the battery turns red at 20% or less
- 🖥️ **CPU and GPU load:** two small rings, CPU on the left and GPU on the right, show how hard your Mac is working. You can turn them off in the menu
- 🌗 **Light and dark menu bars**, native look, crisp on Retina
- 💻 **Keep Awake with Lid Closed** lets background tasks continue while the display is closed. Choose 15 minutes to 8 hours, type your own number of minutes, or leave it on until you turn it off. The battery outline turns cyan while it is on, and the menu shows the time left. [How it works](#keep-awake)

Click the icon for the details: smoothed battery power, charger rating, estimated health, cycle count and temperature when available, plus quick links to Battery Settings and **Open at Login**.

## Light by design

- **Lightweight** — reads the battery and system load about every 10 seconds and on power changes. Only requests a redraw when the visible reading changes. Charger details are queried when you open the menu while plugged in.
- **Small** — Swift and macOS system frameworks, with no third-party dependencies or background helpers.
- **Private:** no network access, no analytics, no accounts. Nothing leaves your Mac.
- **Native:** AppKit + SF Symbols, Universal binary (Apple silicon and Intel).

## Install

BatteryBar needs macOS 13 Ventura or later.

### Homebrew (recommended)

```sh
brew install luckyshot/tap/batterybar
open "$(brew --prefix)/opt/batterybar/BatteryBar.app"
```

The formula builds BatteryBar from source, which usually takes under a minute, and keeps the app in Homebrew's folder.

To show it in Applications, add a link. You only need to do this once, as it keeps working after updates:

```sh
ln -s "$(brew --prefix)/opt/batterybar/BatteryBar.app" /Applications/
```

If you uninstall BatteryBar later, move the link to the Trash too.

To update, quit BatteryBar from its menu, then run:

```sh
brew update && brew upgrade luckyshot/tap/batterybar
open "$(brew --prefix)/opt/batterybar/BatteryBar.app"
```

### Download

[Download the latest universal ZIP](https://github.com/luckyshot/batterybar/releases/latest), unzip it and move BatteryBar to Applications. The download is ad-hoc signed and unnotarized, so macOS may block the first launch: if it does, open **System Settings → Privacy & Security** and click **Open Anyway**. Each release includes a SHA-256 checksum (`shasum -a 256 -c BatteryBar-<version>.zip.sha256`).

### Build from source

Install the Xcode Command Line Tools (`xcode-select --install`), then:

```sh
git clone https://github.com/luckyshot/batterybar.git
cd batterybar
./build.sh
mv build/BatteryBar.app /Applications/
open /Applications/BatteryBar.app
```

### After installing

Click the icon and turn on **Open at Login**.

To hide the built-in battery icon, set Battery to not show in **System Settings → Menu Bar** (on older macOS versions: **System Settings → Control Center → Battery → Don't Show in Menu Bar**).

## Reading the icon

| You see | Means |
|---|---|
| `72%` ⚡ / `0:16   35 W` | Charging at 35 W, 16 minutes to your limit |
| `80%` / `Full` | Reached your charge limit (or 100%) |
| `63%` / `4:12` | On battery, about 4 h 12 min left |
| `63%` / `–:––` | On battery, macOS is still estimating |
| 🍃 | Low Power Mode is on |
| Red fill | 20% or less |
| Two rings | CPU (left) and GPU (right) load. Fuller means busier |
| `On hold` | Plugged in but paused below your limit (e.g. macOS Optimized Battery Charging) |

## CPU and GPU load

The rings fill in five steps. Click the icon for the exact percentages, or turn off **Show CPU and GPU Load** to hide the rings, stop the readings and make the icon narrower.

- CPU is the average across all cores since the last reading, so one fully busy core on a 10-core Mac shows as 10%.
- GPU is the latest value reported by the graphics driver. macOS doesn't document it, so the GPU ring is hidden on Macs that don't provide it.
- Readings are about 10 seconds apart, so short spikes may not show.

## Charge limit

**Charge Limit** changes the display and estimates only. It cannot stop your Mac from charging. Choose the setting that matches how you manage charging.

- **Auto** (default): BatteryBar remembers a level from 50% to 99% after at least 20 seconds of matching readings while plugged in, paused and below full. A higher reading clears it. Temporary pauses can look like limits, so choose a manual setting if Auto guesses wrong.
- **80%, 85%, 90%, 95%:** set it yourself.
- **None (100%):** uses macOS's own time-to-full estimate.

The battery fill is scaled to your limit: with an 80% limit, 80% shows as a completely full battery, and 40% as half full.

Time to a lower limit uses the remaining percentage, battery capacity and smoothed charging current. It can change as charging slows or your workload changes. If charging continues at or above the target, BatteryBar shows time to full. An unavailable estimate appears as `–:––`.

Battery power is estimated from current and voltage. It excludes power used directly by the Mac while plugged in, so it can be much lower than the charger rating.

## Keep Awake

This disables sleep for the whole Mac, on battery and on AC. macOS may ask for administrator approval when you change it.

- When the time is up, normal sleep returns by itself, even if you have quit BatteryBar. If the lid is still closed and no external display is in use, the Mac goes to sleep.
- Choosing another time replaces the current one.
- If you restart the Mac before the time is up, the timer is lost and sleep may stay disabled. The outline stays cyan if so: choose **Off** in the menu.
- Keep the Mac ventilated, and choose **Off** before packing it away.
- To restore normal sleep manually, run `sudo pmset -a disablesleep 0`.

## For developers

- `./build.sh` builds a Universal, ad-hoc signed app into `build/`.
- Run `./test.sh && ./package.sh` to verify the app and create a ZIP and SHA-256 checksum. Pushing a version tag matching `Info.plist` (for example `v0.4.0`) publishes these files to GitHub Releases. Update `RELEASE_NOTES.md` before tagging.
- `./test.sh` runs synthetic battery, limit, load and Keep Awake timer checks, builds the app, checks both architectures and exercises preview rendering. Run it in a logged-in macOS session.
- `Sources/Battery.swift` decodes battery readings and tracks charge limits. `Sources/Load.swift` reads CPU and GPU load. `Sources/Sleep.swift` reads the system sleep setting and builds the Keep Awake commands. `Sources/main.swift` handles IOKit, the menu bar, login items and preview rendering.

Generate the light and dark examples with a fixed 80% target. Omit `--samples` to include a live reading.

```sh
build/BatteryBar.app/Contents/MacOS/BatteryBar --render build/samples.png --samples
```

## License

[GPL-3.0](LICENSE). Free to use, study, change and share.
