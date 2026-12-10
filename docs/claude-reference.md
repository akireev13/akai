# Claude app reference: top bar, composer and answer text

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

**Top bar.** Only the window controls, the sidebar toggle, search and back/forward. No chat title over the chat column, no model picker, no new-chat button: new chat is in the sidebar. The sidebar toggle is the first button after the window controls; the buttons are plain glyphs with no fill at rest.

**Composer.** Rounded rectangle, radius about 20, a light border and shadow. The placeholder (“How can I help you today?”, “Reply…”) on top, about 21 from the left; the controls row under it:

- left: «+» and one more tool as plain 32 icon buttons, 4 apart;
- right: the model name in regular text with a small chevron («Sonnet 4.5 ⌄»), a 32-tall rounded fill only while hovered or open, then 8, then the 32 send button;
- about 15 from the shell edges to the controls.

The model menu lists the models with a checkmark on the current one. Below them «Effort» opens the current model's effort levels (Low, Medium, High, Extra high, Max; not every model has every level, and some have none), with the model's recommended level marked «Default»; the composer shows the chosen model and effort next to the send button. The choice belongs to the open chat: picking in one chat leaves the others as they are, and a new chat starts with the last model and effort picked (Claude's help article «Change the model, effort, and thinking settings», https://support.claude.com/en/articles/8664678, read 2026-12-06).

## What AK.AI uses

- **Mac toolbar:** no title, no model picker, no new-chat button (new chat is in the sidebar, ⌘N still works). Two system toolbar items, both at `.controlSize(.large)`: the sidebar button (`sidebar.left`), the app's own item in the sidebar column right after the window controls, as in Claude's app, in place of the split view's toggle; and «···», the chat menu, while a chat is open. At the regular size macOS 26 draws a SwiftUI toolbar item as a glass pill only as wide as its glyph, about 26–30 × 35, the narrow tall pill seen in TestFlight 15.1; at the large size it is a circle of about 33 × 35, like Finder's single toolbar buttons (36). The size used to follow the app's text scale (regular at 1.0, large at 1.15, extra large from 1.3); now it is always large. With the sidebar open the sidebar button is a plain glyph, as the split view's toggle was; with it closed it is a glass circle.
- **iPhone header:** no title and no model picker; sidebar button in a 44 glass circle on the left; new chat and «···» in one glass capsule on the right with 4 inside each end (44 + 44 + 8 = 96 wide, near Claude's 104).
- **Chat in a project:** the one exception to «no title». The project's name, small secondary text after a folder glyph, opens the project: on the iPhone and iPad right after the sidebar button, on the Mac at the top of the chat column, under the toolbar, which stays empty.
- **Composer, both platforms:** text on top (16 from the shell edge, 14 from the top), controls row under it at every length: «+» on the left; on the right the model name as compact secondary text with a chevron (type(15), chevron type(11), 4 apart, 10 side insets, a 30-tall capsule fill on hover on the Mac), followed by « · <effort>» only when the effort is not the model's default, the mic, the send / voice disc. The model menu has Claude's «Effort» submenu under the models. The row has 8 side and 4 bottom insets; the shell keeps `ComposerShape` (radius 24 at this height, like the iPhone app). The mic stays while typing, as in Claude's composer, so the model name does not jump.
- **Not taken:** the model name sits on the right on both platforms (Andrei's choice; Claude's iPhone app puts it on the left beside «+»); AK.AI keeps its own glyphs, monochrome palette and 44 touch targets, with no filled circles behind «+» and the mic.

## Answer text

Read on 2026-12-05 from claude.ai's public static assets: the stylesheet `https://assets-proxy.anthropic.com/claude-ai/v2/assets/v1/c6a992d55-Yo76p-v2.css` and the scripts a public `claude.ai/share/…` page loads, plus the reply font files from the same host. The Mac and Windows apps show the same web UI. Checked against the desktop shot “Works inside your files…” above.

**What Claude shows.** A reply is a `.prose` block at prose size `base` (the `chat-classic` chat): 15 px text on 21 px lines (1.4), with the desktop root at 16 px. Margins sit only on top of a block, the first block has none, and every gap is a multiple of one flow unit, 0.75 em (11.25 px):

| Between | Rule | px at 15 |
|---|---|---|
| lines of a paragraph | line-height 1.4 | 21 |
| paragraphs; a paragraph and a list, quote, code block or table | flow | 11.25 |
| list items; a nested list under its item | flow × 0.333 | 3.75 |
| after a list, around a divider, after a table | flow × 2 | 22.5 |
| above a heading (`#` renders as h2) | `#` flow × 2.5, `##` × 2, `###` and below × 1.667 | 28 / 22.5 / 19 |
| under a heading | flow × 0.667 | 7.5 |
| code block lines | 13 px on 20 px (1.5) | |

The reply face is Anthropic Serif (x-height 0.54 em). It has no Cyrillic and its metric-matched fallbacks cover only Latin, so a Russian reply is set in plain Georgia, x-height 0.481 em: 7.2 px of x-height on a 21 px line. SF's x-height is 0.526 em, so at the same em values AK.AI's Russian text looked denser than Claude's.

The desktop shot (sans reply face, 1 em ≈ 34 px at 3840 wide) agrees: lines 53 px apart (1.55 em), list items 72 (2.1 em), paragraph to list 81 (2.36 em). It is an older build (January 2026): roomier list items, no extra gap after a list.

**What AK.AI uses.** The same rules, converted to SF by x-height: each Claude distance, baseline to baseline, × 0.526 / 0.481 = 1.094, minus SF's own line height (1.193 em), because SwiftUI's line spacing and block margins are added to the font's line box while CSS line-height is the whole box. Values are em of the reply size (17 at the default text size on iPhone and Mac) and follow the text size setting. A heading's top is the paragraph gap plus Claude's extra (h-space − 1) × flow, converted the same way.

| | Claude (baseline to baseline) | AK.AI | At 17 (before) |
|---|---|---|---|
| line spacing | 1.4 em | +0.34 em, line 1.53 em | +5.8 (+3.7) |
| paragraph gap; also quotes, code blocks and question cards between Markdown parts | 2.15 em | 1.16 em | 20 (16) |
| list items | 1.65 em | 0.61 em | 10 (6) |
| after a list | 2.9 em | 1.98 em | 34 (16) |
| above H1 / H2 / H3–H6 | `#` / `##` / `###` | 2.39 / 1.98 / 1.7 em | 41 / 34 / 29 (16) |
| under a heading | | 0.89 em | 15 (8) |
| around a divider, after a table | | 1.8 em | 31 (20 / 16) |
| code lines | 1.5 | +0.31 em of the 13 pt code, 1.5 | 19.5 (19) |
| heading lines | 1.25 for `#`, 1.3 below | +0.17 em on H1, +0.23 em below | |

User bubbles and the reasoning text share the theme and follow the same rules. Not taken: Claude's heading sizes (`#` at 1.375 em or less) and its list and quote indents; AK.AI keeps headings at 24 / 22 / 20 and its own indents. MarkdownUI uses the larger of two neighbouring margins, which gives Claude's top-only margins for these values; in a loose list (blank lines between items) it keeps the paragraph gap between items, where Claude uses the item gap.

Wide tables: Claude puts a table in a `.prose-scroll` box that scrolls sideways, so a table never widens the chat. AK.AI does the same on iPhone and Mac: no cell is narrower than its longest word (at most 16 em), a table whose narrowest layout fits the column is laid out as before, and a wider one scrolls sideways inside the column.

## Dark theme

Claude's and ChatGPT's chat areas are dark grey, not black. Values from their public stylesheets, read on 2026-12-05:

| App | Token | Light | Dark | Source |
|---|---|---|---|---|
| ChatGPT | `--color-surface`, the chat background | #FFFFFF | #212121 | chatgpt.com, `/cdn/assets/startup-v2/optimized/assets/18dd346d322a.css` |
| ChatGPT | `--color-surface-secondary`, raised surfaces | #E8E8E8 | #303030 | the same file |
| ChatGPT | `--color-border` | #0000001A | #FFFFFF26 (#424242 over #212121) | the same file |
| Claude | `--bg-100` → `--_gray-800`, the chat background | | hsl(60 6.5% 12.2%) ≈ #21211D | https://assets-proxy.anthropic.com/claude-ai/v1/_next/static/css/5f9618b8fe0ac1d6.css |

**What AK.AI uses (dark only, light is unchanged).** ChatGPT's #212121 was tried first; Andrei wanted it darker, so the chat surface sits halfway between black and it, and the surfaces on it sit halfway between their old values on black and ChatGPT's:

- `background` #111111: the chat on the Mac and iPhone (also behind the iPhone drawer), the voice screen and the file viewer;
- `containerHighest` #222222: cards, attachments and the composer before iOS / macOS 26;
- `userBubble` and `divider` #252525, `border` #303030; `control` stays #232323;
- `sidebar` stays #000000.

The fades over the chat, code blocks, tables and inline code are translucent ink or read `background`, so they follow it.

## Usage limits

Sources, read on 2026-12-10:

- Claude's Settings → Usage («Your usage limits»): one row per limit, the name on the left with when it resets under it, a thin rounded bar filled with the used share and the share as a caption. Claude's help article «About limit resets» (https://support.claude.com/en/articles/17007452-about-limit-resets) names the limits (a five-hour session limit and a weekly usage limit), says their resets are listed in Settings → Usage and that a message in the chat says when a limit is reached. The iPhone app keeps the same page in its Settings.
- Cursor's and Codex's composers: a small ring next to the model picker that fills as the context is used; hovering names the share, clicking opens the details.

**What AK.AI uses.**

- **Rows** (Mac popover and iPhone page): the title on the left («Текущая сессия» for the five-hour window, «Неделя · все модели», «Fable · неделя»), the reset in local time under it («Сброс в 14:20», «Сброс завтра в 09:00», «Сброс в пт, 12 дек., в 09:00»; no line when the hub does not know it); on the right a 100 × 6 rounded bar filled with the used share, as Claude draws it, and under it what is left («Осталось 77 %», Andrei's choice; Claude's caption gives the used share). Only the windows the hub reports, in its order: Andrei's own account has no five-hour window, so there is no row and no placeholder for it.
- **Colours:** grey (`secondaryText`) fill; `warning` (orange) when 20 % or less is left (80 % used) or the hub says `allowed_warning`; `danger` (red) when the window is exhausted.
- **Mac:** a ring in the composer's controls row right before the model name, as in Cursor and Codex: 16 across with a 2 line (both follow the interface size), in a 34 × 44 control with the model menu's hover fill. It shows the more-used of the five-hour and weekly windows (Fable is a row in the list but never drives the ring): a faint track, the fill coloured as above. The tooltip says «Лимиты Claude: осталось 77 %»; a click opens a 330-wide popover «Лимиты» with the rows and asks the hub for fresh numbers.
- **iPhone:** nothing in the chat. Settings → Claude has «Лимиты» with «осталось 77 %» (the smaller share left of the five-hour and weekly windows), which opens a page with the rows, as Claude's iPhone app keeps usage in Settings.
- **Limit reached:** under whatever Claude wrote before the limit, a card with an hourglass, the limit («Лимит на 5 часов исчерпан», «Недельный лимит исчерпан», «Лимит Fable исчерпан», «Лимит Claude исчерпан») and when Claude answers again («Claude снова ответит в 14:20», or «Лимит восстановится сам, попробуйте позже» when the time is unknown; for Fable, whose weekly window can run out mid-answer while the hub hands the chat to Opus, «Fable вернётся в 14:20, а пока отвечает Opus» or «Пока вместо Fable отвечает Opus»): a rounded box on the subtle card fill of the question cards, no red triangle and no «Ответ не получился». A tap opens the limits: on the iPhone the «Лимиты» page in a sheet, on the Mac the ring's popover.
- **Not taken:** Claude's «Reset for free» offer and its plan upsell; nothing is shown when the hub has no limit data.
