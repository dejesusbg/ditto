# Adding a tool

Ditto works through command-line tools. The ones in [`tools/`](tools) are **trusted**: Ditto suggests installing them
when a request needs one, sets them up with the user before the first use, and tells the model how to use them well.

You can add one with a pull request. No Swift needed.

## Start with one command

With the tool on your Mac:

```sh
ditto-cli tools new mytool       # writes both files in ~/.ditto/tools/mytool, from the tool's own help
ditto-cli tools check mytool     # says what's missing, and which options are worth a second look
ditto-cli tools test mytool      # says its example requests to Ditto and checks what it runs
ditto-cli tools suggest mytool   # shows the entry, then opens a form on GitHub with it filled in
```

The first draft is written by your own Claude, Codex or Antigravity, so **read every line of it**. The name, website, licence and
how to install it come from Homebrew or npm. Ditto reads `~/.ditto/tools` as well as its own list, so your tool works right away:
hold the key and use it for a day.

`tools test` is safe to run: every program is a stand-in that only writes down what it was told, so nothing is sent, changed or
deleted. It uses your own plan, about two short model calls per example.

A stand-in takes any command, also one the real tool would refuse. So try each command in your notes for real too, on files you don't need.

You can suggest it with that form, or copy the folder to `tools/` and open a pull request.

### Which tool?

One you use yourself is best. If you'd like an idea, these came out on top after the ones that are on the list, by what Ditto
can't do yet and how many people have them:

| Tool | What people could say |
|---|---|
| `todoist-cli` | "Add milk to my list for tomorrow" (needs an account) |
| `m1ddc` | "Make the other monitor darker" |
| `czkawka` | "Find the photos I have twice" |
| `displayplacer` | "Put the monitor on the left" |
| `ocrmypdf` | "Make this scan searchable" |
| `duti` | "Open PDFs with Preview from now on" |
| `duckdb` | "How much did each city sell, in this CSV?" |
| `glab`, `jira-cli` | "What's assigned to me?" |
| `himalaya` | "Any mail from the bank?" for mail that isn't in Mail |
| `rclone` | "Copy this folder to my Drive" |
| `dockutil` | "Take Podcasts out of the Dock" |
| `pandoc` | "Turn these notes into an ebook" |

## `tool.json`

```json
{
  "name": "GitHub",
  "commands": ["gh"],
  "about": "GitHub: pull requests, issues, repos, releases, checks",
  "website": "https://cli.github.com",
  "license": "MIT",
  "words": ["github", "repo", "pr", "issue"],
  "install": { "brew": "gh" },
  "setup": {
    "steps": [
      {
        "title": "Sign in to GitHub",
        "line": "Terminal opens, then your browser.",
        "button": "Sign In",
        "terminal": "gh auth login --web",
        "check": "gh auth status"
      }
    ]
  },
  "refuse": ["auth login", "auth logout"],
  "examples": [
    { "say": "open my last pull request on github", "expect": ["pr"], "prints": "Fix the menu  https://github.com/ana/site/pull/12" },
    { "say": "merge pull request twelve in ana/site", "expect": ["pr merge", "12"], "asks": true }
  ]
}
```

| Key | What it is |
|---|---|
| `name` | What people call it. The folder's name is its id |
| `commands` | The programs it installs. The first one tells Ditto whether it's there |
| `about` | One line. The model picks tools by it, so say what it does, and what it can do that macOS can't |
| `website`, `license` | Where it comes from (https), and its licence |
| `words` | What people say when they mean it: single words, in lowercase |
| `install` | `brew`, `npm` or both. Someone else's tap is written in full: `someone/tap/tool`. npm needs an exact version and the day you tried it: `"npm": "tool@1.2.3", "date": "2026-12-22"`. Leave it out if the entry brings its own small script, in its `bin` folder, like [`tools/spotify`](tools/spotify) |
| `unofficial` | Only if the service doesn't make or support the tool: one sentence the user sees before the first use |
| `setup` | Leave it out if it works right after installing |
| `refuse` | What the model may never run: `"auth login"` is a subcommand, `"--exec"` a flag, `"*%pipe%"` text anywhere in an argument, `""` the command on its own, `"/-+if[0-9]*/"` a pattern for a whole argument, in capitals or not |
| `runs` | The only subcommands that go ahead without asking. Every other one asks. Use it for a tool that can send, publish or delete, like [`tools/github`](tools/github/tool.json) |
| `asks` | What asks even so: `"branch -D"`, `"--force"`. Without `runs`, everything else goes ahead |
| `question` | What the user is asked: "Change this on GitHub?" |
| `values` | Flags before the subcommand that take a value, like `-C`, so `git -C folder push` is read as a push |
| `writes` | Where its output goes, if it writes over a file without asking: flags like `"-o"`, or `"last"` for the last argument |
| `edits` | What changes a file in place: subcommands that name it right after, like `"set"`, or a pattern for an option. Ditto puts the original in the Trash first, and "undo that" brings it back |
| `env` | Its own settings while Ditto runs it, like not updating itself. Their names start with the command's: `"GH_PROMPT_DISABLED"` for `gh` |
| `download` | Its size, if it's more than about 50 MB with everything it needs: `"230 MB, 700 MB on disk"`. The user sees it before saying yes |
| `opens` | Private folders it can't work without, like `~/.ssh` for git. They stay closed to everything else |

