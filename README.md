# Notch

A free notch for the top of your Mac's screen. It stays hidden until you move the mouse to the top center, then drops down. It works on Macs with or without a real notch, on macOS 14 or later.

## What's in it

- **Music**: controls for the Spotify app, with lyrics that follow along. Songs with word timing fill in word by word. Lyrics come from [LRCLIB](https://lrclib.net), a free database, so some songs are missing.
- **Links**: websites, apps and folders, one click away.
- **Clipboard**: things you copied, so you can copy them again. Kept in memory only, and items marked private by password managers are skipped.
- **Reminders and calendar**: Apple's own, so they match your iPhone. Type "call mom tomorrow at 5pm" to add one.
- **Notes, a timer, a file shelf**, and a switch that keeps your Mac awake.

Turn off anything you don't want: right-click its tab, or use the ••• menu. **Customize** has the rest.

## Keys

| Keys | What they do |
| --- | --- |
| Control-Option-N | Open or close |
| Left, Right, or Command-1 to 7 | Change tabs |
| Escape | Close |

## What leaves your Mac

Song titles, artists, albums and lengths go to LRCLIB to find lyrics. Album covers come from Spotify. The icon for a saved website is requested from that website. Nothing else is sent, and there is no account or tracking.

## Building it

Needs Apple's command line tools (`xcode-select --install`) and [bun](https://bun.sh).

    ./build.sh        # builds Notch.app and prints where it is
    ./build.sh all    # for Apple silicon and Intel
    ./build.sh test   # NotchTest.app, which clicks through itself with made-up data
    bun test engine

`engine/js-yaml.mjs` is [js-yaml](https://github.com/nodeca/js-yaml), MIT license.
