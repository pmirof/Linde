<div align="center">

<img src="AppIcon.png" width="112" alt="">

# Linde

Music, calendar, volume and brightness, in your Mac's notch.

**[Download Linde](https://github.com/pmirof/Linde/releases/latest/download/Linde.dmg)**

<sub>[Castellano](README.md) · [Català](README.ca.md) · English</sub>

</div>

![The notch opens to show the current song and the next event, followed by a volume notice and a Focus notice](docs/linde.gif)

## What it does

- **Music.** Shows the cover of what's playing in Apple Music or Spotify. Open the panel for the controls, or swipe sideways on the notch with two fingers to change song.
- **Volume and brightness.** Replaces the macOS pop-ups with a 16-step bar.
- **Calendar.** Your next event, plus the seven days ahead.
- **Focus and battery.** Tells you when a Focus turns on and when you plug in the charger.

Click the notch to open it, or swipe down with two fingers. The wave icon in the menu bar opens it too. For now, the app itself is in Spanish only.

## Install

1. Download [Linde.dmg](https://github.com/pmirof/Linde/releases/latest/download/Linde.dmg) and open it.
2. Drag Linde to Applications.
3. The first time, your Mac will block it because it isn't verified by Apple yet. Go to **System Settings > Privacy & Security** and click **Open Anyway**.

You need an Apple silicon Mac with macOS 14 or later.

When it opens, Linde explains which permissions it uses and only asks for the ones you choose.

## Build it

```sh
bash scripts/build-app.sh
open dist/Linde.app
```

## License

[MIT](LICENSE). Use it and change it, as long as you keep the copyright notice.
