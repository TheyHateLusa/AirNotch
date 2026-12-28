# AirNotch

A free, open source notch for the top of your Mac's screen. It stays hidden until you move the mouse to the top center, then drops down. It works on Macs with or without a real notch, on macOS 14 or later. The Liquid Glass look needs macOS 26; older versions get frosted glass.

## What's in it

- **Music**: controls for the Spotify and Apple Music apps, with lyrics that follow along. Songs with word timing fill in word by word. Lyrics come from [LRCLIB](https://lrclib.net), a free database, so some songs are missing.
- **Links**: websites, apps and folders, one click away.
- **Clipboard**: things you copied, so you can copy them again.
- **Reminders and calendar**: Apple's own, so they match your iPhone. Type "call mom tomorrow at 5pm" to add one.
- **Notes, a timer, a file shelf**, and a switch that keeps your Mac awake.

Turn off anything you don't want: right-click its tab, or use the ••• menu. **Customize** has the rest.

## Is it safe?

You can read all of the code here, or build it yourself with the steps below.

**What leaves your Mac:** song titles, artists, albums and lengths go to LRCLIB to find lyrics. Album covers come from Spotify. For Apple Music they come from the Music app itself, or from Apple's public song search (itunes.apple.com) when the app has none, which gets the title and artist. The icon for a saved website is requested from that website. Nothing else is sent. There is no account, no ads and no tracking.

**What it asks for, and only when you use that part:**

| macOS asks about | Why |
| --- | --- |
| Controlling Spotify or Music | To see what's playing, and to pause, skip and scrub |
| Reminders | To show, add and check off your reminders |
| Calendars | To show your next events and their call links |

**Your clipboard** is kept in memory only. It is never saved or sent, it clears when you quit, and items that password managers mark as private are skipped.

**Opening it the first time:** AirNotch isn't registered with Apple, which costs $99 a year, so macOS will warn you. Open it once, then go to System Settings, Privacy & Security, and choose Open Anyway.

## Keys

| Keys | What they do |
| --- | --- |
| Control-Option-N | Open or close |
| Left, Right, or Command-1 to 7 | Change tabs |
| Escape | Close |

## Building it

Needs Apple's command line tools for macOS 26 (`xcode-select --install`) and [bun](https://bun.sh).

    ./build.sh        # builds AirNotch.app and prints where it is
    ./build.sh all    # for Apple silicon and Intel
    ./build.sh test   # AirNotchTest.app, which clicks through itself with made-up data
    bun test engine

## License

[MIT](LICENSE). `engine/js-yaml.mjs` is [js-yaml](https://github.com/nodeca/js-yaml), also MIT ([license](engine/js-yaml.LICENSE)). AirNotch isn't affiliated with Apple, Spotify or LRCLIB.
