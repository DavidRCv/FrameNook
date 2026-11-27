# Local Video Player

A Windows prototype for watching local videos with controls drawn over the picture. The interface is an original Lua controller running inside portable mpv.

## Use it

Double-click **Open Player.cmd** to open the player. Use **Open video**, the folder icon, Ctrl+O, or drag a video from File Explorer into the window. **Open Demo.cmd** plays the generated 24-second demo with two audio tracks and optional captions.

| Action | Control |
| --- | --- |
| Play or pause | Space or the play button |
| Seek | Click or drag the timeline. The arrow keys jump five seconds and the on-screen arrows jump ten. |
| Adjust volume | Drag the volume slider or press Up or Down. M or the speaker icon toggles mute. |
| Audio and subtitles | A, T, or the caption icon opens the track picker. Choose a track with the mouse or arrow keys and Enter. |
| Fullscreen | F, F11, or the fullscreen icon. Esc returns to the window. |

## UI behavior

The picture fills the playback area with its original aspect ratio. Pointer movement reveals a thin timeline, file name, time, and a single row of playback controls over a translucent gradient. The controls fade after about two seconds of uninterrupted viewing. They stay visible while paused, scrubbing, hovering over the controls, or selecting an audio or subtitle track. The open and window controls follow the same fade. The empty window offers a single open action.

The picker accepts common video extensions, including MP4, MKV, MOV, AVI, and WebM. The prototype accepts files through a drive-letter path, checks that they contain a video track, and exposes playback controls for local viewing. Streaming, network browsing, casting, and recording are outside the UI.

## Set up a fresh checkout

Run **Install Runtime.ps1** from PowerShell to fetch the pinned mpv 0.42.0 Windows x64 release into the checkout. The script compares the download against the release SHA-256. The launcher reads this checkout's mpv configuration. To regenerate the demo, run **New Demo Clip.ps1** with FFmpeg on PATH.

Development and playback artifacts live under the ignored runtime and artifacts directories. Keep personal videos outside the repo.

[Pinned mpv upstream release](https://github.com/mpv-player/mpv/releases/tag/v0.42.0)
