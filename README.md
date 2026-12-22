<img src="Bundle/Assets/app-icon-1024.png" width="72" alt="">

# Ditto

Hold a key, say what you want done, and keep working. Ditto does it in the background with the
command-line tools you already have.

> "Turn the last video I downloaded into a GIF." · "Remind me tomorrow at nine to call the bank." ·
> "Rename the selected layers in Figma to card one, two and three."

It never looks at your screen and never moves your mouse or types for you. If a tool has a CLI,
Ditto can use it: no MCP server or connector. When you ask about a picture, a PDF or a layer in Figma, it opens
that one and looks.

## Install

Paste this in Terminal:

```sh
curl -fsSL https://raw.githubusercontent.com/dejesusbg/ditto/main/install.sh | sh
```

It puts Ditto in Applications and opens it. A short setup at the bottom of your screen does the rest: you hold the key you
want to talk with, and it asks only for what's missing.

**You need** a Mac with an Apple chip, macOS 26 or later, and a Claude or ChatGPT plan (or an API account). If you
have neither [Claude Code](https://claude.com/claude-code) nor [Codex](https://developers.openai.com/codex/cli), the setup gets one for you.

Ditto isn't notarized by Apple, because that takes a paid developer account. The command above works without a warning,
but macOS blocks a copy downloaded in a browser. To build it yourself, see [Develop](#develop).

It's an early version. Expect rough edges, and please [report them](#when-something-goes-wrong).

## Use it

- **Hold your key** and speak, then let go. It's right ⌥ unless you picked fn or right ⌘. Several requests can run at once.
- **Tap it** to say yes when Ditto asks first, or to press the button on a card. ✕ says no, or stops what's running.
- **Follow up** in the next ten minutes: "and tomorrow?", "no, the other one", "do it again".
- When Ditto needs to know something ("Which Laura, Gómez or Ruiz?"), the question stays up for a minute.
  **Hold your key and answer.** The same works on a yes-or-no question: "yes, but tomorrow".
- **Ask about what something looks like:** "what's in the last picture I downloaded?", "name these layers in Figma by what they
  show", "how much do I have to pay in this PDF?". It also sees a picture you copied.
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
ditto-cli help                             # the rest
```

Ditto can run these on itself, so "switch to Codex", "think harder" and "I'll speak Spanish from now on" work by voice.

### How well it hears you

Apple's speech recognition writes down what you say. It's fast, but it struggles with names and accents. If you have
[MLX Whisper](https://pypi.org/project/mlx-whisper/) and its `whisper-large-v3-turbo` model on a Mac with 16 GB of memory or
more, Ditto uses that for the final text instead. It adds about a third of a second, and up to 1.6 GB of memory until Ditto
hasn't been used for five minutes. Pick either one in the menu bar under **Speech Recognition**.

```sh
uv tool install mlx-whisper
mlx_whisper --model mlx-community/whisper-large-v3-turbo any-recording.m4a   # downloads the model, 1.6 GB (needs ffmpeg)
```

With Whisper, Ditto also learns names. When it hears "Misky" and ends up playing Mitski, it listens for Mitski from then on.
They're in `~/.ditto/names.txt`, for you to read and change.

## What it can use

1. **Trusted tools.** A [list anyone can add to](CONTRIBUTING.md): Figma, CapCut, GitHub, git, yt-dlp, ffmpeg, ImageMagick,
   Ghostscript, Spotify (songs with no sign-in, or your library with one), spicetify and WhatsApp (it types the message, you
   press Return) so far. If a request needs one you don't have, Ditto offers to install it. Before the first use it
   checks that the tool is ready, and shows a card for each thing only you can do, like signing in. See them under
   **Tools** in the menu bar.
2. **Your other command-line tools.** Homebrew, npm and `~/.local/bin` are found by themselves, each time you hold the key.
   Ditto asks once before it uses one that isn't on the list.
3. **What macOS has**, and **AppleScript** for apps that support it (Notes, Reminders, Calendar, Mail, Spotify,
   Chrome, Finder and more). Ditto reads each app's own dictionary instead of guessing.
4. **Your own tools.** Put a script in `~/.ditto/bin`; Ditto never asks about those. To explain a tool in your own words, write
   `~/.ditto/tools/<name>.md`; Ditto reads it when you name the tool.

An app with no CLI and no AppleScript is out of reach, and Ditto says so. Some tools are left out on purpose: the
unofficial ones that read and send WhatsApp messages can get your account banned, so Ditto only uses WhatsApp's own links.

## How it works

```
your key ─▶ speech to text (on your Mac) ─▶ model writes one command ─▶ guard ─▶ sandboxed zsh ─▶ pill
                                                   ▲                                   │
                                                   └────── what the command printed ───┘
```

The model has no tools of its own: it writes a command, and Ditto checks and runs it. It runs through your own
CLI and account. Pick one under **Model** in the menu bar, along with one of its models and how hard it thinks. Until you
do, each uses its cheapest model at the lowest effort:

| | Model | API price per million tokens, in / out (Dec 2026) | [Test tasks](evals/run.py) passed (22 Dec 2026) | |
|---|---|---|---|---|
| Claude Code | Haiku 5.5 | $0.10 / $0.50 | 98 of 99, 3 s each | The default |
| Codex | GPT-6 Luna | $0.10 / $0.50 | 55 of 66, 8 s or more each | Gives up, or says it’s done when it isn’t, more often |
| Antigravity | Gemini Helium | $1.50 / $7.50 | not tested | See below |

Those are 33 everyday tasks, run three times with Claude and twice with Codex. Ditto was improved with these same tasks, so
expect less on your own.

### Whose rules apply

Ditto starts the CLI that's on your Mac, signed in as you. It never sees your password or its keys. Each company has its own
rules for that, as we understood them in December 2026:

- **Codex:** OpenAI offers the part Ditto uses (the app server) for building Codex into other programs.
- **Claude Code:** Anthropic's rules aren't clear about an app that starts Claude Code on your plan. To be on the safe side, use
  an API account: run `claude auth login --console` once. Ditto works the same.
- **Antigravity:** Google's terms don't allow using it as the model behind another agent, which may include this. Ditto
  doesn't suggest it. It's in the menu only if you already have it, and using it is up to you.

Most requests take one or two commands. What worked is kept in `~/.ditto/worked.jsonl`, so similar
requests get faster; edit or delete it freely. Follow-ups aren't kept there, since they mean nothing on their own.

Every request is a new session. It's told about the last five from the past ten minutes: what you said, what ran,
what it printed (shortened) and what Ditto answered.

## Privacy and safety

- Your voice stays on your Mac. The **text** of your request, the names of the apps you have open, and **what the
  commands print** go to the model, and again with your next requests for ten minutes. That memory is never
  written to disk, and quitting Ditto clears it.
- When a request is about a picture, a PDF, a document or a design, **that file goes to the model too**, made smaller: at most
  four at a time. Never your screen, and never a private file.
- To find a song on Spotify, its title and artist go to Apple's public song search and to [ListenBrainz](https://listenbrainz.org).
- Codex and Claude Code don't save these sessions. Antigravity saves every conversation, so Ditto deletes its own
  right after each request.
- Say **"remove all your data"**, or run `ditto-cli remove-data`. Ditto asks first, then deletes what it keeps in `~/.ditto`
  and its settings. Your own tools and notes there go to the Trash. Permissions stay in System Settings.
- Once in a while Ditto asks GitHub if there's a new version. That tells GitHub nothing about you beyond your internet address.
  Turn it off under **Ditto ▸ Update Automatically** in the menu bar.

How Ditto keeps a bad command from doing harm:

1. **It asks unless it knows a command is harmless.** Ditto takes each command apart, whatever is nested in it, and looks up
   every program and option. Looking, making new files and moving things without writing over others go ahead. Sending,
   posting, deleting, pushing, installing, writing over a file, and anything it doesn't know wait for your yes.
2. **Private files stay closed.** Commands run inside macOS's own sandbox. Your keys, saved passwords, browser cookies,
   shell history and sign-ins can't be opened, not even by a program you allowed. The few tools that need one, like git
   with your SSH keys, get only that.
3. **Some things never run:** `sudo`, typing or clicking for you, screenshots of your screen, and changing what starts by itself on your Mac.
   The model can't run a tool's setup or sign-in either, or give itself permission to use a tool.

What this **doesn't** cover: commands run as you, and can read your other files. What they print goes to the model. A web page
or a file could try to mislead the model into something that looks harmless. And once you say yes, the command runs. Read the
question first. AppleScript, Shortcuts, Homebrew and code builds can't run inside the sandbox, so for those only the first
check counts.

Found a way around it? See [SECURITY.md](SECURITY.md).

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

MIT licensed.
