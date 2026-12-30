<p align="center">
  <img src="docs/icon.png" width="160" alt="">
</p>
<h1 align="center">Murmur</h1>
<p align="center">Turns videos, audio and meetings into text on your Mac. Nothing is uploaded.</p>
<p align="center">
  <a href="https://github.com/borhandarvishi/Murmur/releases/latest/download/Murmur.dmg"><img src="docs/download.svg" width="230" alt="Download for Mac"></a>
  <br>
  <sub>Free. For Macs with Apple silicon and macOS 15 or newer.</sub>
</p>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/project-dark.png">
  <img src="docs/project-light.png" alt="A video playing while the transcript follows along">
</picture>

## What it does

- **Takes a file, a batch or a whole folder.** Drop them on the window, pick a language and a folder, and Murmur works through them in order.
- **Keeps projects in order.** Folders, sorting, renaming, and a search that looks inside every transcript.
- **Reads only the sound.** The picture of a video is never decoded, so an hour of 4K is as quick as an hour of audio.
- **Shows the sound as a flock.** Birds gather where people speak and leave the silences empty, so you see where to jump.
- **Follows along.** Play a file and the spoken word is marked. Click any word to hear it, or skip the silences.
- **Records meetings.** Pick the language and start. The text appears while people speak, pauses when you do, and is refined when you finish.
- **Listens along.** Play a song or a film in any app and its words appear as large lines that rise as they are spoken, or on a strip over the screen. This sound is never saved.
- **Exports** text with times, plain text, SRT, WebVTT, CSV and JSON with the time of every word. Files are named after the original and can go next to it or into one folder.
- **Lets you correct** any line with a double-click, and teach it the names and terms you use.
- **Speaks many languages.** English, Russian and Ukrainian are included. Persian, Arabic, Turkish and dozens more download from inside the app, about 35 MB each.
- **Has two skies.** Sunrise in light mode, sunset in dark. The sun crosses the horizon as a recording plays.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/library-dark.png">
  <img src="docs/library-light.png" alt="The library with its folders">
</picture>

On an M1 MacBook Pro, one file runs at about 60 times real time and four at once at about 140 times, measured with synthetic English speech.

## Requirements

- A Mac with Apple silicon
- macOS 15 or newer
- Optional: [FFmpeg](https://ffmpeg.org) (`brew install ffmpeg`) for formats macOS can't read, such as MKV, WebM and AVI

## Install

1. [Download Murmur.dmg](https://github.com/borhandarvishi/Murmur/releases/latest/download/Murmur.dmg), open it and drag Murmur to Applications.
2. Open Murmur. macOS stops it the first time, because the app isn't notarized by Apple. Click **Done**.
3. Go to **System Settings › Privacy & Security**, scroll down and click **Open Anyway**. This is needed only once.

If you'd rather not run a build made by someone else, [build it yourself](#build). Each [release](https://github.com/borhandarvishi/Murmur/releases) lists the SHA-256 of its download.

Murmur asks for access only when it needs it:

| Permission | When |
| --- | --- |
| Microphone | You start a recording |
| System audio | You listen along to another app |
| Desktop, Documents, Downloads, external disks | You add files from there |

It goes online only to download a language you pick.

### Safety

- Recognition runs in TinyASR, which is written in Rust. The app is written in Swift.
- Language downloads are checked against known SHA-256 sums before they are opened.
- FFmpeg runs in a macOS sandbox. It can read the one file it was given, and can't write files, start programs or use the network.
- Your media files are only read. Exports never replace a file without asking.

## Build

You need the command line tools (`xcode-select --install`), not Xcode.

```bash
git clone https://github.com/borhandarvishi/Murmur.git
cd Murmur
Scripts/setup.sh     # once: fetches the engine and models, builds the engine
Scripts/build.sh     # makes build/Murmur.app
open build/Murmur.app
```

`setup.sh` uses your Rust if you have it and otherwise puts a copy inside this folder. `Scripts/test.sh` runs the tests, and `Scripts/package.sh` makes a disk image.

## How it is built

| Folder | Contents |
| --- | --- |
| `Sources/Murmur` | The SwiftUI app: windows, library and queue, player, recorder |
| `Sources/MurmurCore` | Everything without a window: reading audio, recognition, languages, export |
| `Sources/CTinyASR` | The bridge to the engine's C interface |
| `Tests` | Tests for `MurmurCore`, including real speech through real containers |
| `Scripts` | Setup, build, test and packaging |

Transcripts are kept in `~/Library/Application Support/Murmur`, recordings in `~/Music/Murmur`.

## Limits

- It doesn't tell speakers apart yet.
- A file is transcribed in one language. A Persian file may contain English words.
- Singing and heavy background music are much harder for it than speech.

## Contributing

Issues and pull requests are welcome. Please run `Scripts/test.sh` before you open one, and describe what a user would notice.

## License

Copyright © 2026 Borhan Darvishi

Murmur is free software: you can redistribute it and/or modify it under the terms of the [GNU General Public License](LICENSE) as published by the Free Software Foundation, either version 3 of the License, or (at your option) any later version. It comes without any warranty.

It builds on [TinyASR](https://github.com/dkaraush/tinyasr) and others; see [THIRD_PARTY.md](THIRD_PARTY.md).
