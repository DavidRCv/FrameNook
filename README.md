# FrameNook

FrameNook is a portable video player for Windows x64. It plays files stored on your computer and keeps its controls out of the way while you watch. Extract the Windows build and run **FrameNook.exe**. Your settings and optional resume positions live beside the player, so they can travel with the folder.

- **Find your place.** Hover over the timeline for a frame preview, hold an arrow key to seek, or resume a video where you left off.
- **Choose how to watch.** Switch audio and subtitle tracks, import subtitle files, jump to chapters, and adjust speed and subtitle timing.
- **Make it comfortable.** Resize the controls, choose a border style, or watch in a floating Picture-in-Picture window.

The bundled [mpv](https://mpv.io/) engine handles decoding and rendering. FrameNook supplies the Windows launcher, Lua controls, and local-file handling. See [Player architecture and verification](docs/PLAYER.md) for the source layout and test workflow.

## Use it

Extract the release ZIP into a folder you can write to and double-click **FrameNook.exe**. Use **Open video**, the folder icon, Ctrl+O, or drag a local video into the window. From File Explorer you can also choose **Open with** and browse to FrameNook.exe.

This branch keeps one player window per Windows session. Opening a video from Explorer again replaces playback in that window. Opening FrameNook without a file brings the current player forward. If Windows prevents it from taking focus, its taskbar button flashes.

In the source checkout, **Open Player.cmd** runs the development copy and **Open Demo.cmd** plays the generated 24-second demo.

| Action | Control |
| --- | --- |
| Play or pause | Click the picture, press Space, or use the center button. |
| Seek | Click or drag the timeline. Tap Left/Right for one jump, or hold either key to repeat the chosen 5- or 10-second interval. The curved arrows also jump by that interval. |
| Preview | Hover over the timeline for the target timestamp and a thumbnail. Click to jump there. |
| Adjust volume | Drag the volume slider, or tap Up or Down to change volume by 5 percentage points. Hold either key to repeat. M or the speaker icon toggles mute. |
| Audio and subtitles | A, T, or the caption icon opens the track picker. Choose an embedded track, turn captions off, or use **Add subtitle file** to load a local SRT, ASS, SSA, or VTT. |
| Playback options | Right-click the picture, press P, or open **Settings → Playback**. Adjust speed, subtitle timing, chapters, and preferred tracks. |
| Picture-in-Picture | Choose **Picture-in-Picture** in Playback. Right-click the mini-player for a Windows Playback menu. Hover to reveal the seek and playback buttons, which follow **UI size**. Drag the picture to move the mini-player. Use the restore button or Esc to return to your previous window. For games, use borderless windowed mode. |
| Next video | N or **Next video in this folder**. Numbered videos sort numerically. This also works when a video finishes and the player returns to idle. |
| Browse this folder | B or **Playback → Browse videos in this folder**. The current video is selected. Use the Up and Down keys and Enter. You can still browse after a video finishes. |
| Fullscreen | F, F11, or the fullscreen icon. Esc returns to the window. |
| Settings | S or the gear. Choose the skip interval, UI size from 50% to 150%, and video borders. Tab chooses a setting, Left/Right adjusts it, and Esc closes the panel. |

Playback speed and subtitle timing reset when a different video opens. Preferred languages apply to the next video and fall back to mpv's automatic selection when unavailable. Use the track picker to make a different choice while a video is playing.

FrameNook remembers positions by default. When you reopen an unfinished video with a saved position, it offers **Resume** or **Start over**. Position history lives in the local profile and clears when you turn **Remember positions** off in the Playback menu.

FrameNook restores the last volume when it starts. A profile without a saved volume starts at 50%.

## UI behavior

The picture keeps its original aspect ratio. Pointer movement reveals a thin timeline, file name, time, and centered playback controls over a translucent gradient. Trebuchet MS is used for interface text and timecodes. The speaker adds waves as volume rises, shows the bare speaker at zero volume, and displays an X while muted.

The controls fade after about two seconds of uninterrupted viewing. They stay visible while paused, scrubbing, hovering over the controls, or using the settings or track menu. The open and window controls follow the same fade. UI size changes live and adapts to fit small windows. The default skip and size are 10 seconds and 100%.

The timeline shows the timestamp as soon as you hover and requests a thumbnail right away. The nearest available thumbnail stays visible while you move and updates as frames arrive. Thumbnail timing depends on how quickly the video can be decoded.

**Borders** offers **Dark**, pure **Black** (#000000), **Blur**, and **Ambient**. Blur fills the space the player already has around the picture. Ambient places the sharp picture over an enlarged, lightly softened projection of the same frame that fills the window edge to edge. Existing profiles that selected the original border blur keep it under Blur. Ambient is inspired by Wessel Kroos's MIT-licensed [Ambient light for YouTube](https://github.com/WesselKroos/youtube-ambilight).

FrameNook accepts AVI, M2TS, M4V, MKV, MOV, MP4, MPEG, MPG, TS, VID, WebM, and WMV files. Playback depends on the video codec supported by bundled mpv. The playback guard checks for a local drive and a video track. Streaming, network browsing, casting, and recording are outside the UI.

## Set up a fresh checkout

Run **Install Runtime.ps1** from PowerShell to fetch the pinned mpv 0.42.0 Windows x64 release into the checkout. The script compares the download against the release SHA-256. The launcher reads this checkout's mpv configuration. To regenerate the demo, run **New Demo Clip.ps1** with FFmpeg on PATH.

Run **Build Release.ps1** with Visual Studio C++ x64 Build Tools and a Windows SDK installed. It verifies the runtime hash, builds the launcher, applies the same Windows icon and name to a copy of the engine, and assembles the portable folder and ZIP under the ignored release directory. The archive starts with a fresh local profile. To carry over existing development preferences, copy the development config/player-settings.ini into the package's config directory before opening FrameNook.

**Open Player.cmd** builds the development launcher and branded playback engine on its first run. Run **Build Release.ps1 -LauncherOnly** after changing the native launcher or its branding.

When upgrading from a previous portable release, copy its config/player-settings.ini into the new config directory to keep your settings and saved playback positions.

Development and playback artifacts live under the ignored runtime and artifacts directories. Keep personal videos outside the repo.

[Player architecture and verification](docs/PLAYER.md)

[Pinned mpv upstream release](https://github.com/mpv-player/mpv/releases/tag/v0.42.0)
