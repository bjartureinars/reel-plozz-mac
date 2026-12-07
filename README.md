# Reel Plozz for Mac

A Mac app for [Reel](https://github.com/bjartureinars/reel) in the style of
[Plozz](https://github.com/brandomoore/Plozz): Plozz's dark, backdrop-led look on Reel's engine.

- **Runs on any Mac with macOS 14 Sonoma or later, Apple silicon or Intel** (one universal app).
- **Streams straight from Google Drive.** Sign in with Google, the same account Reel Server uploads to.
  The home network and Reel Server aren't needed while watching, so it works anywhere with an internet connection.
- **Your Reel channels, live.** Reel Server puts the schedule in Google Drive. Live TV shows the picture with
  what's on beside it, and a guide grid with rounded tiles on a timeline. Click a tile to tune in, use ↑/↓ to change
  channel, type digits to jump to one, F to fill the window, and M to mute.
- **Home**: a rotating hero with a white Play capsule that shows progress and time left, plus My List and Details.
  Below it are rails: Continue Watching, Live Now, Next Up, Recently Added, TV Shows, genres, My List and On This Mac.
- Films (genre chips, sort), TV Shows, Search, Downloads (watch offline), Settings, all in a slim icon rail.
- Reel's player: originals in full quality including 4K HDR and Dolby Vision (profile 7 converted to 8.1), lossless
  audio, PGS subtitles, picture in picture, Compare Versions, and watch progress synced with Reel's other apps.

## Install on another Mac

Download `Reel-Plozz.zip` from [Releases](../../releases), unzip it and move **Reel Plozz** to Applications.
The app is signed but not notarized, so the first time you open it macOS asks you to confirm. Open
System Settings → Privacy & Security and click **Open Anyway**. Or run:

```bash
xattr -dr com.apple.quarantine "/Applications/Reel Plozz.app"
```

Then click **Sign In with Google**.

## Build from source

```bash
git clone https://github.com/bjartureinars/reel-plozz-mac.git
bash reel-plozz-mac/Tools/build.sh          # add --zip to also make dist/Reel-Plozz.zip
```

This needs Xcode signed in to team `9U953J4FPN`. The first build compiles FFmpeg twice, once for Apple silicon and once
for Intel (`Tools/build-ffmpeg.sh`, LGPL parts only, into `~/Developer/ReelPlozzMac/vendor`). XcodeGen makes the
project from `project.yml`.

## Layout

- `App/` holds the new interface: `PlozzRoot` (shell, icon rail, detail frame), `HomeScreen` (hero, rails, cards),
  `LiveTVScreen` (live picture and guide grid), `LibraryScreens` (Films, TV Shows, Search, Downloads, Settings,
  sign-in), `PlozzTheme`.
- `Reel/` is copied from Reel (2026-12-07): `Phone/` (library, Google sign-in, Drive, player, downloads, detail pages),
  `Engine/` (FFmpeg remux engine, channel tuner), `Shared/`, `Drive/`, `Compare/`. The copies differ from Reel in two
  ways: the colour (`Theme.gold` is Plozz's blue, with white capsule buttons) and `AppModel.swift`, which has no iOS
  app or tab shell.
- The interface is new code written after Plozz's design. No Plozz source is included.
  FFmpeg is LGPL 2.1+ (`~/Developer/ReelPlozzMac/vendor/ffmpeg/COPYING.LGPLv2.1`).

Bundle ID `com.bjartur.reelplozz.mac`, App Sandbox (network client, plus a server on 127.0.0.1 for the player), hardened runtime.
