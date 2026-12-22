# Security

Ditto runs commands on people's Macs, so a way around its safety check matters more than any other bug.

**Please report it privately:** [open a private report](https://github.com/dejesusbg/ditto/security/advisories/new). Say what you
said or wrote, the command that ran, and what it did. If it's real, you'll be credited with the fix, unless you'd rather not be.

These count, among others:

- a command that sends, deletes, installs or writes over something and runs without a question
- a command that opens a private file: keys, saved passwords, cookies, sign-ins, shell history
- a web page, file or message that makes Ditto do something the user didn't ask for
- a trusted tool with an option that runs other programs, and isn't refused
- an update that Ditto accepts without the release key

These are known limits, described in the [README](README.md#privacy-and-safety):

- Commands run as you, and can read files that aren't private in the sense above. What they print goes to the model you chose.
- After you say yes, the command runs as it's written.

Only the newest version gets fixes. Ditto updates itself unless you turned that off.
