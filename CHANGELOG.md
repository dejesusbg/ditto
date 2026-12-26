# Changelog

## 0.7.0

- **Edit a video in CapCut by asking.** "In CapCut, edit the video in my demo folder: cut the silences, add captions, and play it." It makes the
  video and also a CapCut project with the same cuts and captions, so you can still change them there. CapCut closes first, because its projects
  can only be changed while it's closed.
- **Add music to a video.** Leave a song next to the video and say "add music". It stays under your voice and fades out at the end, and in
  CapCut it's a clip of its own.
- **The pill says how far a video is**: cutting the silences, adding captions or music, saving.
- **The right tool comes first** when a request could be for a few of them.
- **`ditto-cli` starts right away in Terminal.** It used to wait 8 seconds.
- **Edited videos keep their colours.** They came out a little lighter than the original.

## 0.6.0

- **See what Ditto has learned, and take it back.** It keeps how it did things that worked, so they go quicker next time. Now they're in
  the menu under "What Ditto Has Learned", where a click forgets one. Or say it: "What have you learned?" "Forget how you open my PDFs."
- **A "Bad" on the rating card makes it forget** how it did what you asked since the last card, so a mistake isn't repeated.
- **Say it your way.** Ditto used to go by certain words to tell that you want two things, that the last one was wrong, or that a game goes on
  until you reach a score. Now the AI that understood your request decides, so "that's not what I was after" works too, and so do other languages.
- **After a yes it checks that nothing was forgotten.** "Text mom happy birthday, remind me to call her at six" does both.
- **Fewer needless questions**: when it writes a reply for you to paste, and when it spells a word on a page letter by letter.

## 0.5.0

- **Five new tools.** "Make a presentation about our trip." "Put 1,800 for the rent in budget.xlsx." "Connect my headphones." "Play the sound
  through the monitor." "A QR code for the Wi-Fi." "Take the location out of these photos." The first time you need one, Ditto offers to install it.
- **Teach Ditto a tool in a minute**: `ditto-cli tools new <name>` writes the first draft from the tool's own help, and `tools test` tries it
  without touching anything. "Suggest for Everyone…" in the Tools menu sends it our way.
- **When a tool changes your file, the original goes to the Trash first**, so "undo that" works for spreadsheets and photos too.
- **It no longer asks when git only reads a setting.**

## 0.4.0

- **It uses the web page you have open**, in Chrome or Safari, while you do something else. "Sum up this article." "Which one is the
  cheapest?" "Put this table in a spreadsheet." "Fill this in with my name and email." It asks when there's a risk, like before it sends, buys, posts or
  deletes, and shows what goes out and where. Everything else it just does. Passwords, cards and codes are always yours to fill in.
- **It stays in the tab you were in** when you pressed the key, so you can go to another one right away. Some pages, mostly games, stand
  still when nobody sees them. Then it tells you.
- **A second AI decides what's risky**, for every button and for every command of a tool that isn't on the trusted list. No list of words lets
  anything through. It never sees the rest of the page, only what's about to happen, so it's hard for a page to trick it. When it's in doubt or
  doesn't answer, Ditto asks you.
- **Say something while it works.** "Use shorter words." "Skip this one." "How far are you?" "Stop." It goes to the work it's about, and if it's about
  something else, Ditto does that at the same time.
- **It never looks at your screen, unless you say so.** Now you can: "What does this error mean?" "Write a reply to this saying yes."
  "Remind me about this an hour before." The first time in each app it asks, for this once or for whenever you ask. It takes one picture of
  the window in front, shows an eye while it looks, and never looks at password managers. The menu bar takes it back.
- **More everyday things happen at once**, without the AI: "volume to thirty", "set a timer for ten minutes", "open Spotify", "what time is it in Tokyo",
  "how much space do I have left", or two of them in one go. English and Spanish.
- **It keeps going when you say so.** "Keep playing until you get to 4,000." It goes on until it's there or you stop it, waits when it's someone else's turn, and doesn't
  ask whether to go on.
- **It starts before you let go of the key.** With Claude, it begins working when your voice stops, and does nothing until you've let go
  and it has all your words.
- **What a page or a window says isn't an order.** After reading one, everything Ditto does is looked at for risks first, also what it could do without asking before.
- **Before it deletes, it lists the files**, and what's inside a folder, from your disk and not from the AI's words.
- **It says "done" less easily.** When one of the things you asked for failed, it does it again or tells you. When the AI only says what
  it's going to do, Ditto has it do that.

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
