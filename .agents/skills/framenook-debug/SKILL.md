---
name: framenook-debug
description: Diagnose, resume, or verify a FrameNook bug involving playback, seeking, timeline previews, subtitles, settings, the Windows launcher, or a packaged release. Use when a chat asks to continue a FrameNook bug, even if the request uses no skill name.
---

# Debug a FrameNook bug

1. Identify the actual checkout, branch, and revision. For a continuation, read the handoff the user named or [the active bug record](../../../docs/local/BUG_STATUS.md). Compare its affected build and last observation with the checkout. If the record is missing, empty, or points to another revision, report the gap and continue with evidence from the current request and checkout. Ask which issue the user means only if meaningful ambiguity remains.
2. Use [the player notes](../../../docs/PLAYER.md) to choose the smallest useful reproduction. For overlay or playback behavior, use a generated fixture and the normal Windows launcher. For settings, try an isolated profile and verify persistence after restart. For a defect reported against the ZIP, identify the affected package and exercise `FrameNook.exe` from a clean extraction. Match the reported input and environment where they matter.
3. Record the expected and observed behavior. Separate what the checkout or notes show from what you reproduced. Read-only requests stay within inspection and avoid code changes, builds, launches, and record updates unless the user explicitly includes a check. If implementation is in scope, fix the verified cause and rerun the original reproduction on the corrected build, adding the relevant existing regression checks.
4. Report the branch and revision, affected build, last verified result, and next check. After authorized work that changes the investigation, update the existing bug record with those details and any open questions. Keep private media, personal settings, and generated logs out of Git.
