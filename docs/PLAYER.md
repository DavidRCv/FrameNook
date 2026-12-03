# Player architecture and verification

The Windows launcher starts bundled mpv with the configuration next to the executable. mpv handles decoding, audio, subtitles, and presentation. Its Lua environment loads config/scripts/player/main.lua as a directory script and resolves the sibling Lua modules. FrameNook owns the overlay, the local-file policy, menus, and playback preferences.

| File | Responsibility |
| --- | --- |
| main.lua | Starts local file handling, the controller, and the resume lifecycle. |
| controller.lua | Observes playback state, interprets keyboard and mouse actions, submits changed frames, and updates mouse hit areas. |
| view.lua | Builds the transport and Settings layouts and returns drawing data and named hit targets. |
| drawing.lua and icons.lua | Define the ASS drawing primitives, text, and icon shapes used by the layouts. |
| preferences.lua and windows.lua | Load and save the profile and call the small set of Win32 APIs the player uses. |
| borders.lua | Maps the selected border to the mpv renderer's live options. |
| mini_player.lua | Takes the existing Windows playback window into Picture-in-Picture and restores its previous placement. |
| local_files.lua | Validates local paths from the picker, drag and drop, and launcher. Lists the current video's folder in numeric order. |
| menus.lua | Runs selection menus and maps playback options to mpv track, speed, timing, and chapter properties. |
| resume.lua | Saves the playback position on unload and offers to resume unfinished videos. |
| timeline_preview.lua | Requests one frame at a time from a separate process, caches recent frames, and draws the bitmap over the timeline. |
| launcher/FrameNook.cpp | Starts and owns the bundled playback process. Further launches send local file paths to the existing player window. |
| launcher/New-Icon.ps1 | Generates the Windows icon shared by the launcher and engine. |
| launcher/BrandRuntime.cpp | Copies the launcher's icon and Windows version information into the staged engine. |

## Decisions

