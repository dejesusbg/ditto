# Changelog

## 0.2.0

**Safety fix, so please update.** If you had said yes to a Homebrew program that Ditto has rules for (`wget`, `trash`, `rsync` or
`curl`), those rules were skipped from then on, and it could download, delete or upload without asking. Now they always count.

- **It edits videos.** "Put these clips together, cut the silences and add captions." Also "…and make it vertical". All on your Mac.
- **"Undo that"** puts back the files it moved, renamed or deleted, at once.
- **"These"** means the files you have selected in Finder, or the folder that's open.
- **Faster.** Skipping a song, the volume, dark mode and a few more happen at once, without the AI. So does what you've asked twice
  before, if it's harmless. With Whisper and Claude, Ditto starts working while Whisper still listens.
- What you said stays on screen while it thinks, and tapping the key brings the last result back.
- Ask for something else while a question is waiting, and the question stays.
- Reads and splits PDFs, and looks at eight files at a time instead of four.
- Asks less when nothing can go wrong, and never the same thing twice.

## 0.1.0

The first public version.

- Hold a key, say what you want done, and keep working. Pick the key by holding it: right ⌥, right ⌘ or fn.
- Works with your own Claude Code or Codex.
- 12 trusted tools, among them Figma, CapCut, GitHub, ffmpeg and Spotify, set up the first time you need them.
- Hears you with Apple's speech recognition, or with your own Whisper if you have it, and learns the names it got wrong.
- Asks before anything that sends, deletes, installs or writes over a file. Private files stay closed to every command.
- Looks at pictures, PDFs, documents and Figma layers when you ask about them.
- Updates itself, and shows its version in the menu bar.
