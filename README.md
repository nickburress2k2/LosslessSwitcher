<p align="center">
  <img width="550" alt="header image with app icon" src="https://user-images.githubusercontent.com/23420208/164895903-1c95fe89-6198-433a-9100-8d9af32ca24f.png">

</p>

# LosslessSwitcher (fork)

> [!NOTE]
> This is an unofficial fork of [vincentneo/LosslessSwitcher](https://github.com/vincentneo/LosslessSwitcher), created by Vincent Neo. It is based on version 2.0 and adds the changes listed below. For the official app, please use the original project.

LosslessSwitcher switches your current audio device's sample rate to match the currently playing lossless song on your Apple Music app, automatically.

Let's say if the next song that you are playing, is a Hi-Res Lossless track with a sample rate of 192kHz, LosslessSwitcher will switch your device to that sample rate as soon as possible. 

The opposite happens, when the next track happens to have a lower sample rate. 

## What's different in this fork

**Fixed**
- The sample rate now changes when Apple Music moves on to the next song by itself. Music logs the next song's format well before it starts, and version 2.0 only looked at the last few seconds of the log.
- The sample rate and bit depth of a song that is already playing are detected when the app launches.
- Bit depth no longer gets stuck between songs.
- With Bit Depth Switching on, a device set to surround stays in surround where it can, and formats that only one app can use are avoided, as they may play no sound.
- The Bit Depth Switching setting and the chosen output device are saved between launches. While that device is disconnected, the default device is used.
- Changing the output device during a song switches the new device right away.
- A script runs once for each format change, instead of several times per song.

**Faster**
- The next song's sample rate is looked up shortly before the current song ends, so the switch happens almost as soon as the next one starts. Songs you pick yourself take slightly longer, as Music only logs their format once they start.

**Added**
- **Detect Imported Files**: switches for songs you imported into Music yourself, including AAC, MP3, AIFF and WAV files that Music doesn't log. The format is read from the file, and shown in the menu while it plays. macOS will ask to let LosslessSwitcher control Music, and may ask for access to the disk your library is on. This is on by default.
- **Pause Switching**: stops changing the sample rate, the bit depth, or both for 30 minutes, 1 hour or 2 hours. The menu shows when the pause ends. After that, or when you turn it off, the device switches to match what is playing.
- **Updates**: the app checks this fork's releases at launch and once a day (a check missed during sleep or while offline is made up for within about an hour), sends one notification for each new version, and shows any update in its About menu. Click the notification to see what's new and update. Nothing is installed until you choose to. You can turn the automatic check off, or use Check for Updates there at any time.
- **Open at Login**: turn this on in Settings.
- **One copy at a time**: if LosslessSwitcher is already running when you open it, you can choose which copy to quit. Two copies would switch your device against each other.
- **Web Audio**: switches to a sample rate of your choice (44.1, 48, 88.2 or 96 kHz) when audio is playing in a web browser. Browsers don't report the real sample rate, so this is a fixed choice.
  It can do the same for bit depth (16, 24 or 32 bit, or Don't Change), which needs Bit Depth Switching to be on as well.

Recognized browsers are Safari, Chrome, Firefox, Edge, Brave, Arc, Opera, Vivaldi, Chromium and Zen.

This fork does not include the original project's separate [3.0 beta](https://github.com/vincentneo/LosslessSwitcher/releases/tag/3.0-beta1).

## Installation

### This fork (macOS Sequoia 15 or later)
Download the latest version here: [Releases of this fork](https://github.com/nickburress2k2/LosslessSwitcher/releases/latest)

#### Steps
1. Download the `.zip` file and unzip it.
2. Drag the app to your Applications folder. This replaces the original LosslessSwitcher if you have it installed, as both use the same name and settings.
3. Open the app. Releases of this fork are not notarized by Apple, so macOS will block the first launch. To allow it, go to System Settings > Privacy & Security and choose Open Anyway.

### Original project
For older versions of macOS, or if you prefer the official app, use the [original project's releases](https://github.com/vincentneo/LosslessSwitcher/releases):
- **macOS Big Sur 11.4 to macOS Sonoma 14.x**: version 1.x, such as [v1.1](https://github.com/vincentneo/LosslessSwitcher/releases/tag/1.1.0) or the [1.1.1 betas](https://github.com/vincentneo/LosslessSwitcher/releases/tag/1.1.1-beta2). Version 1.x also works up to macOS Sequoia 15.3.1.
- **macOS Sequoia 15.4 onwards**: [version 2.0](https://github.com/vincentneo/LosslessSwitcher/releases/tag/2.0)

### Launch at login
Move the app to your Applications folder, then turn on Settings > Open at Login in its menu.

## App details

There isn't much going on, when it comes to the UI of the app, as most of the logic is to:
1. Read Apple Music's logs to know the song's sample rate.
2. Set the sample rate to the device that you are currently playing to.


As such, the app lives on your menu bar. The screenshot above shows it's only UI component that it offers, which is to show the sample rate that it has parsed from Apple Music's logs.

<img width="252" alt="app screenshot, with music note icon shown as UI button" src="https://user-images.githubusercontent.com/23420208/164895657-35a6d8a3-7e85-4c7c-bcba-9d03bfd88b4d.png">

If you wish, the sample rate can also be directly visible as the menu bar item.

<img width="252" alt="app screenshot with sample rate shown as UI button" src="https://user-images.githubusercontent.com/23420208/164896404-c6d27328-47e5-4eb3-bd8b-71e3c9013c46.png">

Do also note that:
- There may be short interuptions to your audio playback, during the time where the app attempts to switch the sample rates.
- Prolonged use on MacBooks may accelerate battery usages, due to the frequent querying of the latest sample rate.

Bit Depth switching is also supported. In this fork, songs are detected the same way whether it is on or off, so enabling it does not affect sample rate detection.

### Why make this?
*From the original author:*

Ever since Apple Music Lossless launched along with macOS 11.4, the app would never switch the sample rates according to the song that was playing. A trip down to the Audio MIDI Setup app was required.
This still happens today, with macOS 12.3.1, despite iOS's Music app having such an ability.

I think this improvement might be well appreciated by many, hence this project is here, free and open source.

## Prerequisites
Due to how the app works, this app is not, and cannot be sandboxed.
It also has the following requirement, due to the use of `OSLog` API: 
- The user running LosslessSwitcher must be an **admin**. This is not tested and assumed due to this [Apple Developer Forums thread](https://developer.apple.com/forums/thread/677068).
- Apple Music app must have Lossless mode on. (well, of course)

Other than that, this fork should run on any Mac running macOS 15 or later. For macOS 11.4 to 14.x, see the original project's version 1.x above.

## Disclaimer
By using LosslessSwitcher, you agree that under no circumstances will the developer or any contributors be held responsible or liable in any way for any claims, damages, losses, expenses, costs or liabilities whatsoever or any other consequences suffered by you or incurred by you directly or indirectly in connection with any form of usages of LosslessSwitcher.

## Devices tested

Here are some device combinations tested to be working. The version 1.x and 2.x lists come from users of the original LosslessSwitcher, and have not been retested with this fork.
Regardless, you are still reminded to use LosslessSwitcher at your own risk.


### This fork
| CPU             | Mac Model                                            | macOS Version      | Beta macOS? | Audio Device                       | Version    |
| --------------- | ---------------------------------------------------- | ------------------ | ----------- | -----------------------------------|------------|
|  Apple Silicon  | Mac mini (M4, 2024)                                  | 27.3.1             | No          | Schiit Modi 3+                     | 2.1        |

### Version 1.x
| CPU             | Mac Model                                            | macOS Version      | Beta macOS? | Audio Device                                                 |
| --------------- | ---------------------------------------------------- | ------------------ | ----------- | ------------------------------------------------------------ |
|      Intel      | MacBook Pro 13 inch (Early 2015, Dual Core i5)       | 11.6.2             | No          | Denon AVR-X4400H                                             |
|      Intel      | Mac mini (2018)                                      | 12.2<br/>12.4      | No          | Denon PMA-50                                                 |
|      Intel      | MacBook Pro 13 inch (2018)                           | 12.3.1             | No          | Denon PMA-50                                                 |
|      Intel      | MacBook Pro 13 inch, four Thunderbolt 3 ports (2016) | 12.3.1             | No          | Topping DX7 Pro                                              |
|  Apple Silicon  | MacBook Pro 13 inch (M1, 2020)                       | 12.3.1             | No          | FX Audio DAC-X6                                              |
|      Intel      | MacBook Pro 15 inch (2016)                           | 12.4               | No          | Topping D30Pro                                               |
|  Apple Silicon  | Mac mini (M1, 2020)                                  | 12.4               | No          | Meridian Explorer 2                                          |
|      Intel      | Hackintosh (XPS 9570, i7-8750H)                      | 12.4               | No          | Universal Audio Apollo X4<br/>FiiO Q3<br/>FiiO M5 (DAC mode) |
|      Intel      | MacBook Pro 13 inch (2016)                           | 12.4<br/>12.6.1    | No          | AudioQuest Dragonfly Cobalt                                  |
|  Apple Silicon  | Mac mini (M1, 2020)                                  | 12.4               | No          | iFi Zen DAC V2                                               |
|      Intel      | MacBook Pro 15 inch (2018)                           | 12.4               | No          | PS Audio Sprout                                              |
|  Apple Silicon  | MacBook Air 13 inch (2020)                           | 12.5.1             | No          | Shanling M8                                                  |
|  Apple Silicon  | Mac Studio (M1 Max, 2022)                            | 12.6               | No          | Focusrite Scarlett 18i8 (2nd Gen)                            | 
|      Intel      | MacBook Pro 16 inch (2019)                           | 12.6               | No          | Mytek Brooklyn+ DAC                                          |
|      Intel      | Mac mini (Late 2014)                                 | 12.6.3             | No          | NAD C658                                                     |
|  Apple Silicon  | Mac mini (M1, 2020)                                  | 13.0               | 22A5286j    | Topping D50s                                                 |
|  Apple Silicon  | Mac mini (M1, 2020)                                  | 13.0               | No          | iBasso DC06<br/>Khadass Tone 2 Pro                           |
|  Apple Silicon  | MacBook Pro 14 inch (M1 Pro, 2021)                   | 13.0<br/>13.0.1    | No          | Topping D10 Balanced                                         |
|  Apple Silicon  | Mac mini (M1, 2020)                                  | 13.0.1             | No          | Fiio K7<br/>Fiio K5 Pro (AKM DAC)<br/>Topping EX5            |
|  Apple Silicon  | MacBook Pro 14 inch (2021)                           | 13.0.1             | No          | AudioQuest Dragonfly Black v1.5                              |
|  Apple Silicon  | MacBook Air (M1, 2020)                               | 13.1               | No          | Schiit Bifrost 2                                             |
|      Intel      | MacBook Pro 15 inch (2018)                           | 13.1               | No          | Apogee Groove                                                |
|  Apple Silicon  | iMac 24 inch (M1, 2021)                              | 13.1               | No          | SMSL PO100                                                   |
|  Apple Silicon  | MacBook Pro 14 inch (2021)                           | 13.1               | No          | Chord Mojo                                                   |
|  Apple Silicon  | Mac mini (M1, 2020)                                  | 13.2               | No          | RME ADI-2 DAC FS                                             |
|  Apple Silicon  | MacBook Pro 16 inch (M1 Max, 2021)                   | 13.2               | No          | M-Audio Fast Track                                           |
|  Apple Silicon  | MacBook Pro 14 inch (M1 Pro, 2021)                   | 13.2               | No          | Topping D10s                                                 |
|  Apple Silicon  | Mac Studio (M1 Max, 2022)                            | 13.2.1             | No          | RME ADI-2 PRO FS R (Black Edition)                           |
|      Intel      | 27-inch iMac (2017)                                  | 13.2.1             | No          | Chord Hugo M Scaler + TT2 Combo                              |
|  Apple Silicon  | Mac mini (M1, 2020)                                  | 13.2.1             | No          | Moondrop Moonriver 2                                         |
|  Apple Silicon  | MacBook Pro 13 inch (M1, 2020)                       | 13.3.1             | No          | Gustard X18                                                  |
|      Intel      | 27-inch iMac (Late 2014)                             | 13.3.1 (a)         | No          | SMSL M500                                                    |
|  Apple Silicon  | Mac mini (M2 Pro, 2023)                              | 13.5               | No          | FiiO K5 Pro                                                  |
|  Apple Silicon  | Mac mini (M2 Pro, 2023)                              | 13.5               | No          | JDS Labs Element III MK 2                                    |  
|      Intel      | Mac mini (Late 2014)                                 | 13.5 (Opencore)    | No          | VLink192 to Rega DAC                                         |
|      Intel      | MacBook Pro 16 inch (2019)                           | 13.6.4             | No          | VMV D1SE                                                     |
|      Intel      | MacBook Pro 16 inch (2019)                           | 13.6.4             | No          | Denon AVR-X6700H                                             |
|  Apple Silicon  | MacBook Pro 16 inch (M1 Max, 2021)                   | 14.0               | 23A5328b    | Focusrite Scarlett 2i2 3rd Gen, Internal MacBook DAC         |
|      Intel      | MacBook Air 13 inch (2020 i5 1.1 Ghz Quad-Core)      | 14.0               | 23A5328d    | PreSonus Studio 1810c                                        |
|  Apple Silicon  | MacBoox Air 13 inch (M1, 2020)                       | 14.0               | No          | Cambridge Audio DacMagic 100                                 |
|  Apple Silicon  | Mac Studio (M1 Max, 2022)                            | 14.4.1             | No          | Hidizs S9 PRO                                                |
|  Apple Silicon  | MacBook Air 13 inch (M2, 2022)                       | 14.4.1             | No          | Cambridge Audio DacMagic XS                                  |
|  Apple Silicon  | MacBook Pro 14 inch (M3 Pro, 2024)                   | 14.4.1             | No          | RME ADI-2 PRO FS R (Black Edition)                           |
|      Intel      | Mac Pro 6.1 (2013)                                   | 14.4.1 (Opencore)  | No          | Cambridge Audio Edge NQ                                      |
|  Apple Silicon  | MacBook Air 13 inch (M2, 2022)                       | 14.5               | No          | HiBy FD3                                                     |
|  Apple Silicon  | MacBook Pro 14 inch (M1 Pro, 2021)                   | 14.6.1             | No          | FiiO BTR15                                                   |
|  Apple Silicon  | MacBook Air 13 inch (M3, 2024)                       | 14.6.1             | No          | iBasso DC03 Pro                                              |
|      Intel      | MacBook Pro 16 inch (i7, 2019)                       | 14.6.1             | No          | Fiio KA17                                                    |
|  Apple Silicon  | MacBook Pro 16 inch (M1 Max, 2021)                   | 15.0               | 24A5264n    | Internal Soundcard<br/>Focusrite 2i2 3rd Gen<br/>M-Track 2x2 |
|      Intel      | MacBook Pro 15 inch (2012)                           | 15.1 (Opencore)    | 24B5035e    | Fiio KA3<br/>Fiio KB3                                        |
|  Apple Silicon  | Mac mini (M2, 2023)                                  | 15.1.1             | No          | Sony NW-A55 (USB DAC mode)                                   |
|  Apple Silicon  | Mac mini (M4, 2024)                                  | 15.3.1             | No          | MOTU M2                                                      |


### Version 2.x
| CPU             | Mac Model                                            | macOS Version      | Beta macOS? | Audio Device                       | Version    |
| --------------- | ---------------------------------------------------- | ------------------ | ----------- | -----------------------------------|------------|
|  Apple Silicon  | MacBook Pro 13 inch (M1, 2020)                       | 15.4.1             | No          | Cambridge Audio CXA81              | 2.0 Beta 1 | 
|  Apple Silicon  | Mac Studio (M1 Max, 2022)                            | 15.4.1             | No          | Denon PMA-150H                     | 2.0 Beta 1 |
|  Apple Silicon  | MacBook Pro 13 inch (M1, 2020)                       | 15.5               | No          | Cambridge Audio CXA81              | 2.0 Beta 2 | 
|  Apple Silicon  | MacBook Pro 14 inch (M1 Max, 2021)                   | 15.5               | No          | Cambridge Audio DacMagic 200M      | 2.0 Beta 2 |
|  Apple Silicon  | MacBook Pro 14 inch (M4 Pro, 2024)                   | 15.5               | No          | Cambridge Audio CXA81              | 2.0 Beta 2 |
|      Intel      | Mac Pro 6.1 (2013) with OpenCore Patcher             | 15.5               | No          | Cambridge Audio Edge NQ            | 2.0 Beta 2 |
|  Apple Silicon  | MacBook Air 13 inch (M4, 2025)                       | 15.6.1             | No          | Akliam PD5                         | 2.0 Beta 2 |
|  Apple Silicon  | Mac mini (M4, 2024)                                  | 15.6.1             | No          | Focusrite Scarlett 2i2 Gen4        | 2.0 Beta 2 |
|      Intel      | MacBook Pro 15 inch (2.3GHz i9, 2019)                | 15.7.3             | No          | Fiio KA3                           | 2.0 Beta 2 |
|  Apple Silicon  | MacBook Pro 14 inch (M2 Pro, 2023)                   | 26.0               | Pub. beta 2 | AudioQuest Dragonfly Red           | 2.0 Beta 2 |
|  Apple Silicon  | MacBook Pro 14 inch (M3 Pro, 2023)                   | 26.0.1             | No          | Fiio K11                           | 2.0 Beta 2 |
|  Apple Silicon  | MacBook Pro 14 inch (M1 Pro, 2021)                   | 26.1               | Dev. Beta 2 | iBasso DC Elite                    | 2.0 Beta 2 |
|  Apple Silicon  | Mac mini (M1, 2020)                                  | 26.1               | No          | Fiio K11                           | 2.0 Beta 2 |
|  Apple Silicon  | Mac mini (M1, 2020)                                  | 26.1               | No          | Ayre QB-9 Twenty                   | 2.0 Beta 2 |
|  Apple Silicon  | MacBook Air 13 inch (M3, 2024)                       | 26.3               | No          | Fiio K17                           | 2.0 Beta 3 |
|  Apple Silicon  | MacBook Air 13 inch (M1, 2020)                       | 26.3.1             | No          | Fosi Audio K5 Pro                  | 2.0        |


The version 1.x and 2.x lists come from the original project. To add a device tested with the official app, please contribute to the [original project](https://github.com/vincentneo/LosslessSwitcher).

Do note that Steven Slate Audio VSX software may not be fully compatible with LosslessSwitcher, and both software may interfere with each other. Please refer to discussion https://github.com/vincentneo/LosslessSwitcher/discussions/100 for more information.

## License
LosslessSwitcher is licensed under GPL-3.0, and so is this fork. See [LICENSE](LICENSE).

## Love the idea of this?
LosslessSwitcher was created by [Vincent Neo](https://github.com/vincentneo). If you appreciate the development of this application, feel free to spread the word around so more people get to know about LosslessSwitcher. 
You can also show your support by [sponsoring](https://github.com/sponsors/vincentneo) the original project!

## Dependencies
- [Sweep](https://github.com/JohnSundell/Sweep), by @JohnSundell, an easy to use Swift `String` scanner.
- [SimplyCoreAudio](https://github.com/rnine/SimplyCoreAudio), by @rnine, a framework that makes `CoreAudio` so much easier to use.
- [PrivateMediaRemote](https://github.com/PrivateFrameworks/MediaRemote), by @DimitarNestorov, in order to use private media remote framework.
- [mediaremote-adapter](https://github.com/ejbills/mediaremote-adapter), used to know which track is playing.