### Examples

`examples` are two to six things people would say that need this tool. They're how you, and whoever changes Ditto later, know it still works.

- `say`: the way people say it, without the tool's name if they wouldn't use it. `{folder}` is an empty folder for the test.
- `expect`: what has to be in one command of the tool. `"a|b"` is either of them.
- `asks`: `true` if Ditto has to ask before that command.
- `prints`: what the stand-in answers, every time it's used. Copy it from the real tool.
- `files`: made-up files in `{folder}`. A name that ends in `/` is a folder.
- `front`: the app in front, if it matters.

### Setup

`steps` are shown one card at a time. Each has:

- `title`, `line`, `button`: short, in plain words. No commands and no jargon.
- `run` (in the background) or `terminal` (opens Terminal, for sign-ins that ask something): what the button does.
- `check`: a command that succeeds once the step is done. **It runs before the card is shown**, so a step that's already
  done is skipped, and again when the tool stops working, so the user goes back to the step that's missing. It has to be
  quick, change nothing, and never make macOS ask for something.

A step without a `title` is silent: it only runs, for example to start the tool in the background.

If the tool works in more than one place, ask with `question` and `choices` in place of `steps`. See
[`tools/figma`](tools/figma/tool.json). Give each choice a `likely`: a quick command that succeeds when the user already works
that way, like having opened the app this month. If exactly one succeeds, Ditto goes with it and doesn't ask.

## `notes.md`

What the model reads instead of `--help`. Keep it under about 1,500 characters:

- the three to five commands that cover most requests, ready to copy
- what goes wrong, and what to do then
- what it can't do, and what to use for that

## What a reviewer checks

- **Source:** the code is public, the licence is open, and it's still maintained.
- **The usual way first:** it works the way most people would expect, with the least to set up. If only part of it needs an
  account, a key or a registered app, that part is an entry of its own, like [`tools/spogo`](tools/spogo) next to
  [`tools/spotify`](tools/spotify), so everything else works right away.
- **Reach:** what it can read, change and send. Anything that sends, buys or deletes must still make Ditto ask.
- **Sign-in:** how it signs in, and where it keeps that. Its own sign-in and setup commands belong in `refuse`. A tool that
  takes its sign-in from the browser won't work: macOS blocks that without asking the user. Use the service's own sign-in.
- **Other apps stay as they were.** The one exception is a tool made for changing an app, like spicetify. Then `unofficial`
  says so before the first use, and `notes.md` has the command that undoes it. No tool turns off a security setting or updates.
- **Unofficial tools** can be trusted, but the card has to say so. A tool that can get the user's account banned can't:
  that's why the WhatsApp entry only opens a chat with the message typed, through WhatsApp's own links.
- **Options that run something else.** Many tools have one (`--exec`, `--on-done`, `--ffmpeg-path`, an output name that starts
  with `|`). Each one gets around Ditto's safety check, so it belongs in `refuse`. Search the tool's manual for "command".
- **Versions.** npm entries are pinned, and so is everything they depend on, by the date. A new version is a pull request of its
  own: look at what changed first. Homebrew can't be pinned, but Homebrew's own people review what goes into its main list.
  Someone else's tap has no such review, so it needs a good reason.
- **Every command** in the entry, read line by line. They run on people's Macs, which is why the list ships with the app
  and isn't downloaded.
- `ditto-cli tools test` works, and it's been tried on a real Mac. GitHub only checks that the entry is complete: it has no model.

# Changing the app

- `swift test` has to pass. It takes less than a minute once it's built.
- If you touched the prompt, the loop or the safety check, run `evals/run.py`: about 150 real tasks in throwaway folders, checked by what
  they leave behind. Programs that reach an app or the internet are replaced by stand-ins. It uses your own plan, about two
  short model calls per task. `scripts/plan.py` only shows the first command for each line of `evals/requests.txt`.
- **Found a command that should have asked, and didn't?** Add it to `Tests/DittoCoreTests/SafetyTests.swift` with the fix. If it's
  serious, tell us privately first: [SECURITY.md](SECURITY.md).
- New things on screen are designed first, then built. Open an issue before you start on something big.
- Be kind. Assume the other person means well.

# Making a release

Only the maintainer can: installed copies refuse an update that isn't signed with the release key.

1. Write what's new in `CHANGELOG.md` under `## <version>`, for the people who use Ditto. Commit.
2. `scripts/release.sh <version>` tests, builds, signs and packs it, and publishes nothing. Try that copy.
3. `scripts/release.sh <version> --publish` puts it on GitHub. Copies that are already installed get it within a day.
