# FrameNook

## Bug reports and continuation

- For a FrameNook bug report, continuation, or fix verification, read `.agents/skills/framenook-debug/SKILL.md` before proposing a fix. For a continuation, read the named handoff or `docs/local/BUG_STATUS.md`, then confirm the checkout, branch, revision, and affected build. If the skill is unavailable, use the bug record and `docs/PLAYER.md` to recover the last verified observation and next check. Honor the requested scope.

## Project workflow

- Read the UI behavior in README.md and the design and test notes in docs/PLAYER.md before changing the player.
- Keep the app on portable Windows x64 mpv. The runtime is pinned and fetched by Install Runtime.ps1.
- Use the modules under config/scripts/player for playback state, drawing, preferences, and local file handling. Keep keyboard bindings in config/input.conf and talk to the playback engine through mpv's API.
- Launch with Open Player.cmd. Use New Demo Clip.ps1 and Open Demo.cmd to verify changes against real playback with selectable audio and subtitles.
- Build the Windows package with Build Release.ps1 and verify FrameNook.exe from a fresh extracted copy using generated fixtures.
- Run the Lua regression suite for changes to file validation, settings, or rendering state. Verify visible controls, seeking, tracks, fullscreen, and border rendering on Windows with generated clips.
- Keep binaries, generated footage, and captures out of commits. Work locally unless the user requests a remote.
- Keep verification results and bug handoffs in the ignored directory docs/local/.
