# Local Video Player

A Windows prototype for watching local videos with controls drawn over the picture. The interface is an original Lua controller running inside portable mpv.

## Use it

Double-click **Open Player.cmd** to open the player. Use **Open video**, the folder icon, Ctrl+O, or drag a video from File Explorer into the window. **Open Demo.cmd** plays the generated 24-second demo with two audio tracks and optional captions.

| Action | Control |
| --- | --- |
| Play or pause | Space or the center button |
| Seek | Click or drag the timeline. Left/Right and the curved arrows jump by the interval in Settings. |
| Adjust volume | Drag the volume slider or press Up or Down. M or the speaker icon toggles mute. |
| Audio and subtitles | A, T, or the caption icon opens the track picker. Choose a track with the mouse or arrow keys and Enter. |
| Fullscreen | F, F11, or the fullscreen icon. Esc returns to the window. |
| Settings | S or the gear. Choose the skip interval, UI size from 50% to 150%, and video borders. Tab chooses a setting, Left/Right adjusts it, and Esc closes the panel. |

## UI behavior

The picture fills the playback area with its original aspect ratio. Pointer movement reveals a thin timeline, file name, time, and centered playback controls over a translucent gradient. Trebuchet MS is used for interface text and timecodes. The speaker adds waves as volume rises, shows the bare speaker at zero volume, and displays an X while muted.

The controls fade after about two seconds of uninterrupted viewing. They stay visible while paused, scrubbing, hovering over the controls, or using the settings or track menu. The open and window controls follow the same fade. UI size changes live and adapts to fit small windows. The default skip and size are 10 seconds and 100%.

**Borders** offers Dark, pure Black (#000000), and Ambient. Ambient uses a live blur from the video to fill the space around the picture. The setting applies to letterboxing and pillarboxing made by the player. A video that fits the window already uses the available space. The player saves these preferences in its local config directory.

The picker accepts common video extensions, including MP4, MKV, MOV, AVI, and WebM. The playback guard checks for a local drive and a video track. Streaming, network browsing, casting, and recording are outside the UI.

## Set up a fresh checkout

Run **Install Runtime.ps1** from PowerShell to fetch the pinned mpv 0.42.0 Windows x64 release into the checkout. The script compares the download against the release SHA-256. The launcher reads this checkout's mpv configuration. To regenerate the demo, run **New Demo Clip.ps1** with FFmpeg on PATH.

Development and playback artifacts live under the ignored runtime and artifacts directories. Keep personal videos outside the repo.

[Player architecture and verification](docs/PLAYER.md)

[Pinned mpv upstream release](https://github.com/mpv-player/mpv/releases/tag/v0.42.0)
