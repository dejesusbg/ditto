<h1 align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="design/wordmark-dark.svg">
    <img src="design/wordmark.svg" width="240" alt="ditto">
  </picture>
</h1>

<p align="center"><b>Hold a key, say what you want, and it gets done.</b><br>A free app for your Mac.</p>

<p align="center">
  <img src="design/demo.gif" width="480" alt="Someone says “Rename these receipts with the store and the date.” While Ditto reads them, they say “And turn on dark mode”, which is done at once. Then “Renamed 5 receipts”. They say “Wait, undo that”, and it puts the 5 files back.">
</p>

Ditto does things on your Mac for you. You ask out loud, and it works in the background while you carry on.

## What you can ask

- "Turn the last video I downloaded into a GIF."
- "Remind me tomorrow at nine to call the bank."
- "How much do I have to pay in this PDF?"
- "What does this error mean?" (The one on your screen. It asks before it looks.)
- "Write a reply to this saying I'll be there."
- "Rename these receipts with the store and the date." And if you don't like it: "Undo that."
- "Put these clips together, cut the silences and add captions."
- "Play Pink in the Night by Mitski."
- "Tell mom I'll call her tonight."
- "Rename this layer in Figma."
- "Fill in this form with my name and email."
- "Put this table in a spreadsheet." (The one on the web page you have open.)
- "How much space do I have left?"

Say it your own way. You can use other languages too, like Spanish.

## Why

> **Voice on anything.**
>
> While you work, your brain gives you ideas, but it also guides the work, and does it.
>
> So hold a key, say anything, and it gets done, flawlessly. That's the idea. People keep making small tools that run an app
> with written commands: one for Figma, one for CapCut, one for almost everything. Put a small, cheap AI in front of them, on
> its lowest setting, and your voice is enough.
>
> Fast, reliable, and without locking you out of your own computer.

## Get Ditto

You need:

- A Mac with an Apple chip (M1 or newer) and macOS 26 or later.
- A Claude or ChatGPT plan. Ditto uses it to understand you.

Then:

1. Press ⌘ and the space bar together, type `Terminal`, and press Return. A window opens.
2. Copy this line, paste it in that window, and press Return:

   ```sh
   curl -fsSL https://raw.githubusercontent.com/dejesusbg/ditto/main/install.sh | sh
   ```

3. Ditto appears at the bottom of your screen and helps you with the rest.

## How to use it

1. **Hold the right ⌥ Option key and talk.** You can pick a different key.
2. **Let go.** Ditto starts working, and tells you when it's done.
3. **If it asks you something,** tap the key to say yes, or hold it and answer. Click ✕ to say no.

To change your language or anything else, click Ditto's icon at the top of your screen.

## Is it safe?

- It only listens while you hold the key, and your voice never leaves your Mac.
- It never looks at your screen, unless you say so. Then it takes one picture of the one window you're asking about.
- It never moves your mouse or types for you.
- It asks before it sends, buys, deletes or installs anything, or replaces a file.
- It can't open your saved passwords, and never fills in passwords or cards on a web page.
- To do what you ask, it sends your words, the names of your open apps and of the files you selected, and what it finds to Claude or ChatGPT. If you ask about
  a picture, a document, or the web page or window you have open, it sends that too.
- It can make mistakes. Read the question before you say yes.

[More about privacy and safety](docs/details.md#privacy-and-safety)

## Questions

**Is it free?** Yes. What you ask counts towards your Claude or ChatGPT plan, and Ditto uses the cheapest model unless you change it.

**Can I use my Claude plan with it?** It works, but Claude's rules aren't clear about apps like this one.
[Read this first](docs/details.md#whose-rules-apply).

**Which apps does it work with?** Many of the ones that come with your Mac, and others like Spotify, Figma, CapCut and WhatsApp. If it
can't use an app, it tells you. [See the list](docs/details.md#what-it-can-use).

**How often does it get it right?** In a test of 140 everyday tasks, Claude's cheapest model did 136 and ChatGPT's did 118. Ditto was
improved with those same tasks, so expect a little less on your own. [See the test](docs/details.md#how-it-works).

**Why does it get names wrong?** Names are hard to hear. [Whisper](docs/details.md#how-well-it-hears-you) helps a lot, and with it
Ditto learns the names you use.

**Why do I need Terminal?** Apple blocks apps downloaded from a browser unless the developer pays for an account. Ditto doesn't have one
yet, and this way it opens normally.

**Something went wrong.** Click Ditto's icon at the top of your screen, then **Report a Problem…**. It's an early version, so this
really helps.

**How do I remove it?** Tell Ditto "remove all your data", quit it, and drag it from Applications to the Trash.

## Want to help?

Ditto is open source. You can [teach it to use a new tool](CONTRIBUTING.md), [see how it works inside](docs/details.md), or
[tell us in private](SECURITY.md) if you find a safety problem.

[What's new](CHANGELOG.md) · [MIT license](LICENSE)
