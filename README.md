# AirNotch

A free, open source notch for the top of your Mac's screen. It stays hidden until you move the mouse to the top center, then drops down. It's made for Macs with or without a real notch, on macOS 14 or later, but has only been tried on a Mac without one, running macOS 26. The Liquid Glass look needs macOS 26; older versions get frosted glass.

![AirNotch open on the music page, with the current lyric lit up word by word. The song is made up.](docs/music.jpg)

## Download

1. Get **AirNotch.zip** from the [latest release](https://github.com/TheyHateLusa/AirNotch/releases/latest), open it, and drag AirNotch into Applications.
2. Open it. macOS will warn you, because AirNotch isn't registered with Apple, which costs $99 a year.
3. Go to System Settings, Privacy & Security, scroll down, and choose **Open Anyway**.
4. Move your mouse to the top center of the screen.

## What's in it

- **Music**: controls for the Spotify and Apple Music apps, with lyrics that follow along. Songs with word timing fill in word by word. Lyrics come from [LRCLIB](https://lrclib.net), a free database, so some songs are missing.
- **Links**: websites, apps and folders, one click away.
- **Clipboard**: things you copied, so you can copy them again.
- **Reminders and calendar**: Apple's own, so they match your iPhone. Type "call mom tomorrow at 5pm" to add one.
- **Sound and Bluetooth**: switch speakers, connect or disconnect paired devices, see their battery, and mute your mic in every app at once.
- **System monitor**: processor, memory, storage, battery and network.
- **Screen time**: how long each app is in front. Off until you start it.
- **Discord**: one-click jumps to the chats and channels you choose. It can't read messages or control calls, because Discord doesn't allow that without its approval.
- **Notes, a timer, a file shelf**, and a switch that keeps your Mac awake.

Press **+** to add, remove or reorder them. Sound, System monitor, Screen time and Discord start off. **Customize**, in the ••• menu, has the rest.

## Is it safe?

You can read all of the code here, or build it yourself with the steps below.

**Every outside service it talks to:**

| Service | What it gets | When |
| --- | --- | --- |
| [LRCLIB](https://lrclib.net) | Song title, artist, album and length | A song starts and lyrics are needed |
| Spotify's image server | A request for the album cover | A Spotify song starts |
| Apple's public song search (itunes.apple.com) and image server | Song title and artist, then a request for the cover | An Apple Music song has no cover in the Music app |
| Websites you save in Links | A request for their icon | You add one, and when AirNotch starts |

Like any website you visit, these can see your internet address. Nothing else is sent. There is no account, no ads and no tracking. The Discord widget only opens the Discord app, or discord.com if you don't have it.

**What it asks for, and only when you use that part:**

| macOS asks about | Why |
| --- | --- |
| Controlling Spotify or Music | To see what's playing, and to pause, skip and scrub |
| Reminders | To show, add and check off your reminders |
| Calendars | To show your next events and their call links |
| Bluetooth | To connect or disconnect a device when you click it |

**Your clipboard** is kept in memory only. It is never saved or sent, it clears when you quit, and items that password managers mark as private are skipped. **Pause** stops collecting, **Delete all** removes everything, and removing the widget does both.

**Screen time** is kept in one file on your Mac, `~/Library/Application Support/AirNotch/screentime.json`, for 30 days. **Delete all** removes the file.

## Keys

| Keys | What they do |
| --- | --- |
| Control-Option-N | Open or close |
| Left, Right, or Command-1 to 9 | Change tabs |
| Tab, then Space | Move through the buttons and press one, after opening with the shortcut |
| Escape | Close |

## Building it

Needs Apple's command line tools for macOS 26 (`xcode-select --install`) and [bun](https://bun.sh).

    ./build.sh        # builds AirNotch.app and prints where it is
    ./build.sh all    # for Apple silicon and Intel
    ./build.sh test   # AirNotchTest.app, which clicks through itself with made-up data
    bun test engine

## License

[MIT](LICENSE). `engine/js-yaml.mjs` is [js-yaml](https://github.com/nodeca/js-yaml), also MIT ([license](engine/js-yaml.LICENSE)). AirNotch isn't affiliated with Apple, Spotify, Discord or LRCLIB.
