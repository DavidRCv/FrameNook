<div align="center">
  <img src="docs/images/icon.png" width="76" alt="">
  <h1>FrameNook</h1>
  <p>A little Windows player for the videos you already have.</p>
  <p><strong><a href="https://github.com/DavidRCv/FrameNook/releases/latest/download/FrameNook-1.0.5-win-x64.zip">Download FrameNook 1.0.5 for Windows x64</a></strong> · <a href="#keyboard-and-mouse">Controls</a> · <a href="https://github.com/DavidRCv/FrameNook/releases">Releases</a></p>
</div>

You know when you want to show someone *that one part* of a video, and the only thing you remember is what it looked like?

Move your mouse along the timeline. You can look around without losing your place.

![FrameNook paused at 0:21 on the opening parachute, with a thumbnail preview of the Mars landing at 2:54](docs/images/preview.png)

Here I’m still at **0:21**, watching the parachute open. That little window shows what happens at **2:54**. Click to go there, or move the mouse away and keep watching.

<details>
<summary>And when you leave the mouse alone?</summary>

![The parachute sequence playing in FrameNook after the timeline and controls have faded away](docs/images/watching.png)

The controls fade away after a couple of seconds. Move the mouse to bring them back.

</details>

## Settle in

1. [Download the Windows x64 ZIP](https://github.com/DavidRCv/FrameNook/releases/latest/download/FrameNook-1.0.5-win-x64.zip) and extract the **whole folder** somewhere you can write to.
2. Open **FrameNook.exe** beside **Start Here.txt**. Everything you need to play a local file is in the folder, including [mpv](https://mpv.io/).
3. Drop a video into the window or press **Ctrl+O**. **Space** pauses, **F** goes fullscreen and **Esc** brings you back.

Had to leave halfway through? Open the same file again and choose **Resume** or **Start over**. If you’d rather start fresh every time, press **P** and turn off **Remember positions**. That also clears your saved positions.

## “I have the subtitles. They’re just a little late.”

Press **P**, choose **Subtitle timing** and pick **Show 100 ms earlier**. You can also move them later or reset the timing. If you’re looking for a different track, press **A**. You can pick another audio track, switch subtitles or load a separate subtitle file.

![FrameNook’s track picker with Mission control audio and the example Landing notes subtitle selected](docs/images/tracks.png)

<details>
<summary>Where do I change the timing?</summary>

![Subtitle timing menu with earlier, later and reset options](docs/images/timing.png)

</details>

*The footage is [Perseverance landing on Mars](https://www.youtube.com/watch?v=4czjS9h4Fpg), courtesy of NASA/JPL-Caltech. I added a short example subtitle track to the local copy for this screenshot.*

## A few things I’d try

- Press **N** after an episode to open the next numbered video in the same folder.
- If a video leaves empty space around the picture, try **Settings → Borders → Ambient**. It fills the space with a soft blur from the video.
- Moving the player to another computer? Take the whole folder. Your settings and saved positions travel with it in `config/player-settings.ini`. Keep that file private when sharing a copy.

## Keyboard and mouse

| Action | Control |
| --- | --- |
| Play or pause | Space or the center button |
| Seek | Click or drag the timeline. Tap Left/Right for one jump, or hold either key to repeat the chosen 5- or 10-second interval. The curved arrows also jump by that interval. |
| Preview | Hover over the timeline for the target timestamp and a thumbnail. Click to jump there. |
| Adjust volume | Drag the volume slider, or tap Up or Down to change volume by 5 percentage points. Hold either key to repeat. M or the speaker icon toggles mute. |
| Audio and subtitles | A, T, or the caption icon opens the track picker. Choose an embedded track, turn captions off, or use **Add subtitle file** to load a local SRT, ASS, SSA, or VTT. |
| Playback options | P or **Settings → Playback**. Set the speed, adjust subtitle timing in 100 ms steps, jump to an embedded chapter, or choose preferred audio and subtitle languages. |
| Next video | N or **Next video in this folder**. Numbered videos sort numerically. This also works when a video finishes and the player returns to idle. |
| Fullscreen | F, F11, or the fullscreen icon. Esc returns to the window. |
| Settings | S or the gear. Choose the skip interval, UI size from 50% to 150%, and video borders. Tab chooses a setting, Left/Right adjusts it, and Esc closes the panel. |

Playback speed and subtitle timing reset when a different video opens. Preferred languages apply to the next video and fall back to mpv's automatic selection when unavailable. Use the track picker to make a different choice while a video is playing.

FrameNook remembers positions by default. When you reopen an unfinished video with a saved position, it offers **Resume** or **Start over**. Position history lives in the local profile and clears when you turn **Remember positions** off in the Playback menu.

FrameNook restores the last volume when it starts. A profile without a saved volume starts at 50%.

## UI behavior

The picture fills the playback area with its original aspect ratio. Pointer movement reveals a thin timeline, file name, time, and centered playback controls over a translucent gradient. Trebuchet MS is used for interface text and timecodes. The speaker adds waves as volume rises, shows the bare speaker at zero volume, and displays an X while muted.

The controls fade after about two seconds of uninterrupted viewing. They stay visible while paused, scrubbing, hovering over the controls, or using the settings or track menu. The open and window controls follow the same fade. UI size changes live and adapts to fit small windows. The default skip and size are 10 seconds and 100%.

The timeline shows the timestamp as soon as you hover and requests a thumbnail right away. The nearest available thumbnail stays visible while you move and updates as frames arrive. Thumbnail timing depends on how quickly the video can be decoded.

**Borders** offers Dark, pure Black (#000000), and Ambient. Ambient uses a live blur from the video to fill the space around the picture. The setting applies to letterboxing and pillarboxing made by the player. A video that fits the window already uses the available space. The player saves these preferences in its local config directory.

FrameNook accepts AVI, M2TS, M4V, MKV, MOV, MP4, MPEG, MPG, TS, VID, WebM, and WMV files. Playback depends on the video codec supported by bundled mpv. The playback guard checks for a local drive and a video track. Streaming, network browsing, casting, and recording are outside the UI.

## Set up a fresh checkout

The default branch contains the portable player. The [single-player branch](https://github.com/DavidRCv/FrameNook/tree/feature/single-player) also includes one-window playback and an in-player folder browser.

In the source checkout, **Open Player.cmd** runs the development copy and **Open Demo.cmd** plays the generated 24-second demo.

Run **Install Runtime.ps1** from PowerShell to fetch the pinned mpv 0.42.0 Windows x64 release into the checkout. The script compares the download against the release SHA-256. The launcher reads this checkout's mpv configuration. To regenerate the demo, run **New Demo Clip.ps1** with FFmpeg on PATH.

Run **Build Release.ps1** with Visual Studio C++ x64 Build Tools and a Windows SDK installed. It verifies the runtime hash, builds the launcher, applies the same Windows icon and name to a copy of the engine, and assembles the portable folder and ZIP under the ignored release directory. The archive starts with a fresh local profile. To carry over existing development preferences, copy the development config/player-settings.ini into the package's config directory before opening FrameNook.

**Open Player.cmd** builds the development launcher and branded playback engine on its first run. Run **Build Release.ps1 -LauncherOnly** after changing the native launcher or its branding.

When upgrading from a previous portable release, copy its config/player-settings.ini into the new config directory to keep your settings and saved playback positions.

Development and playback artifacts live under the ignored runtime and artifacts directories. Keep personal videos outside the repo.

[Player architecture and verification](docs/PLAYER.md)

[Pinned mpv upstream release](https://github.com/mpv-player/mpv/releases/tag/v0.42.0)
