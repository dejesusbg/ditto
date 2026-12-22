capcut-cli edits CapCut projects on disk. `<project>` is a project's folder.

- Projects, newest first: `ls -t ~/Movies/CapCut/User\ Data/Projects/com.lveditor.draft`. "My last project" is the first one.
- Look before editing: `capcut-cli info "<project>"`, `capcut-cli texts "<project>"`, `capcut-cli segments "<project>"`.
- One command's options: `capcut-cli <command> --help`. Preview a change with `--dry-run`.
- CapCut must be closed while a project is changed. If it refuses because the editor is running, SAY that the user should close CapCut first.
- Subtitles from speech: `capcut-cli caption --help` (needs Whisper).
