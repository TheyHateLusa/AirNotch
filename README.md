<img src="docs/icon.png" width="128" alt="AirNotch logo: a black notch at the top of a sky blue tile">

# AirNotch

Something convenient for your Mac, at a convenient price: free.

AirNotch hides at the top of your screen. Move your mouse to the top center and it drops down with your music, live lyrics, reminders, clipboard and more. Move away and it's gone again.

I wanted a notch app that felt premium without costing anything, so this one is free, and all of the code is here for anyone to read.

![AirNotch open on the music page, with the current lyric lit up word by word. The song is made up.](docs/music.jpg)

## Get it on your Mac

You need macOS 14 or later.

1. Download **AirNotch.zip** from the [latest release](https://github.com/TheyHateLusa/AirNotch/releases/latest). Open it, then drag AirNotch into your Applications folder.
2. Open AirNotch. Your Mac will warn you about it and won't let it run yet. That's because I haven't registered it with Apple, which costs $99 a year.
3. Go to System Settings, then Privacy & Security. Scroll down and click **Open Anyway**.
4. Move your mouse to the top center of your screen and say hi.

So far I've only tried it on my own Mac, which runs macOS 26 and doesn't have a real notch. It's made to work on Macs that do have one, and on older versions of macOS, but I can't promise it's perfect there yet. If something looks off, [tell me about it](https://github.com/TheyHateLusa/AirNotch/issues). The Liquid Glass look needs macOS 26, and older versions get frosted glass.

## What you can do with it

- **Music:** play, pause and skip in Spotify or Apple Music, with lyrics that follow along. Some songs light up word by word. For Apple Music songs, it uses the lyrics the Music app has already saved on your Mac. Everything else comes from [LRCLIB](https://lrclib.net), a free database, so some songs won't have any.
- **Links:** keep your favorite websites, apps and folders one click away.
- **Clipboard:** find something you copied earlier and copy it again.
- **Reminders and calendar:** these are the same ones on your iPhone. Type "call mom tomorrow at 5pm" and it's added. Leave out the time, like "pay rent friday", and it's due that day.
- **Sound and Bluetooth:** switch speakers, connect your headphones, check their battery, or mute your mic in every app at once.
- **System monitor:** see how hard your Mac is working, plus memory, storage, battery and network.
- **Screen time:** see how long you spend in each app. It doesn't count anything until you start it.
- **Discord:** jump straight to your favorite chats and channels. It can't read messages or control calls, because Discord doesn't allow that without its approval.
- **The little things:** notes, a timer, a shelf to hold files, and a switch that keeps your Mac awake.

You choose what shows up. Press **+** to add, remove or reorder things. Sound, System monitor, Screen time and Discord are off until you add them. For colors and everything else, open the ••• menu and pick **Customize**.

## Is it safe?

It's fair to ask that about any app from the internet. There's no account, no ads and no tracking. You can read all of the code here, or build the app yourself.

AirNotch does go online for a few things, like lyrics and album covers. This is all of it:

| Service | What it gets | When |
| --- | --- | --- |
| [LRCLIB](https://lrclib.net) | Song title, artist, album and length | A song starts, unless Apple Music already saved its lyrics |
| Spotify's image server | A request for the album cover | A Spotify song starts |
| Apple's public song search (itunes.apple.com) and image server | Song title and artist, then a request for the cover | An Apple Music song has no cover in the Music app |
| Websites you save in Links | A request for their icon | You add one, and when AirNotch starts |

Like any website you visit, these can see your internet address. Nothing else gets sent. The Discord widget only opens the Discord app, or discord.com if you don't have it.

Your Mac will ask your permission for some features, but only when you use them:

| macOS asks about | Why |
| --- | --- |
| Controlling Spotify or Music | To see what's playing, and to pause, skip and scrub |
| Apple Music and your media library | To read the lyrics the Music app has saved. If you say no, LRCLIB is used |
| Reminders | To show, add and check off your reminders |
| Calendars | To show your next events and their call links |
| Bluetooth | To connect or disconnect a device when you click it |

**Apple Music lyrics** are read from the Music app's own files on your Mac. AirNotch only opens the entries about lyrics, never changes them, and never sends them anywhere. Apple could change how it saves them, and then LRCLIB takes over.

**What you copy** stays in your Mac's memory. It's never saved or sent anywhere, and it's gone when you quit. Anything your password manager marks as private is skipped. Press **Pause** to stop collecting or **Delete all** to wipe it. Removing the widget does both.

**Your screen time** stays on your Mac for 30 days, in one file: `~/Library/Application Support/AirNotch/screentime.json`. **Delete all** removes it.

## Prefer the keyboard?

| Press | To |
| --- | --- |
| Control-Option-N | Open or close AirNotch |
| Left, Right, or Command-1 to 9 | Change tabs |
| Tab, then Space | Move through the buttons and press one (when you opened it with the shortcut) |
| Up or Down, on the song bar | Skip ahead or back 10 seconds |
| Space or Delete, on a shelf file | Open it, or take it off the shelf |
| Escape | Close it |

## Build it yourself

This part is for developers. You need Apple's command line tools for macOS 26 (`xcode-select --install`) and [bun](https://bun.sh).

    ./build.sh        # builds AirNotch.app and prints where it is
    ./build.sh all    # for Apple silicon and Intel
    ./build.sh test   # AirNotchTest.app, which clicks through itself with made-up data
    bun test engine

## License

AirNotch is free to use, change and share under the [MIT license](LICENSE). It includes [js-yaml](https://github.com/nodeca/js-yaml) (`engine/js-yaml.mjs`), which is [also MIT](engine/js-yaml.LICENSE). AirNotch isn't affiliated with Apple, Spotify, Discord or LRCLIB.
