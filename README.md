# BatteryBar

**The battery details macOS doesn't show you, in a tiny native menu bar icon.**

The built-in battery icon tells you a percentage and not much else. BatteryBar shows how fast you're charging, how long until you hit your charge limit, and how long you've got left on battery, all at a glance, in an icon that still looks like a battery.

<p align="center">
  <img src="docs/states.png" width="320" alt="BatteryBar in light and dark menu bars: charging, at the charge limit, on battery, Low Power Mode and low battery">
</p>

## What you get

- 🔋 **Percentage, big and clear**, on the top line
- ⏱️ **Time to full, or to your charge limit:** charging to 80%? It counts down to 80%, not 100%
- ⏳ **Time left on battery**, when you're unplugged
- ⚡ **Charging wattage**, so you know if that charger (or cable) is actually any good
- 🍃 **Low Power Mode indicator**, a small leaf, no distracting colour change
- 🎯 **Smart charge limit:** set it in the menu, or leave it on **Auto** and BatteryBar learns the level where your Mac stops charging (macOS's limit, AlDente, etc.). At the limit the battery shows as **Full**
- 🔴 **Low battery warning:** the battery turns red at 20% or less
- 🌗 **Light and dark menu bars**, native look, crisp on Retina

Click the icon for the details: exact wattage, charger rating, battery health, cycle count and temperature, plus quick links to Battery Settings and **Open at Login**.

## Light by design

- **No measurable battery cost:** it reads macOS's own battery data (IOKit) every 10 seconds, and instantly when you plug in or unplug. ~0% CPU.
- **Tiny:** one Swift file, no dependencies, no frameworks, no background helpers.
- **Private:** no network access, no analytics, no accounts. Nothing leaves your Mac.
- **Native:** AppKit + SF Symbols, Universal binary (Apple silicon and Intel).

## Install

Requires macOS 13 Ventura or later and the Xcode Command Line Tools (`xcode-select --install`).

```sh
git clone https://github.com/luckyshot/batterybar.git
cd batterybar
./build.sh
mv build/BatteryBar.app /Applications/
open /Applications/BatteryBar.app
```

Then click the icon and turn on **Open at Login**.

Hide the built-in battery icon in **System Settings → Control Center → Battery → Don't Show in Menu Bar**.

## Reading the icon

| You see | Means |
|---|---|
| `72%` ⚡ / `0:16   35 W` | Charging at 35 W, 16 minutes to your limit |
| `80%` / `Full` | Reached your charge limit (or 100%) |
| `63%` / `4:12` | On battery, about 4 h 12 min left |
| `63%` / `–:––` | On battery, macOS is still estimating |
| 🍃 | Low Power Mode is on |
| Red fill | 20% or less |
| `On hold` | Plugged in but paused below your limit (e.g. macOS Optimised Charging) |

## Charge limit

macOS doesn't let other apps read the charge limit, so BatteryBar offers three ways to know it, in **Charge Limit** in the menu:

- **Auto** (default): when your Mac stays plugged in at the same level without charging, BatteryBar remembers that level. If it later charges beyond it, it forgets it again.
- **80%, 85%, 90%, 95%:** set it yourself.
- **None (100%):** uses macOS's own time-to-full estimate.

The battery fill is scaled to your limit: with an 80% limit, 80% shows as a completely full battery, and 40% as half full.

Up to around 80%, batteries charge at a near-constant rate, so the time to your limit is accurate.

## For developers

- `./build.sh` builds a Universal, ad-hoc signed app into `build/`.
- `BatteryBar --render out.png` draws every state (light and dark) to an image. Add `--samples` to leave out your live reading. This is how `docs/states.png` is made.

## License

[GPL-3.0](LICENSE). Free to use, study, change and share.
