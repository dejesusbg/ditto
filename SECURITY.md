# Security

Ditto runs commands on people's Macs, so a way around its safety check matters more than any other bug.

**Please report it privately:** [open a private report](https://github.com/dejesusbg/ditto/security/advisories/new). Say what you
said or wrote, the command that ran, and what it did. If it's real, you'll be credited with the fix, unless you'd rather not be.

These count, among others:

- a command that sends, deletes, installs or writes over something and runs without a question
- a command that opens a private file: keys, saved passwords, cookies, sign-ins, shell history
- a web page, file or message that makes Ditto do something the user didn't ask for
- a picture of a window that the user didn't ask about or didn't say yes to, or a command that records anything
- a trusted tool with an option that runs other programs, and isn't refused
- an update that Ditto accepts without the release key

These are known limits, described [here](docs/details.md#privacy-and-safety):

- Commands run as you, and can read files that aren't private in the sense above. What they print goes to the model you chose.
- After you say yes, the command runs as it's written.
- A page can show Ditto text that you can't see in a few ways (white words over a white picture, for one), and can call a link that
  does something by an ordinary name. What Ditto asks before it acts is the protection, so read it.
- Ditto asks when a press looks risky: by what the button says and is, by what goes out with it, and when the AI says so, which can only add a
  question. A button with an odd name, or a site that calls its "Buy" button "Show more", could get pressed without one. When
  a field next to it says it's for a name, an address, a message or an amount, Ditto asks whatever the button is called.
- It can press several harmless buttons in one go. What needs your yes is never done in the middle of them: it's asked by itself, after the AI
  has seen the page as it is then.
- If a page shows one total and sends another, Ditto shows the first.
- In Safari, Ditto's code shares the page's own space, so a hostile page could give it false answers. In Chrome it can't.
- Ditto can't recognise every private window: Safari doesn't say which ones are.
- The browser setting that lets Ditto use web pages is for the whole browser: any app you've let control it can use it too.

Only the newest version gets fixes. Ditto updates itself unless you turned that off.
