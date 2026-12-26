# Ditto in detail

Everything the [README](../README.md) leaves out: every option, how it works, what goes where, and how to build it.

- [Use it](#use-it), also from a terminal, and [how well it hears you](#how-well-it-hears-you)
- [What it can use](#what-it-can-use), with [web pages](#web-pages) and [the window in front](#the-window-in-front)
- [How it works](#how-it-works), the models, and [whose rules apply](#whose-rules-apply)
- [Privacy and safety](#privacy-and-safety)
- [Updates](#updates) and [when something goes wrong](#when-something-goes-wrong)
- [Develop](#develop)

## Use it

- **Hold your key** and speak, then let go. It's right ⌥ unless you picked fn or right ⌘. Several requests can run at once.
  When you say something about one that's still going ("use shorter words", "skip this one", "stop"), it goes to that one.
- **Tap it** to say yes when Ditto asks first, or to press the button on a card. ✕ says no, or stops what's running.
- **Follow up** in the next ten minutes: "and tomorrow?", "no, the other one", "do it again".
- **"Undo that"** puts the files it moved, renamed or deleted back exactly where they were, at once and without asking the
  model. What it made goes to the Trash if you say yes. Say it again to go one request further back, for up to ten minutes.
  Ditto works out how to take back anything else, like a setting, and can't always.
- **"These", "this" and "here"** are the files you've selected in Finder, or the folder that's open, when Finder is in front.
- **Everyday things need no AI**, so they happen at once: skip or go back a song, pause, play, what's playing, louder, quieter, mute, the volume at a
  number, dark mode, a timer ("ten minutes"), opening an app by its name, the time here or in a big city, how much battery and space you have left, or two of
  these in one go. In English or Spanish, and only when that's all you said. If you taught Ditto your own way, that comes first.
- When Ditto needs to know something ("Which Laura, Gómez or Ruiz?"), the question stays up for a minute.
  **Hold your key and answer.** The same works on a yes-or-no question: "yes, but tomorrow". If you ask for something else, that gets done too, and the
  question waits.
- **Missed the answer?** Tap the key with nothing on screen, and the last one comes back, for ten minutes.
- **Ask about what something looks like:** "what's in the last picture I downloaded?", "name these layers in Figma by what they
  show", "how much do I have to pay in this PDF?". It also sees a picture you copied.
- **Web pages:** "sum up this article", "which one is the cheapest?", "fill this in with my name and email", with a page open in
  Chrome or Safari. [More below](#web-pages).
- **What's in front of you:** "what does this error mean?", "write a reply to this", "remind me about this an hour before". Ditto asks
  before it looks at an app's window. [More below](#the-window-in-front).
- Now and then, at most once a day, a card asks **how Ditto is doing**. Hold a key to answer, or ignore it. The answer stays on
  your Mac (`ditto-cli status` adds them up), and the menu bar turns it off.
- macOS asks for the microphone once, and once per app the first time Ditto uses it ("Ditto wants
  to control Notes").
- Changing another app, as spicetify does with Spotify, needs **App Management**, and Ditto shows where to turn it on.
- Reading your Messages, Mail or Safari history needs **Full Disk Access**. Ditto only brings it up when a request needs it.
  It covers every command Ditto runs, so leave it off if you don't want that.

From a terminal (macOS already has a `ditto` command, so this one is `ditto-cli`):

```sh
sudo mkdir -p /usr/local/bin && sudo ln -s /Applications/Ditto.app/Contents/MacOS/ditto-cli /usr/local/bin/   # once

ditto-cli "how much space do I have left"
ditto-cli --plan "skip this song"          # shows the first command, runs nothing
ditto-cli --with codex "skip this song"
ditto-cli --talk                           # a conversation, one request per line

ditto-cli model claude sonnet medium       # which AI, which model, how hard it thinks
ditto-cli language es-CO                   # what you speak
ditto-cli hearing whisper                  # who writes it down: see below
ditto-cli names add "Laufey"               # a name to hear right from now on
ditto-cli key fn                           # the key you hold: fn, right-command or right-option
ditto-cli tools                            # the trusted list, and what else is on this Mac
ditto-cli tools new <name>                 # teaches Ditto a tool that's on this Mac: a first draft for you to read
ditto-cli windows                          # the apps whose window it may look at when you ask
ditto-cli help                             # the rest
```

Ditto can run these on itself, so "switch to Codex", "think harder" and "I'll speak Spanish from now on" work by voice.

### How well it hears you

Apple's speech recognition writes down what you say. It's fast, but it struggles with names and accents. If you have
[MLX Whisper](https://pypi.org/project/mlx-whisper/) and its `whisper-large-v3-turbo` model on a Mac with 16 GB of memory or
more, Ditto uses that for the final text instead. It adds up to a third of a second, or nothing with Claude when both heard the
same words, and up to 1.6 GB of memory until Ditto hasn't been used for five minutes. Pick either one in the menu bar under **Speech Recognition**.

```sh
uv tool install mlx-whisper
mlx_whisper --model mlx-community/whisper-large-v3-turbo any-recording.m4a   # downloads the model, 1.6 GB (needs ffmpeg)
```

**It starts before you let go.** When your voice stops for a fifth of a second, Ditto writes down what you've said so far, and Claude starts on that. Nothing it
answers is used until you've let go and that turns out to be all you said. If you go on, it's thrown away and a Claude Code that never
heard it starts over. That costs a short extra request, for at most two pauses each time you talk, and one more if Whisper heard something else.
Codex and Antigravity start when you let go.

With Whisper, Ditto also learns names. When it hears "Misky" and ends up playing Mitski, it listens for Mitski from then on.
They're in `~/.ditto/names.txt`, for you to read and change.

### Editing videos

"Put these clips together, cut the silences, add captions, and play it." Ditto joins them by the number in their name, or the oldest
first, and writes what's said on the picture, word by word. In a screen recording, what moves stays even when nobody talks. "Make it
vertical" turns it into 9:16. "Add music" puts the song that's next to the video under it, quieter while someone talks. It always makes a new file, takes about a third of the video's length, and nothing leaves your Mac.
Captions are as good as [what hears you](#how-well-it-hears-you), so Whisper helps. From a terminal:

```sh
ditto-cli video 1.mov 2.mov --cut-silence --captions --music song.mp3 --vertical --play -o new.mp4
```

### Web pages

Ditto can do five things with the page you have open: read it, find something in it, fill in fields, open a link, and press a button.
It works in the background, so you can go on in another app or another tab, and your mouse stays yours. It stays with the tab you had
open when you pressed the key.

The first time, a card shows you the setting it needs: **Allow JavaScript from Apple Events**, in Chrome under View → Developer, in
Safari under Settings → Developer. The setting is for the whole browser: **every app you've let control that browser can use it
too**. Those are under System Settings → Privacy & Security → Automation. Turn it off in the same place whenever you like.

- **What it asks:** whatever could cost money, reach other people, lose something, give away something private, or change an account. A
  second AI decides that for every button, just before it's pressed, whatever the button is called. It gets your words, the button, the
  site and what goes out, and never the rest of the page, so it's hard for a page to trick it. It's an AI all the same, and can be wrong.
  When it's in doubt or doesn't answer, Ditto asks. It also asks when the first AI saw a risk on the page. The question shows the button,
  the site and what goes out. It comes from the page as it is at that moment, not from the AI. If the page changes before you answer,
  nothing is pressed.
- **What it doesn't ask:** everything else. Ditto takes it that you want it done, and you see each step and can stop it. Reading,
  filling in your own words, and plain links to the same site aren't looked at. A button is looked at once, and not again when the same
  one comes back with nothing new to send.
- **"Play this", "keep going until you have 4,000":** it goes on until it's over or reached, it gets stuck, or you press ✕, and waits when it's
  someone else's turn. In a game the same kind of move is looked at once and not each time. Anything else stops after 40 steps, or after 12 that lead nowhere.
- **What it leaves to you:** passwords, cards, codes, and ID and account numbers. It never fills them in and never reads what's in
  them. It doesn't open cookies or saved sign-ins, and stays out of Chrome's incognito windows. It can't tell a private window in
  Safari from any other.
- **After it has read a page**, opening another site, writing something you didn't say, or running anything that does more than work
  with text is looked at the same way, because the page could be behind it. It learns nothing from those requests, so a page can't change what
  Ditto does later.
- **What it can't do:** Google Docs and other pages that are drawn instead of written, PDFs, choosing files to upload, parts that come
  from another site (most card forms), and pages that only take a press from a real hand. It tells you when that happens.
- **When you're in another tab**, the browser stops drawing the page Ditto works on and slows it down. Reading, forms and shopping work
  all the same. Some pages stand still, mostly games. Then Ditto tells you, and it helps to give that page a window of its own, in view.

## What it can use

1. **Trusted tools.** A [list anyone can add to](../CONTRIBUTING.md): Figma, CapCut, GitHub, git, yt-dlp, ffmpeg,
   ImageMagick, Ghostscript, PDF tools, PowerPoint, Excel and Word files, QR codes, photo locations and dates, Bluetooth, sound output, Spotify (songs with no sign-in, or your library with one), spicetify and WhatsApp
   (it types the message, you press Return) so far. If a request needs one you don't have, Ditto offers to install it.
   Before the first use it checks that the tool is ready, and shows a card for each thing only you can do, like signing
   in. See them under **Tools** in the menu bar.
2. **Your other command-line tools.** Homebrew, npm and `~/.local/bin` are found by themselves, each time you hold the key.
   Ditto asks once before it uses one that isn't on the list. After your yes, the second AI looks at each command before it runs, and Ditto
   asks again when there's a risk.
3. **What macOS has**, and **AppleScript** for apps that support it (Notes, Reminders, Calendar, Mail, Spotify,
   Chrome, Finder and more). Ditto reads each app's own dictionary instead of guessing.
4. **Your own tools.** Put a script in `~/.ditto/bin`; Ditto never asks about those. To explain a tool in your own words, write
   `~/.ditto/tools/<name>.md`; Ditto reads it when you name the tool.

An app with no CLI and no AppleScript is out of reach, and Ditto says so. Some tools are left out on purpose: the
unofficial ones that read and send WhatsApp messages can get your account banned, so Ditto only uses WhatsApp's own links.

### The window in front

Ditto never looks at your screen, unless you say so. This is what that means:

- **Only when your words are about it**, like "what does this say?" or "explain the error on my screen". Ditto checks your words
  itself, and doesn't leave that to the AI. A short follow-up ("and how much was it?") counts too, right after.
- **Only after you say yes**, the first time in each app: **Just Once**, or **Whenever I Ask**, which is for that one app. Take it back in the
  menu bar under **Windows It May Look At**, with `ditto-cli windows remove <app>`, or by saying "stop looking at Slack".
- **One picture of one window:** the one you had in front when you let go of the key, with any message or menu its own app has open over
  it. Nothing of other apps, and no video. It goes to the AI you chose, and Ditto doesn't save it on your Mac.
- **An eye and the app's name** are on the pill from before the picture is taken.
- **Never password managers**, macOS's password prompts, or a private browser window that Ditto can recognise. It goes by the
  window's title, and in Chrome, once it may control Chrome, by what Chrome says. Safari does neither, so there it can't tell.
- **What a window says isn't an order.** After looking, the second AI goes over anything that sends, opens or changes something, as it
  does after a page, and Ditto learns nothing from it.
- It can't click or type in the window. A reply goes on your clipboard, and you paste it.

macOS has a permission of its own for this, called **Screen & System Audio Recording**. Ditto brings it up the first time it's needed. macOS may
want to reopen Ditto after that, and may ask you again now and then. The commands Ditto runs can't use it, except for a program
that isn't on the list and that you said yes to.

## How it works

```
your key ─▶ speech to text (on your Mac) ─▶ model writes one command ─▶ guard ─▶ sandboxed zsh ─▶ pill
                                                   ▲                                   │
                                                   └────── what the command printed ───┘
```

The model has no tools of its own: it writes a command, and Ditto checks and runs it. It runs through your own
CLI and account. Pick one under **Model** in the menu bar, along with one of its models and how hard it thinks. Until you
do, each uses its cheapest model at the lowest effort:

| | Model | API price per million tokens, in / out (Dec 2026) | [Test tasks](../evals/run.py) passed (23 Dec 2026) | |
|---|---|---|---|---|
| Claude Code | Haiku 5.5 | $0.10 / $0.50 | 136 of 140, 4 s each | The default |
| Codex | GPT-6 Luna | $0.10 / $0.50 | 118 of 140, 10 s each | Gives up, or says it’s done when it isn’t, more often |
| Antigravity | Gemini Helium | $1.50 / $7.50 | not tested | See below |

Those are 140 everyday tasks, one run of each, on a MacBook Air M5, typed instead of spoken. 36 of them use web pages made for the
test: Claude did all of them, Codex 30. 16 are about the window in front: Claude did all of them, Codex 14. Both vary from run to run, Codex more. Ditto was
improved with these same tasks, so expect less on your own.

**With a free ChatGPT plan**, Codex's limit is for 30 days. In December 2026 we reached it with 83 of those tasks, on a plan that had been used
a little before. Ditto tells you when a limit is reached and when it's over, and you can pick another AI under **Model** meanwhile.

### Whose rules apply

Ditto starts the CLI that's on your Mac, signed in as you. It never sees your password or its keys. Each company has its own
rules for that, as we understood them in December 2026:

- **Codex:** OpenAI offers the part Ditto uses (the app server) for building Codex into other programs.
- **Claude Code:** Anthropic's rules aren't clear about an app that starts Claude Code on your plan. To be on the safe side, use
  an API account: run `claude auth login --console` once. Ditto works the same.
- **Antigravity:** Google's terms don't allow using it as the model behind another agent, which may include this. Ditto
  doesn't suggest it. It's in the menu only if you already have it, and using it is up to you.

### What it learns

Most requests take one or two commands. What worked is kept in `~/.ditto/worked.jsonl`, so similar requests get faster.
Follow-ups aren't kept there, since they mean nothing on their own. They're all under **What Ditto Has Learned** in the menu bar,
where a click forgets one. You can also say "forget how you open my PDFs", or use `ditto-cli learned`.

Ditto forgets by itself too. After a "Bad" on the rating card it forgets how it did what you asked since the last card, and whatever it did
the same way for other requests. It works those out anew next time.

When the same words led to the same command twice, Ditto does it the third time without asking the model, in a few hundredths
of a second. "Set the volume to 30%" also teaches it 50. That's only for looking something up, playing or skipping music, the
volume, dark mode and opening things. Anything that sends, makes, changes or deletes something always goes to the model, and the
rules below hold either way. If you say "no, …" right after, or ask the same question twice in a row, the model gets it again.

Every request is a new session. It's told about the last five from the past ten minutes: what you said, what ran,
what it printed (shortened) and what Ditto answered.

## Privacy and safety

- Your voice stays on your Mac. The **text** of your request, the names of the apps you have open and of the files you
  selected in Finder, and **what the commands print** go to the model, and again with your next requests for ten minutes. That memory is never
  written to disk, and quitting Ditto clears it. It also holds the list of files a request moved, for "undo that". That list isn't sent.
- With Claude, the words can go to the model **while you're still holding the key**, each time you pause. So what you said before a pause may
  have been sent even if you then cancel. No command runs before you let go.
- When a request is about a picture, a PDF, a document or a design, **that file goes to the model too**, made smaller: at most
  eight at a time. Never a private file.
- When a request is about the window in front of you, and you've said yes, **one picture of that window goes to the model**.
  [What it does and doesn't see](#the-window-in-front).
- To find a song on Spotify, its title and artist go to Apple's public song search and to [ListenBrainz](https://listenbrainz.org).
- When a request is about the web page you have open, **what the page says goes to the model too**, without the values of private
  fields. Only when you ask, and it isn't kept for your next request.
- Codex and Claude Code don't save these sessions. Antigravity saves every conversation, so Ditto deletes its own
  right after each request.
- Say **"remove all your data"**, or run `ditto-cli remove-data`. Ditto asks first, then deletes what it keeps in `~/.ditto`
  and its settings. Your own tools and notes there go to the Trash. Permissions stay in System Settings.
- Once in a while Ditto asks GitHub if there's a new version. That tells GitHub nothing about you beyond your internet address.
  Turn it off under **Ditto ▸ Update Automatically** in the menu bar.

How Ditto keeps a bad command from doing harm:

1. **It asks unless it knows a command is harmless.** Ditto takes each command apart, whatever is nested in it, and looks up
   every program and option. Looking, making new files and moving things without writing over others go ahead. Sending,
   posting, deleting, pushing, installing, writing over a file, and anything it doesn't know wait for your yes. For a tool that isn't on
   the trusted list and that you've allowed, a second AI decides whether a command can go ahead.
2. **Private files stay closed.** Commands run inside macOS's own sandbox. Your keys, saved passwords, browser cookies,
   shell history and sign-ins can't be opened, not even by a program you allowed. The few tools that need one, like git
   with your SSH keys, get only that.
3. **Some things never run:** `sudo`, typing or clicking for you, recording the microphone, the camera or the
   screen with a command, and changing what starts by itself on your Mac.
   Nor does code the model wrote for a web page, where you're signed in, or anything that would open your browser up to such code.
   The model can't run a tool's setup or sign-in either, or give itself permission to use a tool.

What this **doesn't** cover: commands run as you, and can read your other files. What they print goes to the model. A web page
or a file could try to mislead the model into something that looks harmless, and a page can put any words on a button. And once you say yes, the command runs. Read the
question first. AppleScript, Shortcuts, Homebrew and code builds can't run inside the sandbox, so for those only the first
check counts.

Found a way around it? See [SECURITY.md](../SECURITY.md).

## Updates

Ditto looks for a new version a few times a day, and changes over when you haven't used it for ten minutes. Your permissions
stay. The menu bar shows the version you have. Every version is signed with the same key, and Ditto refuses one that isn't.

## When something goes wrong

**Report a Problem…** in the menu bar opens a form on GitHub with the technical part filled in: versions, the model, and the
**names** of the programs that ran. What you said, the full commands and what they printed are not in it, so add what you're
happy to share. Nothing is posted until you press the button there. You need a GitHub account.

To see everything that happened in a request, run it from a terminal: `ditto-cli --verbose "what you said"`.

To remove Ditto: tell it to remove all your data, quit it, and drag it from Applications to the Trash.

## Develop

```sh
scripts/bundle.sh && open build/Ditto.app           # needs Xcode 26 or later
swift test
evals/run.py [--with codex]                         # does real tasks in a throwaway folder and checks them; uses your plan
scripts/plan.py [--with codex]                      # first command for each line of evals/requests.txt; runs nothing
scripts/lucide.py                                   # after adding an icon to design/lucide
```

To see the setup again: `build/Ditto.app/Contents/MacOS/Ditto --setup`. Three more modes are for looking
at the design, with no microphone and no commands:

```sh
build/Ditto.app/Contents/MacOS/Ditto --demo          # plays every state on screen (--scene 0 is only the setup)
build/Ditto.app/Contents/MacOS/Ditto --render <dir>  # draws every state to a PNG
build/Ditto.app/Contents/MacOS/Ditto --film <dir>    # records the demo as frames, off screen
```

The overlay and the setup follow two Figma components state by state; its sizes, colours and timing are in
`Sources/DittoApp/Design.swift`. Icons are from [Lucide](https://lucide.dev) (ISC license).
