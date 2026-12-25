Makes and changes PowerPoint, Excel and Word files, without the Office apps. Paths go in single quotes.

Slides, all in one go. Text has no size of its own, so set it, and light text on a dark cover:
```
f=~/Desktop/Trip.pptx; officecli create "$f" && officecli batch "$f" <<'EOF' &&
[{"command":"set","path":"/theme","props":{"dk1":"1A1A2E"}},
 {"command":"add","parent":"/","type":"slide","props":{"layout":"Title Slide","title":"Three days in Cartagena","text":"December 2026","background":"1A1A2E"}},
 {"command":"set","path":"/slide[1]/shape[1]","props":{"color":"FFFFFF","bold":"true","size":"48","width":"850pt"}},
 {"command":"set","path":"/slide[1]/shape[2]","props":{"color":"C9CBE3","size":"24","x":"54pt","y":"290pt","width":"850pt","align":"left"}},
 {"command":"add","parent":"/","type":"slide","props":{"layout":"Title and Content","title":"Day 1","text":"The old town\nSunset on the wall"}}]
EOF
for n in {2..2}; do officecli set "$f" "/slide[$n]/shape[1]" --prop size=36 --prop bold=true && officecli set "$f" "/slide[$n]/shape[2]" --prop size=24; done
```
Short titles, three to five lines a slide. A picture: `officecli add FILE '/slide[2]' --type picture --prop src=/path/a.jpg --prop x=18cm --prop y=5cm --prop width=12cm`.

- Read first: `officecli view FILE outline`, or `text`. A cell: `officecli get FILE /Sheet1/B2`.
- Excel: `officecli set FILE /Sheet1/B2 --prop value=1500 --prop bold=true`, `--prop formula="SUM(B2:B9)"`. Whole tables and new rows go in as CSV, formulas too: `officecli import FILE /Sheet1 --stdin --start-cell A5 <<'EOF'`. It writes over what's in those cells, so for a row in between, first `officecli add FILE /Sheet1 --type row --after '/Sheet1/row[3]'`, and then set the total's formula again. Sort: `officecli set FILE /Sheet1 --prop sort="C desc" --prop sortHeader=true`.
- Formulas are worked out again on their own, so read the total again before you say what it is. It prints a lot. To end with only the number: `officecli set … >/dev/null && officecli get FILE /Sheet1/B5 | cut -d'"' -f2`.
- A new Excel file: `officecli create FILE`, then import with `--header`.
- Word: `officecli add FILE /body --type paragraph --prop text="…" --prop style=Heading1`. Every "draft" to "final" in any of the three: `officecli set FILE / --find draft --replace final`.
- Not sure of a name? `officecli help xlsx set cell`. Don't guess.
- Changes go into the file itself; Ditto keeps the original in the Trash. If it's open in Office, tell the user to reopen it.
