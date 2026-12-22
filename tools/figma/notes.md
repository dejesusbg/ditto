figma-cli works on the file that's open in Figma. `figma-cli eval '<JavaScript>'` runs Figma Plugin API code in it and prints the result. It's the way to read anything and to change what exists.

- A single expression prints itself; several statements need `return`. Top-level `await` works.
- What's selected: `figma-cli eval 'figma.currentPage.selection.map(n => ({id: n.id, name: n.name, type: n.type, w: n.width, h: n.height}))'`
- "This", "this card" or "the design", with Figma in front, is what's selected. If nothing is, SAY so instead of picking something.
- To see a design, LOOK with `figma-cli verify --scale 1 --max 1280`: a picture of the first selected layer. For others, give the id: `for id in 12:3 12:4; do figma-cli verify "$id" --scale 1 --max 1280; done`. Do it before naming, describing or judging anything, and to check a design you just made. The picture is only that layer, with nothing in front of it: one that looks like a notification or a dialog is the design of a notification or a dialog.
- Use the async calls: `getNodeByIdAsync`, `getLocalVariablesAsync`, `getLocalVariableCollectionsAsync`, `getMainComponentAsync`. The ones without Async fail.
- Before changing text, load its font: `await figma.loadFontAsync(node.fontName)`.
- Change size with `node.resize(w, h)`. Colours go from 0 to 1.
- Read and change in one command when you can: `figma-cli eval 'const s = figma.currentPage.selection; if (!s.length) return "nothing selected"; s.forEach((n, i) => n.name = "Card " + (i + 1)); return s.length + " renamed"'`
- New frames: `figma-cli render '<Frame name="Card" w={320} p={24} flex="col" gap={12} bg="#fff" rounded={12}><Text size={16} weight="semibold" color="#000">Title</Text></Frame>'`
- Never delete what the user didn't name.
