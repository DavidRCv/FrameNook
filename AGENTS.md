# Local Video Player

- Read the UI behavior in README.md before changing the controller.
- Keep the prototype on portable Windows x64 mpv. The runtime is pinned and fetched by Install Runtime.ps1.
- Keep controls and layout in config/scripts/controller.lua, local file handling in config/scripts/local_files.lua, and keyboard bindings in config/input.conf. Use mpv APIs for playback.
- Launch with Open Player.cmd. Use New Demo Clip.ps1 and Open Demo.cmd to verify changes against real playback with selectable audio and subtitles.
- Check the overlay with controls both shown and hidden, and check click-to-seek, drag-to-seek, fullscreen, and track selection when changing input or rendering. Use generated clips for verification.
- Keep binaries, generated footage, and captures out of commits. Work locally unless the user requests a remote.
- Keep verification results and bug handoffs in the ignored directory docs/local/.
