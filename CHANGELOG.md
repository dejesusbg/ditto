# Changelog

## 0.2.1

**A safety fix, so please update.** Ditto may use the microphone, and the commands it runs could too: one could have recorded you without
asking. Now no command can record the microphone or the camera, and telling another app to record asks first. A script also can't read a
private file any more by writing its path in two halves. We found this ourselves, and don't know of anyone who was affected.

## 0.2.0

**Two safety fixes, so please update.**

- If your browser allows JavaScript from other apps (Chrome and Safari don't, unless you turned it on), Ditto could run code in the
  page you had open without asking, because it skipped the quoted parts of a script. Now it never does, not even with your yes.
- If you had said yes to a Homebrew program that Ditto has rules for (`wget`, `trash`, `rsync` or `curl`), those rules were skipped
  from then on, and it could download, delete or upload without asking. Now they always count.

What's new:

- **It edits videos.** "Put these clips together, cut the silences and add captions." Also "…and make it vertical". All on your Mac.
- **Accents arrive whole.** "Sum up my expenses by categoría" couldn't find that column, and now it does.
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