- **Borders.** Blur preserves mpv's original 36-pixel live blur and the video's normal viewport. Ambient uses gpu-next's full-target background projection with a lighter blur and sets the sharp foreground to 60% of its fitted size. The background and foreground come from the same decoded frame. For Ambient, the background's colors reach the perimeter without an overlay mask. Bars encoded in the video belong to the source picture. The visual design is inspired by Wessel Kroos's MIT-licensed Ambient light for YouTube. [gpu-next background projection](https://github.com/haasn/libplacebo/blob/v7.387.0/src/renderer.c#L2489-L2556) · [Extension license](https://github.com/WesselKroos/youtube-ambilight/blob/develop/LICENSE)
- **Settings.** VideoBorders stores 1 for Dark, 2 for Black, 3 for Blur, and 4 for Ambient. The former Ambient was stored as 3 and keeps its previous behavior under Blur. The empty player uses Dark.
- **Video mouse input.** Left-click shares the pause action with Space. Right-click shares the Playback menu with P. The video bindings stay available when the transport fades. Control areas, modal menus, and mpv's native drag cancellation take precedence.
- **Picture-in-Picture.** The mpv window becomes a borderless, always-on-top mini-player on its current monitor. Enter and exit keep the same file and engine. FrameNook waits for Windows to apply the window style before moving it, and restores the saved normal bounds before restoring maximized or fullscreen state. The skip, play/pause, and restore buttons use the saved UI size while fitting within the compact window. Right-click anywhere in the mini-player opens mpv's native Windows popup at the cursor. The popup uses the same Playback actions as the keyboard menu. Compact in-video lists use monitor DPI for their text instead of shrinking with the viewport height.
- **Redraw.** The timer still handles pointer reveal and fading. Playback property observers, Settings actions, and pointer changes invalidate the current frame. A stable scene exits before view rendering or text escaping. When adding a visible state, route changes through set_state or mark the scene dirty.
- **Local input.** Check the drive type before looking up the path. Fixed, removable, optical, and RAM drives are permitted. Mapped network and unknown drive types are rejected. The check concerns the source drive and the app's own playback inputs. Decoder isolation, system picker navigation, and filesystem redirection are separate concerns.
- **Demo launcher.** The final line chains directly to the other batch file. The old CALL reparsed the expanded path, which broke folders containing a literal pair of percent signs.
- **Playback preferences.** Store language indices alongside existing settings. Use mpv's language matching at the next open and reset manual track overrides on file change. Speed and subtitle delay are per-file engine options. [mpv track selection and file-local options](https://mpv.io/manual/stable/#track-selection)
- **Resume.** Capture the seek position before mpv unloads a video and use the end reason to clear completed videos. Ignore positions under five seconds or within five seconds of the end. Key the local INI by a hash of the path, size, and modification time. A resume prompt temporarily pauses playback and preserves the saved position if the user closes the player while it is open. Engine watch-later is turned off because FrameNook owns the prompt.
- **Subtitle imports.** Reuse the video picker and drive checks. Capture the loaded video identity at picker launch and discard the result if playback changed before the dialog returned.
- **Release layout.** The launcher passes the engine its absolute configuration directory and hands local file paths to the player script after it is ready. The ZIP includes the branded engine at `runtime/FrameNook.exe` and its mpv license. The engine owns the visible window and loads the shared icon from its `IDI_ICON1` resource. The build checks the upstream mpv hash before preparing that copy.
- **One player window.** The launcher holds a Windows-session mutex through the full engine lifetime. It puts the engine in a kill-on-close job before starting it so the instance cannot outlive its launcher. A hidden window receives only a bounded packet of file paths. The launcher converts these to one script call over a private pipe whose connected handle is inherited by mpv. The Lua loader uses the same local file and video checks as the in-player picker. The built-in timeline thumbnails remain separate short-lived decoding jobs.
- **Folder browser.** Both **Next video** and the folder picker use the same numeric filename ordering. After EOF the player tracks the last finished video's folder for these two actions. A menu result is discarded if the player changes before it arrives.
- **Key repeat.** The four arrow keys use mpv's repeatable command prefix. Left and Right run the current seek action, and Up and Down adjust volume by five percentage points. After 350 ms, mpv repeats the action up to five times per second until release. [mpv input command prefixes](https://mpv.io/manual/stable/#input-command-prefixes)
- **Volume.** The player restores the integer Volume value in the local INI before starting playback. An absent or out-of-range value uses 50%. The volume observer saves the rounded percentage after 400 ms without a change, and shutdown flushes the current level.
- **Timeline previews.** The normal overlay draws the timestamp. A separate invocation of the same mpv executable decodes one 192×108 frame from the already-validated local path, with configs, scripts, external references, audio, and subtitles disabled. The first request starts on hover. Subsequent requests start at least 120 ms apart, with at most one in flight, and use the latest cursor position. Timestamps are sampled at half-second intervals for decoding. The nearest of up to six cached frames stays visible between results. The player clears the preview and aborts pending work when hover ends or the video unloads. [mpv subprocess and bitmap overlay commands](https://mpv.io/manual/stable/#command-interface)

## Regression suite

On Windows, run `tests/windows-branding.ps1 -Archive <release ZIP> -Scratch <writable folder>` against a fresh build. It compares the two executables' Windows names and icon pixels, then checks the process and icon of the live player window.

The LuaJIT suite mocks mpv and Windows. It checks behavior such as rejecting mapped drives before file lookup, retaining the same scene across 900 paused ticks, and applying the new border choices. On a machine with LuaJIT, run it from the repository root.

~~~powershell
luajit tests/player.lua
~~~

The same suite runs in Docker Desktop's Linux engine with read-only source and test mounts and networking disabled at runtime.

~~~powershell
docker build -t local-video-player-tests tests
$scripts = (Resolve-Path config/scripts/player).Path
$tests = (Resolve-Path tests).Path
$options = @(
    'run', '--rm', '--network', 'none', '--read-only', '--cap-drop', 'ALL',
    '--security-opt', 'no-new-privileges', '--memory', '128m', '--cpus', '0.75',
    '--user', '65534:65534',
    '--mount', "type=bind,source=$scripts,target=/player,readonly",
    '--mount', "type=bind,source=$tests,target=/tests,readonly"
)
docker @options local-video-player-tests luajit /tests/player.lua /player
~~~

Use Windows for the real render and input checks. Open a generated 4:3 clip in a 16:9 window and check that Black is pure black in the unused area. Use a matching 16:9 clip to verify that Blur keeps the original fit and Ambient creates four margins that follow playback. Restart the player and check the selected mode. Exercise the timeline, fullscreen, and track selection. A live network mapping and a physical File Explorer drag require separate Windows checks.

Generate the two-scene projection clip with `tests/new-ambient-fixture.ps1 -Scratch <writable folder>`. In separate fresh ZIP extractions, copy `tests/windows-picture.lua` or `tests/windows-compact.lua` into `config/scripts`. Set `FRAMENOOK_PICTURE_RESULTS` to a writable directory and open the generated clip through the package's FrameNook.exe. The drivers record viewport and projection checks, compact control clicks, Windows popup behavior, and screenshots in that directory.
