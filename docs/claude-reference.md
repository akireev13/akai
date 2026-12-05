# Claude app reference: top bar and composer

What Claude's own apps show, measured from public screenshots on 2026-12-05, and what AK.AI took from them. Sizes are points, read off the images, so they are approximate (±2). No Anthropic artwork or logos are used in AK.AI.

## Sources

| Shot | What it shows | URL |
|---|---|---|
| iPhone, “Turn ideas into downloadable files” | top bar, composer with text and controls | App Store listing https://apps.apple.com/us/app/claude-by-anthropic/id6473753684, image https://is1-ssl.mzstatic.com/image/thumb/PurpleSource211/v4/67/a2/0d/67a20d9e-e4bb-5bc5-3371-9c1f98f10ce5/Ideas_-__Files.png/800x0w.png |
| iPhone, “Get useful answers wherever you are” | top bar in a chat | https://is1-ssl.mzstatic.com/image/thumb/PurpleSource211/v4/43/e9/c6/43e9c6dd-69d2-5211-be91-5bdf8c81e177/US.png/800x0w.png |
| iPhone, “Write better first drafts” | top bar in a chat | https://is1-ssl.mzstatic.com/image/thumb/PurpleSource221/v4/79/eb/17/79eb17b3-a176-b9f3-8538-0b82b9b8988f/Write.png/800x0w.png |
| iPad, “Turn ideas into downloadable files” | the same composer at tablet width | https://is1-ssl.mzstatic.com/image/thumb/PurpleSource211/v4/76/71/4d/76714d1d-b9a1-6c87-3239-4b78c063efc6/Ideas_-__Files.png/800x0w.png |
| Desktop, “Works inside your files, browser, and more” | desktop window: top bar, chat column, “Reply…” composer | Microsoft Store listing of the desktop app (the same UI as the Mac app) https://apps.microsoft.com/detail/9P6K58THS811, image https://store-images.s-microsoft.com/image/apps.8387.14623156318197416.2222a6d2-32ae-4c91-9e73-03b27916ae1e.03a65421-0408-49fe-b632-a08daa78fc69 |
| Desktop, “Handles your to-do list…” | the same window | https://store-images.s-microsoft.com/image/apps.33309.14623156318197416.2222a6d2-32ae-4c91-9e73-03b27916ae1e.c226f9d5-29f6-4293-8511-caecacac6a1f |
| Desktop, “Codes, reviews, and iterates” | the same window, Code view | https://store-images.s-microsoft.com/image/apps.47710.14623156318197416.2222a6d2-32ae-4c91-9e73-03b27916ae1e.7ec5a5f0-af80-4fb4-be6a-029469fbf118 |
| Desktop composer with the model menu open (2× capture of a 1280-wide window) | composer controls row, model picker, its menu | https://aiuxplayground.com/gallery/claude-model-selection, image https://media.aiuxplayground.com/images/gallery/claude/model-selection/1.webp |

## iPhone

**Top bar.** No chat title and no model picker. Left: the sidebar button, a 44 glass circle. Right: one glass capsule, 44 tall and about 104 wide, holding new chat (a filled speech bubble with a plus) and «···»: two glyphs with room on both sides, not two touching 44 squares. The new-chat button stays in the header on iPhone, where the sidebar is a drawer.

**Composer.** One rounded rectangle, radius about 24, 16 from the screen edges. The text sits on top, about 16 from the left edge and 14 from the top; the controls row sits under it at every length, also when the field is empty:

- left: «+» in a 38 filled circle, then the model name («Opus») in a 38 filled capsule, about 8 apart;
- right: the mic in a 38 filled circle, then the send disc (about 38–40, accent fill, arrow up), about 8 apart;
- about 10 from the shell edges to the controls.

## Desktop (Mac and Windows share the UI)

**Top bar.** Only the window controls, the sidebar toggle, search and back/forward. No chat title over the chat column, no model picker, no new-chat button: new chat is in the sidebar.

**Composer.** Rounded rectangle, radius about 20, a light border and shadow. The placeholder (“How can I help you today?”, “Reply…”) on top, about 21 from the left; the controls row under it:

- left: «+» and one more tool as plain 32 icon buttons, 4 apart;
- right: the model name in regular text with a small chevron («Sonnet 4.5 ⌄»), a 32-tall rounded fill only while hovered or open, then 8, then the 32 send button;
- about 15 from the shell edges to the controls.

The model menu lists the models with a checkmark on the current one.

## What AK.AI uses

- **Mac toolbar:** no title, no model picker, no new-chat button (new chat is in the sidebar, ⌘N still works). Only «···» (Copy Chat, Copy Chat as JSON) as a system toolbar item, `Label("More", systemImage: "ellipsis")` with the menu indicator hidden, so macOS sizes and pads it; shown while a chat is open.
- **iPhone header:** no title and no model picker; sidebar button in a 44 glass circle on the left; new chat and «···» in one glass capsule on the right with 4 inside each end (44 + 44 + 8 = 96 wide, near Claude's 104).
- **Composer, both platforms:** text on top (16 from the shell edge, 14 from the top), controls row under it at every length: «+» on the left; on the right the model name as compact secondary text with a chevron (type(15), chevron type(11), 4 apart, 10 side insets, a 30-tall capsule fill on hover on the Mac), the mic, the send / voice disc. The row has 8 side and 4 bottom insets; the shell keeps `ComposerShape` (radius 24 at this height, like the iPhone app). The mic stays while typing, as in Claude's composer, so the model name does not jump.
- **Not taken:** the model name sits on the right on both platforms (Andrei's choice; Claude's iPhone app puts it on the left beside «+»); AK.AI keeps its own glyphs, monochrome palette and 44 touch targets, with no filled circles behind «+» and the mic.
