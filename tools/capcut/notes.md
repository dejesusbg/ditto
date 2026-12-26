capcut-cli edits CapCut projects on disk. `<project>` is a project's folder.

- Projects, newest first: `ls -t ~/Movies/CapCut/User\ Data/Projects/com.lveditor.draft`. "My last project" is the first one.
- Look before editing: `capcut-cli info "<project>"`, `capcut-cli texts "<project>"`, `capcut-cli segments "<project>"`.
- One command's options: `capcut-cli <command> --help`. Preview a change with `--dry-run`.
- To edit a video in CapCut (cut the silences, add captions, add music), use `capcut-edit`: it makes a new project from video files. `capcut-cli` is for a project that's already there.
- CapCut must be closed while a project is changed. If it refuses because the editor is running, SAY that the user should close CapCut first.
- Subtitles from speech: `capcut-cli caption --help` (needs Whisper).
