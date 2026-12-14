import argparse
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "docs" / "design-mapping.md"


class Rx(str):
    pass


def rx(pattern):
    return Rx(pattern)


class Loc:
    def __init__(self, side, path, pattern, n=None, after=(), before=None):
        self.side = side
        self.path = path
        self.pattern = pattern
        self.n = n
        self.after = (after,) if isinstance(after, str) else tuple(after)
        self.before = before


def C(path, pattern, n=None, after=(), before=None):
    return Loc("conduit", path, pattern, n, after, before)


def S(path, pattern, n=None, after=(), before=None):
    return Loc("akai", path, pattern, n, after, before)


ROWS = []
SECTION = [""]


def section(name):
    SECTION[0] = name


def row(element, conduit, conduit_value, akai, akai_value, note=""):
    ROWS.append((SECTION[0], element, conduit, conduit_value, akai, akai_value, note))


DEVIATION = "**Deviation.** "
FINDING = "**Differs.** "

REG = "packages/conduit_theme/lib/src/registry.dart"
GEN = "ios/ConduitTheme/Sources/ConduitTheme/Generated.swift"
EXT = "lib/shared/theme/theme_extensions.dart"
MCI = "lib/features/chat/widgets/modern_chat_input.dart"
CPB = "lib/features/chat/widgets/composer_prominent_button.dart"
CAB = "lib/shared/widgets/chat_action_button.dart"
GLASS = "lib/shared/utils/adaptive_glass.dart"
CP = "lib/features/chat/views/chat_page.dart"
FADE = "lib/shared/widgets/chrome_gradient_fade.dart"
HAP = "Akai/Services/HapticsService.swift"
STORE = "Akai/Stores/ConversationStore.swift"
TB = "lib/shared/widgets/adaptive_toolbar_components.dart"
CC = "lib/shared/widgets/conduit_components.dart"
SFS = "lib/shared/widgets/platform_ui/src/sf_symbols.dart"
UMB = "lib/features/chat/widgets/user_message_bubble.dart"
AMW = "lib/features/chat/widgets/assistant_message_widget.dart"
ADH = "lib/shared/widgets/assistant_detail_header.dart"
DBW = "lib/shared/widgets/markdown/renderer/details_block_widget.dart"
STF = "lib/features/chat/widgets/streaming_turn_footer.dart"
TSL = "lib/features/chat/widgets/thinking_status_label.dart"
MDS = "lib/shared/widgets/markdown/renderer/markdown_style.dart"
MDC = "lib/shared/widgets/markdown/markdown_config.dart"
BLK = "lib/shared/widgets/markdown/renderer/block_renderer.dart"
INL = "lib/shared/widgets/markdown/renderer/inline_renderer.dart"
TBL = "lib/shared/widgets/markdown/renderer/markdown_table_frame.dart"
CST = "lib/shared/widgets/markdown/renderer/code_syntax_theme.dart"
CT = "lib/features/navigation/widgets/conversation_tile.dart"
SSH = "lib/features/navigation/widgets/sidebar_section_header.dart"
SP = "lib/features/navigation/widgets/sidebar_page.dart"
SUP = "lib/features/navigation/widgets/sidebar_user_pill.dart"
SMA = "lib/features/navigation/widgets/sidebar_monogram_avatar.dart"
SIS = "lib/shared/widgets/sidebar_ios26_scaffold.dart"
CD = "lib/features/navigation/widgets/chats_drawer.dart"
FTG = "lib/features/navigation/widgets/folder_tree_guides.dart"
FTC = "packages/conduit_core/lib/utils/folder_tree_guides.dart"
FIC = "lib/features/navigation/widgets/folder_icon.dart"
RST = "lib/features/navigation/utils/recency_stamp_label.dart"
RS = "packages/conduit_core/lib/utils/recency_sections.dart"
SL = "packages/conduit_core/lib/features/navigation/sidebar_layout.dart"
DSN = "packages/conduit_core/lib/features/navigation/providers/drawer_section_notifiers.dart"
CLD = "packages/conduit_markdown/lib/src/code_language.dart"
RDL = "lib/features/navigation/widgets/responsive_drawer_layout.dart"
DSP = "lib/features/navigation/widgets/drawer_shell_page.dart"
SETS = "packages/conduit_core/lib/services/settings_service.dart"
CPS = "lib/shared/widgets/composer_prompt_surface.dart"
HAC = "lib/features/hermes/widgets/hermes_approval_card.dart"
EA = "lib/features/chat/widgets/enhanced_attachment.dart"
EIA = "lib/features/chat/widgets/enhanced_image_attachment.dart"
FAW = "lib/features/chat/widgets/file_attachment_widget.dart"
FSIV = "lib/features/chat/widgets/full_screen_image_viewer.dart"
SHD = "lib/shared/widgets/sheet_handle.dart"
TS = "lib/shared/widgets/themed_sheets.dart"
ATH = "lib/shared/theme/app_theme.dart"
GS = "lib/shared/widgets/utility/utility_grouped_surfaces.dart"
UR = "lib/shared/widgets/utility/utility_rows.dart"
PS = "lib/shared/widgets/utility/utility_page_scaffold.dart"
SPV = "lib/features/settings/views/settings_page_view.dart"
SR = "lib/features/settings/views/settings_rows.dart"
SPS = "lib/features/profile/widgets/settings_page_scaffold.dart"
DC = "lib/features/direct_connections/views/direct_connections_page.dart"
CMW = "lib/shared/widgets/markdown/renderer/conduit_markdown_widget.dart"
EN = "lib/l10n/app_en.arb"
RU = "lib/l10n/app_ru.arb"

APP = "Akai/Application/AkaiApp.swift"
PAL = "Akai/UI/Shared/Theme/Palette.swift"
GLOW = "Akai/UI/Shared/Theme/Glow.swift"
ZON = "Akai/UI/Shared/Theme/Zones.swift"
GRP = "Akai/UI/Shared/Theme/Grouped.swift"
SCALE = "Akai/UI/Shared/Components/TextScale.swift"
COMP = "Akai/UI/Shared/Chat/Components/ComposerView.swift"
MSV = "Akai/UI/Shared/Chat/Components/ModelSelectorView.swift"
CMV = "Akai/UI/Shared/Chat/Components/ChatMessages/ChatMessageView.swift"
MDK = "Akai/UI/Shared/Chat/Components/ChatMessages/MarkdownColours.swift"
CBV = "Akai/UI/Shared/Chat/Components/ChatMessages/CodeBlockView.swift"
CL = "Akai/UI/Shared/Chat/Components/ChatMessages/CodeLanguage.swift"
ECV = "Akai/UI/Shared/Chat/Components/EmptyConversaitonView.swift"
START = "Akai/UI/Shared/Chat/Components/StartScreen.swift"
MLV = "Akai/UI/Shared/Chat/Components/MessageListVIew.swift"
OMV = "Akai/UI/Shared/Chat/Components/OptionsMenuView.swift"
REC = "Akai/UI/Shared/Chat/Components/Recorder/RecordingView.swift"
SPR = "Akai/UI/Shared/Chat/Components/Recorder/SpeechRecogniser.swift"
IOS = "Akai/UI/iOS/ChatView_iOS.swift"
MAC = "Akai/UI/macOS/Chat/ChatView_macOS.swift"
MIN = "Akai/UI/macOS/Chat/Components/InputFields_macOS.swift"
SBV = "Akai/UI/Shared/Sidebar/SidebarView.swift"
CHL = "Akai/UI/Shared/Sidebar/Components/ConversationHistoryListView.swift"
SBM = "Akai/UI/Shared/Sidebar/Components/SideBarMenuView.swift"
CHAT = "Akai/UI/Shared/Chat/Chat.swift"
UAV = "Akai/UI/Shared/Chat/Components/UnreachableAPIView.swift"
FC = "Akai/UI/Shared/FileViewer/FileCard.swift"
FK = "Akai/UI/Shared/FileViewer/FileKind.swift"
FVV = "Akai/UI/Shared/FileViewer/FileViewerView.swift"
FVH = "Akai/UI/Shared/FileViewer/FileViewerHost.swift"
FVP = "Akai/UI/Shared/FileViewer/FileViewerPlatform.swift"
FVT = "Akai/UI/Shared/FileViewer/FileViewerPanes.swift"
MAV = "Akai/UI/Shared/Chat/Components/ChatMessages/MessageAttachmentsView.swift"
CLK = "Akai/UI/Shared/Settings/Connections/ConnectionsLook.swift"
CROW = "Akai/UI/Shared/Settings/Connections/ConnectionRow.swift"
CVW = "Akai/UI/Shared/Settings/Connections/ConnectionsView.swift"
SRV = "Akai/UI/Shared/Chat/Components/ChatMessages/StreamingReveal.swift"
SFD = "Akai/UI/Shared/Chat/Components/ChatMessages/StreamingFade.swift"
XC = "Akai/Localizable.xcstrings"
BWV = "Akai/UI/Shared/Chat/Components/BackgroundWorkView.swift"

LIGHT = "const ThemeVariant _conduitLight = ThemeVariant("
DARK = "const ThemeVariant _conduitDark = ThemeVariant("
END = rx(r"^\);")
APPLE = "static const _AppTypographyScale _appleScale = _AppTypographyScale("


def reg(role, value, dark=False):
    return C(REG, f"  {role}: 0x{value},", after=DARK if dark else LIGHT, before=END)


def gen(token, value, dark=False):
    return C(GEN, f".{token}: 0x{value},", after=("id: .conduit,", "darkTokens: [" if dark else "lightTokens: ["), before="]")


def apple(style, size):
    return C(EXT, f"fontSize: {size},", n=1, after=(APPLE, f"{style}: TextStyle("))


def xc(key, value):
    return S(XC, f'"value": "{value}"', n=1, after=f'"{key}": {{')


def palette_pair(element, light, dark, conduit_light, conduit_dark, swift, swift_light, swift_dark, note="", extra=(), dark_note=None):
    row(f"{element} · light", [light, *extra], conduit_light, S(PAL, swift), swift_light, note)
    row(f"{element} · dark", [dark, *extra], conduit_dark, S(PAL, swift), swift_dark, note if dark_note is None else dark_note)


GREY_CHAT = "Raised with the grey dark chat surface (see `background`): halfway between "


def mac_rule():
    section("Mac rule")
    row("Default text scale", None, "— (phone/tablet only)",
        S(SCALE, "isMac ? 1.15 : 1.0"), "1.15 on Mac, 1.0 on iOS",
        "AK.AI's Mac app uses Conduit's tablet layout.")
    row("`Metrics.type(x)`", None, "—",
        S(PAL, "size / CGFloat(TextScale.platformDefault)"), "x / 1.15 on Mac, x on iOS",
        "Fonts and control sizes; the Mac renders x pt at the default scale. Paddings and radii are raw points on both.")
    row("`Metrics.sidebar(x)`", None, "—",
        S(PAL, "type(size) * (TextScale.isMac ? 14 / 17 : 1)"), "type(x) × 14/17 on Mac, type(x) on iOS",
        DEVIATION + "Ilya: smaller sidebar text on the Mac: a 17 pt chat title is drawn at 14 pt. Sidebar fonts and glyph boxes use it; row heights and buttons keep `Metrics.control`.")
    row("Scaled frames", None, "—",
        S(SCALE, "content.frame(width: width.map { ($0 * scale).rounded() }, height: height.map { ($0 * scale).rounded() })"),
        "frame × text scale, rounded", "`scaledFrame(Metrics.type(x))` is x pt at the default scale.")
    row("Font size rounding", None, "fractional sizes drawn as given (15.5, 16.5)",
        S(SCALE, "content.font(.system(size: (size * scale * 2).rounded() / 2, weight: weight, design: design))"),
        "point size × scale, rounded to a half point",
        "15.5 and 16.5 render as given (see the assistant action glyphs).")


def palette():
    section("Palette")
    palette_pair("`background` ← `surfaceBackground`",
                 reg("background", "FFFFFFFF"), reg("background", "FF000000", True), "0xFFFFFFFF", "0xFF000000",
                 "static let background = dynamic(0xF8FAFC, 0x0D1119)", "0xF8FAFC", "0x0D1119",
                 DEVIATION + "Ilya: cool light and navy dark surfaces taken from the logo's ink; the chat area and the composer.",
                 extra=(C(EXT, "Color get surfaceBackground => surfaces.background;"),))
    palette_pair("`container` ← `surfaceContainer`",
                 reg("card", "FFF4F4F4"), reg("card", "FF141414", True),
                 "lerp(background, card 0xFFF4F4F4, 0.5) = 0xFFFAFAFA", "lerp(background, card 0xFF141414, 0.5) = 0xFF0A0A0A",
                 "static let container = dynamic(0xF1F5F9, 0x161E2C)", "0xF1F5F9", "0x161E2C",
                 DEVIATION + "Ilya: cool light and navy dark palette, finished on every screen.",
                 extra=(C(EXT, "container: Color.lerp(variant.background, variant.card, 0.5)!,"),))
    palette_pair("`containerHighest` ← `surfaceContainerHighest`",
                 reg("card", "FFF4F4F4"), reg("card", "FF141414", True), "card 0xFFF4F4F4", "card 0xFF141414",
                 "static let containerHighest = dynamic(0xE8EEF5, 0x202B3C)", "0xE8EEF5", "0x202B3C",
                 DEVIATION + "Ilya: the raised surface: the user bubble, file cards and attachment badges.",
                 extra=(C(EXT, "containerHighest: variant.card,"),))
    palette_pair("`sidebar` ← `surfaceBackground`",
                 reg("background", "FFFFFFFF"), reg("background", "FF000000", True), "0xFFFFFFFF", "0xFF000000",
                 "static let sidebar = dynamic(0xEEF2F7, 0x141C29)", "0xEEF2F7", "0x141C29",
                 DEVIATION + "Ilya: cool light and navy dark surfaces; the sidebar and the Mac file panel sit a shade off the chat.",
                 extra=(C(SP, "final surface = theme.surfaceBackground;"),))
    palette_pair("`userBubble` ← `chatBubbleUser`",
                 gen("neutralTone20", "FFF4F4F4"), gen("neutralTone40", "FF1A1A1A", True),
                 "neutralTone20 0xFFF4F4F4", "neutralTone40 0xFF1A1A1A",
                 "static let userBubble = containerHighest", "= `containerHighest` 0xE8EEF5", "= `containerHighest` 0x202B3C",
                 DEVIATION + "Ilya: the bubble shares the raised surface.",
                 extra=(C(EXT, "isDark ? tokens.neutralTone40 : tokens.neutralTone20;", n=1, after="Color get chatBubbleUser =>"),))
    palette_pair("`control` ← palette `accent`",
                 reg("accent", "FFECECEC"), reg("accent", "FF232323", True), "0xFFECECEC", "0xFF232323",
                 "static let control = dynamic(0xE2E8F0, 0x263246)", "0xE2E8F0", "0x263246", DEVIATION + "Ilya: cool light and navy dark palette, finished on every screen.")
    palette_pair("`border` ← `border` / `cardBorder`",
                 reg("border", "FFE5E5E5"), reg("border", "FF1E1E1E", True), "0xFFE5E5E5", "0xFF1E1E1E",
                 "static let border = dynamic(0xD9E0EA, 0x2C3749)", "0xD9E0EA", "0x2C3749",
                 DEVIATION + "Ilya: cool light and navy dark palette, finished on every screen.",
                 extra=(C(EXT, "Color get cardBorder => surfaces.border;"),))
    palette_pair("`divider` ← `dividerColor`",
                 gen("neutralTone20", "FFF4F4F4"), gen("neutralTone40", "FF1A1A1A", True),
                 "neutralTone20 0xFFF4F4F4", "neutralTone40 0xFF1A1A1A",
                 "static let divider = dynamic(0xE6EBF2, 0x1F2838)", "0xE6EBF2", "0x1F2838",
                 DEVIATION + "Ilya: cool light and navy dark palette, finished on every screen.",
                 extra=(C(EXT, "isDark ? tokens.neutralTone40 : tokens.neutralTone20;", n=1, after="Color get dividerColor =>"),))
    grouped = C(EXT, "final (darker, lighter) = page.computeLuminance() <= card.computeLuminance()")
    palette_pair("`groupedBackground` ← `groupedBackground`",
                 reg("card", "FFF4F4F4"), reg("background", "FF000000", True), "the darker of page and card: card 0xFFF4F4F4", "background 0xFF000000",
                 "static let groupedBackground = dynamic(0xEEF2F7, 0x111826)", "0xEEF2F7", "0x111826",
                 DEVIATION + "Ilya's cool light and navy dark palette, carried into Settings and every sheet (`groupedSurface()`, `groupedSheet()`).",
                 extra=(C(EXT, "Color get groupedBackground => _groupedColors.$1;"), grouped, S(GRP, ".background(Palette.groupedBackground.ignoresSafeArea())")))
    palette_pair("`groupedRow` ← `groupedSurface`",
                 reg("background", "FFFFFFFF"), reg("card", "FF141414", True), "the lighter: background 0xFFFFFFFF", "card 0xFF141414",
                 "static let groupedRow = dynamic(0xFFFFFF, 0x1B2434)", "0xFFFFFF", "0x1B2434",
                 DEVIATION + "Ilya's cool light and navy dark palette: rows and cards of Settings and sheets (`groupedRow()`).",
                 extra=(C(EXT, "Color get groupedSurface => _groupedColors.$2;"), grouped, S(GRP, "listRowBackground(Palette.groupedRow)")))
    palette_pair("`text` ← `textPrimary`",
                 gen("neutralOnSurface", "FF000000"), gen("neutralOnSurface", "FFECECEC", True),
                 "neutralOnSurface 0xFF000000", "neutralOnSurface 0xFFECECEC",
                 "static let text = dynamic(0x000000, 0xECECEC)", "0x000000", "0xECECEC",
                 extra=(C(EXT, "Color get textPrimary => tokens.neutralOnSurface;"),))
    palette_pair("`secondaryText` ← `textSecondary`",
                 gen("textSecondaryTone", "FF6E6E73"), gen("textSecondaryTone", "FF98989F", True), "0xFF6E6E73", "0xFF98989F",
                 "static let secondaryText = dynamic(0x6E6E73, 0x98989F)", "0x6E6E73", "0x98989F",
                 extra=(C(EXT, "Color get textSecondary => tokens.textSecondaryTone;"),))
    palette_pair("`tertiaryText` ← `textTertiary`",
                 gen("textTertiaryTone", "FF929295"), gen("textTertiaryTone", "FF636367", True), "0xFF929295", "0xFF636367",
                 "static let tertiaryText = dynamic(0x929295, 0x636367)", "0x929295", "0x636367",
                 extra=(C(EXT, "Color get textTertiary => tokens.textTertiaryTone;"),))
    palette_pair("`sectionHeader` ← `sidebarSectionHeaderColor`",
                 gen("textSecondaryTone", "FF6E6E73"), gen("textSecondaryTone", "FF98989F", True),
                 "textSecondary 0xFF6E6E73", "lerp(textSecondary 0xFF98989F → page 0xFF000000, 0.15) = 0xFF818187",
                 "static let sectionHeader = dynamic(0x6E6E73, 0x818187)", "0x6E6E73", "0x818187",
                 "0x98 × 0.85 = 0x81, 0x9F × 0.85 = 0x87; it already clears Conduit's 4.5:1 floor, so `withMinContrast` keeps it.",
                 extra=(C(SSH, "if (!theme.isDark) return theme.textSecondary;"),
                        C(SSH, "Color.lerp(theme.textSecondary, page, _kDarkSectionHeaderQuieting)!,"),
                        C(SSH, "const double _kDarkSectionHeaderQuieting = 0.15;")))
    palette_pair("`primary`",
                 reg("primary", "FF000000"), reg("primary", "FFECECEC", True), "0xFF000000", "0xFFECECEC",
                 "static let primary = dynamic(0x000000, 0xECECEC)", "0x000000", "0xECECEC",
                 extra=(C(EXT, "Color get buttonPrimary => variant.primary;"),))
    palette_pair("`onPrimary` ← `primaryForeground` / `buttonPrimaryText`",
                 reg("primaryForeground", "FFFFFFFF"), reg("primaryForeground", "FF000000", True), "0xFFFFFFFF", "0xFF000000",
                 "static let onPrimary = dynamic(0xFFFFFF, 0x000000)", "0xFFFFFF", "0x000000",
                 "`buttonPrimaryText` is the neutral that contrasts more with `primary`, which is this colour in both modes.",
                 extra=(C(EXT, "Color get buttonPrimaryText => _onSurfaceColor(variant.primary);"),))
    row("`accent` (AK.AI alias)", [reg("primary", "FF000000"), reg("primary", "FFECECEC", True)], "primary 0xFF000000 / 0xFFECECEC",
        S(PAL, "static let accent = primary"), "= `primary`",
        "AK.AI's tint alias. Conduit's own `accent` role (0xFFECECEC / 0xFF232323) is AK.AI's `control`.")
    row("`accentText` (AK.AI alias)", [reg("primaryForeground", "FFFFFFFF"), reg("primaryForeground", "FF000000", True)],
        "primaryForeground 0xFFFFFFFF / 0xFF000000", S(PAL, "static let accentText = onPrimary"), "= `onPrimary`", "AK.AI alias.")
    palette_pair("`success`",
                 gen("statusSuccess60", "FF10A37F"), gen("statusSuccess60", "FF10A37F", True), "0xFF10A37F", "0xFF10A37F",
                 "static let success = dynamic(0x10A37F, 0x10A37F)", "0x10A37F", "0x10A37F",
                 extra=(C(EXT, "Color get success => statusPalette.success.base;"),))
    palette_pair("`warning`",
                 gen("statusWarning60", "FFF59E0B"), gen("statusWarning60", "FFF59E0B", True), "0xFFF59E0B", "0xFFF59E0B",
                 "static let warning = dynamic(0xF59E0B, 0xF59E0B)", "0xF59E0B", "0xF59E0B",
                 extra=(C(EXT, "Color get warning => statusPalette.warning.base;"),))
    palette_pair("`danger` ← `error`",
                 gen("statusError60", "FFE21313"), gen("statusError60", "FFEF4444", True),
                 "statusError60 0xFFE21313", "statusError60 0xFFEF4444",
                 "static let danger = dynamic(0xE21313, 0xEF4444)", "0xE21313", "0xEF4444",
                 "Light is Conduit's `legibleDestructive`: palette `destructive` 0xFFEF4444 darkened to 4.5:1 on white.",
                 extra=(C(EXT, "Color get error => statusPalette.destructive.base;"),))
    row("`ink(light, dark)` base", [gen("neutralOnSurface", "FF000000"), gen("neutralOnSurface", "FFECECEC", True)],
        "textPrimary 0xFF000000 / 0xFFECECEC",
        S(PAL, "dynamic(0x000000, 0xECECEC, lightAlpha: light, darkAlpha: dark)"), "0x000000 / 0xECECEC at the given alphas",
        "Every “a% / b%” value is textPrimary at that alpha: `textPrimary.withValues(alpha:)` in Conduit, `ink` in AK.AI.")
    row("`selection` (sidebar row selected)", C(CT, ": (theme.isDark ? 0.13 : 0.08);"), "8% / 13%",
        S(PAL, "static let selection = ink(0.08, 0.13)"), "8% / 13%",
        "Conduit blends it over `surfaceBackground`; AK.AI draws it translucent on the same background, which gives the same colour.")
    row("`pressed` (sidebar row pressed)", C(CT, "? (theme.isDark ? 0.19 : 0.13)"), "13% / 19%",
        S(PAL, "static let pressed = ink(0.13, 0.19)"), "13% / 19%")
    row("`inlineCode` (inline code chip)", C(MDS, "alpha: dark ? 0.14 : 0.07,"), "7% / 14%",
        S(PAL, "static let inlineCode = ink(0.07, 0.14)"), "7% / 14%")
    row("`codeBackground` (code block fill)", C(MDC, "final codeBackground = ink.withValues(alpha: isDark ? 0.09 : 0.04);"), "4% / 9%",
        S(PAL, "static let codeBackground = ink(0.04, 0.09)"), "4% / 9%",
        "Conduit's code card overrides the `codeBackground` token (0xFFF4F4F4 / 0xFF1A1A1A) with this tint.")
    row("`monogramTop` · light", C(SMA, "top: Color(0xFF737378),"), "0xFF737378",
        S(PAL, "static let monogramTop = dynamic(0x737378, 0x6A6A6F)"), "0x737378")
    row("`monogramTop` · dark", C(SMA, "top: Color(0xFF6A6A6F),"), "0xFF6A6A6F",
        S(PAL, "static let monogramTop = dynamic(0x737378, 0x6A6A6F)"), "0x6A6A6F")
    row("`monogramBottom` · light", C(SMA, "bottom: Color(0xFF5A5A5F),"), "0xFF5A5A5F",
        S(PAL, "static let monogramBottom = dynamic(0x5A5A5F, 0x4E4E53)"), "0x5A5A5F")
    row("`monogramBottom` · dark", C(SMA, "bottom: Color(0xFF4E4E53),"), "0xFF4E4E53",
        S(PAL, "static let monogramBottom = dynamic(0x5A5A5F, 0x4E4E53)"), "0x4E4E53")


def metrics():
    section("Metrics")
    body17 = [apple("bodyLargeStyle", 17), C(EXT, "static TextStyle get chatMessageStyle => bodyLargeStyle;")]
    row("`messageSize`", body17, "bodyLarge 17", S(PAL, "static let messageSize = type(17)"), "type(17)")
    row("`userMessageSize`", [C(UMB, "style: AppTypography.chatMessageStyle.copyWith("), *body17], "chatMessageStyle 17",
        S(PAL, "static let userMessageSize = type(17)"), "type(17)")
    row("`composerSize`", [C(MCI, "AppTypography.chatMessageStyle.copyWith(", n=1, after="TextStyle _composerInputTextStyle(bool isRecording) =>"), *body17],
        "chatMessageStyle 17", S(PAL, "static let composerSize = type(17)"), "type(17)")
    row("`control`", [C(MCI, "static const double _composerControlSize = TouchTarget.minimum;"), C(EXT, "static const double minimum = 44.0;")],
        "TouchTarget.minimum 44", S(PAL, "static let control = type(44)"), "type(44)")
    row("`column`", None, "—", S(PAL, "static let column: CGFloat = 740"), "740",
        DEVIATION + "The 740 message column is AK.AI's own; Conduit's reply runs to the bubbles' trailing margin.")


def chrome():
    section("ChromeSurface, ComposerShape, ChromeFade")
    shadow = ("final isLight = Theme.of(context).brightness == Brightness.light;",)
    row("Glass (iOS 26 / macOS 26)", [C(MCI, "if (conduitSupportsNativeGlass() && _isRouteVisible) {"), C(GLASS, "return effectiveIosVersion >= 26;")],
        "native glass backdrop from iOS 26",
        [S(PAL, "if #available(iOS 26, macOS 26, *) {"), S(PAL, "content.glassEffect(.regular, in: shape)")], "`.glassEffect(.regular, in: shape)`")
    row("Fallback fill", [C(MCI, ": theme.surfaceContainerHighest,", n=1, after="? recordingSurfaceColor"),
                          C(CC, "color: theme.surfaceContainerHighest,", n=1, after="class FloatingAppBarPill extends StatelessWidget {")],
        "surfaceContainerHighest", S(PAL, ".background(shape.fill(Palette.containerHighest))"), "`containerHighest`",
        "Composer shell and toolbar pills alike.")
    row("Fallback border", [C(MCI, "width: isRecording ? BorderWidth.thin * 1.5 : BorderWidth.thin,"),
                            C(CC, "border: Border.all(color: theme.cardBorder, width: BorderWidth.thin),", n=1, after="class FloatingAppBarPill extends StatelessWidget {"),
                            C(EXT, "static const double thin = 0.5;")],
        "cardBorder, 0.5", S(PAL, ".overlay(shape.stroke(Palette.border, lineWidth: 0.5))"), "`border`, 0.5")
    row("Shadows: light mode, composer only", [C(MCI, shadow[0]), C(MCI, "if (!isLight || !_isRouteVisible) return child;")], "light only, on the composer shell",
        [S(PAL, "if shadow && colorScheme == .light {"), S(PAL, "func chromeSurface(_ shape: some Shape, shadow: Bool = false) -> some View {"), S(COMP, ".paperSurface(ComposerShape())"),
         S(ZON, "shadow(color: Palette.paperShadow, radius: Zones.shadowRadius, x: 0, y: Zones.shadowY)"), S(ZON, "static let paperShadow = dynamic(0x000000, 0x000000, lightAlpha: 0.12, darkAlpha: 0.5)")],
        "`chromeSurface` keeps the light-only shadow pair below; the composer shell is a paper sheet with one paper shadow in both modes: black 12% / 50%, radius 8, y 3",
        DEVIATION + "Ilya: the composer, the sidebar, the user bubble and the Mac file panel are paper sheets with the same soft shadow. "
        "Toolbar pills (`buildConduitAdaptiveToolbarPillSurface`, `FloatingAppBarPill`) have none in either app.")
    row("Shadow 1 colour", C(MCI, "color: Color(0x18000000),", n=1, after=shadow), "0x18000000 (24/255 black)",
        S(PAL, ".fill(Color(white: 0, opacity: 24.0 / 255))"), "black, 24/255")
    row("Shadow 1 blur", C(MCI, "blurRadius: 16,", n=1, after=shadow), "blurRadius 16",
        S(PAL, ".blur(radius: 8)"), "blur radius 8", DEVIATION + "Flutter blurRadius → SwiftUI blur radius / 2.")
    row("Shadow 1 spread", C(MCI, "spreadRadius: -2,", n=1, after=shadow), "−2",
        S(PAL, ".padding(2)"), "shape inset 2", DEVIATION + "The −2 spread is approximated with a 2 pt inset.")
    row("Shadow 1 offset", C(MCI, "offset: Offset(0, 4),", n=1, after=shadow), "(0, 4)", S(PAL, ".offset(y: 4)"), "y 4")
    row("Shadow 2 colour", C(MCI, "color: Color(0x0A000000),", n=1, after=shadow), "0x0A000000 (10/255 black)",
        S(PAL, ".fill(Color(white: 0, opacity: 10.0 / 255))"), "black, 10/255")
    row("Shadow 2 blur, spread", [C(MCI, "blurRadius: 4,", n=1, after=shadow), C(MCI, "spreadRadius: 0,", n=1, after=shadow)], "blurRadius 4, spread 0",
        S(PAL, ".blur(radius: 2)"), "blur radius 2, no inset", DEVIATION + "Flutter blurRadius → SwiftUI blur radius / 2.")
    row("Shadow 2 offset", C(MCI, "offset: Offset(0, 1),", n=1, after=shadow), "(0, 1)", S(PAL, ".offset(y: 1)"), "y 1")
    row("`ComposerShape` radius", [C(MCI, "const double compactRadius = AppBorderRadius.round;"), C(MCI, "const double expandedRadius = _composerRadius;"),
                                   C(MCI, "static const double _composerRadius = AppBorderRadius.xl;"), C(EXT, "static const double xl = 24.0;")],
        "compact: full pill (22 at 44); expanded: 24",
        S(PAL, "RoundedRectangle(cornerRadius: min(24, rect.height / 2), style: .continuous).path(in: rect)"), "min(24, height / 2)",
        DEVIATION + "min(24, height/2) equals Conduit's pill at 44 pt and 24 when expanded.")
    row("`ChromeFade` colour", C(FADE, "final baseColor = backgroundColor ?? context.conduitTheme.surfaceBackground;"), "surfaceBackground",
        S(PAL, "Palette.background.opacity($0)"), "`background`")
    top = [C(FADE, f"baseColor.withValues(alpha: {a}),", n=1) for a in ("0.92", "0.72", "0.28", "0.0")]
    bottom = [C(FADE, f"baseColor.withValues(alpha: {a}),", n=2) for a in ("0.0", "0.28", "0.72", "0.92")]
    alphas = S(PAL, "let alphas: [Double] = edge == .top ? [0.92, 0.72, 0.28, 0] : [0, 0.28, 0.72, 0.92]")
    row("`ChromeFade` top alphas", top, "0.92, 0.72, 0.28, 0", alphas, "0.92, 0.72, 0.28, 0")
    row("`ChromeFade` bottom alphas", bottom, "0, 0.28, 0.72, 0.92", alphas, "0, 0.28, 0.72, 0.92")
    row("`ChromeFade` stops", C(FADE, "stops: const [0.0, 0.3, 0.65, 1.0],"), "0, 0.3, 0.65, 1",
        S(PAL, "let steps = Array(zip(alphas, [0, 0.3, 0.65, 1]))"), "0, 0.3, 0.65, 1")
    row("`ChromeFade` ignores touches", C(FADE, "return IgnorePointer("), "IgnorePointer",
        S(PAL, ".allowsHitTesting(false)", n=1, after="struct ChromeFade: View {"), "no hit testing")
    row("Top fade height", C(FADE, "const double kConduitChromeFadeHeight = 30.0;"), "30 below the bar",
        S(IOS, ".padding(.bottom, -30)"), "30 below the header")
    row("Bottom fade height", C(CP, "fadeHeight: Spacing.md,"), "Spacing.md 16",
        [S(IOS, ".padding(.top, -16)"), S(MAC, ".padding(.top, -16)")], "16 above the composer stack")
    row("Spacer above the composer", C(CP, "const SizedBox(height: Spacing.xl),"), "Spacing.xl 32",
        [S(IOS, ".padding(.top, 32)"), S(MAC, ".padding(.top, 32)")], "32")
    row("Answer glow", None, "— (no glow)",
        [S(IOS, ".thinkingGlow(conversationState == .loading)"), S(MAC, ".thinkingGlow(conversationStore.conversationState == .loading)"),
         S(GLOW, "let hex: UInt32 = dark ? 0xC4669C : 0x88355E"), S(GLOW, "let alpha: CGFloat = dark ? 0.65 : 0.5"), S(GLOW, "static let lap: CFTimeInterval = 3"),
         S(GLOW, "static let reach: CGFloat = 30"), S(GLOW, "static let frameRate = CAFrameRateRange(minimum: 10, maximum: 20, preferred: 20)"), S(GLOW, "travel.preferredFrameRateRange = Glow.frameRate")],
        "while an answer runs, a light in 0x88355E 50% / 0xC4669C 65% runs clockwise round the window edges every 3 s over everything, fading 30 in from the edge, with an 8% band "
        "along every edge; one overlay of eight layers moved by Core Animation at up to 20 fps, so SwiftUI redraws nothing per frame; it fades in and out over 0.6 s and stands still at the top under Reduce Motion",
        DEVIATION + "Ilya: the window glows while Claude answers, like Siri's edge light.")


def composer():
    section("Composer")
    compact = "key: const ValueKey('compact-composer-content'),"
    expanded = "key: const ValueKey('composer-expanded-input'),"
    mic = "Widget _buildInlineMicAction(bool voiceAvailable, {double? size}) {"
    composer_line = rx(r"^\s*composer$")
    row("Shell surface", C(MCI, "if (conduitSupportsNativeGlass() && _isRouteVisible) {"), "glass, or the fallback shell",
        [S(COMP, ".paperSurface(ComposerShape())"), S(ZON, ".background(shape.fill(Palette.background).paperShadow())", n=1, after="struct PaperSurface: ViewModifier {")],
        "`paperSurface(ComposerShape())`: `background` fill, `border` 0.5, paper shadow", DEVIATION + "Ilya: the composer is a sheet on the chat's own colour, not glass.")
    row("Inner horizontal inset", C(MCI, "static const double _composerHorizontalInset = Spacing.sm;"), "Spacing.sm 8",
        S(COMP, ".padding(.horizontal, 8)", n=1), "8")
    row("Control size", C(MCI, "static const double _composerControlSize = TouchTarget.minimum;"), "44",
        S(COMP, ".scaledFrame(width: Metrics.control, height: Metrics.control)", n=1, after="struct ComposerIcon: View {"), "`Metrics.control` = type(44)")
    row("Gap between controls", C(MCI, "const SizedBox(width: Spacing.xs),", n=2, after=compact), "Spacing.xs 4",
        [S(COMP, "Spacer(minLength: 4)"), S(COMP, "HStack(spacing: 0) {")], "at least 4 between the plus and the model picker; none between the model picker, mic and send")
    row("Text size", [C(MCI, "AppTypography.chatMessageStyle.copyWith(", n=1, after="TextStyle _composerInputTextStyle(bool isRecording) =>"), apple("bodyLargeStyle", 17)],
        "chatMessageStyle 17, w400", [S(IOS, ".appFont(size: Metrics.composerSize)"), S(MIN, ".appFont(size: Metrics.composerSize)")], "`Metrics.composerSize` = type(17)")
    row("Unfocused text alpha", C(MCI, "textLabel.withValues(alpha: 0.88),"), "0.88, 1 when focused",
        [S(IOS, ".foregroundStyle(Palette.text.opacity(isFocusedInput ? 1 : 0.88))"), S(MIN, ".foregroundStyle(Palette.text.opacity(isFocusedInput ? 1 : 0.88))")],
        "0.88, 1 when focused", "Conduit also goes to 1 while the field has text or is recording.")
    row("Placeholder text", [C(MCI, "AppLocalizations.of(context)!.messageHintText;"), C(EN, '"messageHintText": "Ask Conduit",'), C(RU, '"messageHintText": "Спросите Conduit",')],
        "messageHintText “Ask Conduit” / «Спросите Conduit»", [S(COMP, 'Text("Ask AK.AI")'), xc("Ask AK.AI", "Спросите AK.AI")], "“Ask AK.AI” / «Спросите AK.AI»",
        "Same wording with the product name.")
    row("Placeholder colour", [C(MCI, "final Color placeholderColor = context.conduitTheme.textSecondary"), C(MCI, ".withValues(alpha: 0.5);")],
        "textSecondary 50%", S(COMP, ".foregroundStyle(Palette.secondaryText.opacity(0.5))", n=1), "`secondaryText` 50%")
    row("Layout", [C(MCI, "final isMultiline = lineCount > 1;"), C(MCI, "!_isMultiline &&")], "one compact row (plus, field, mic, send) until the text needs a second line, then the field above the controls",
        [S(COMP, "VStack(alignment: .leading, spacing: 6) {"), S(COMP, "HStack(spacing: 0) {")],
        "always two rows: the field on top, the controls row under it (plus; model picker, mic, send), also while empty",
        DEVIATION + "Andrei: the field on top and a controls row under it at every length, like Claude's composer (docs/claude-reference.md).")
    row("Field position", [C(MCI, "padding: const EdgeInsets.fromLTRB(", n=1, after=expanded), C(MCI, "horizontal: Spacing.sm,", n=1, after=expanded),
                           C(MCI, "vertical: Spacing.xs,", n=1, after=expanded)],
        "expanded: field padding 8 on all sides, text padding 8 h / 4 v: text 12 from the top, 16 from the shell edge",
        S(COMP, ".padding(EdgeInsets(top: 14, leading: 8, bottom: 0, trailing: 8))"), "8 inside the 8 inset (16 from the shell edge), 14 from the top",
        DEVIATION + "14 from the top, as in Claude's composer.")
    row("Controls row", [C(MCI, "padding: const EdgeInsets.fromLTRB(", n=1, after=expanded), C(MCI, "vertical: Spacing.xs,", n=1, after=expanded)],
        "expanded: 12 between the text and the control row, controls flush with the shell's bottom inset",
        [S(COMP, "VStack(alignment: .leading, spacing: 6) {"), S(COMP, ".padding(.bottom, 4)")],
        "6 below the field, 4 above the shell's bottom edge, inside the 8 side inset",
        DEVIATION + "The 4 bottom inset puts the send disc 10 from the shell edge, as in Claude's composer.")
    row("Mic and send", [C(MCI, "alignment: AlignmentDirectional.centerEnd,", n=1, after=mic), C(MCI, "static const double _composerTrailingAccessoryInset ="),
                         C(MCI, "showMic: !_isRecording && !_hasText && voiceAvailable && !isGenerating,")],
        "mic glyph right-aligned in its 44 box with a 6 pt end inset, no gap before the send disc; mic hidden while there is text, while dictating and during a reply",
        [S(COMP, ".frame(maxWidth: .infinity, alignment: trailingInset == nil ? .center : .trailing)"), S(REC, 'ComposerIcon(systemImage: "mic", trailingInset: 6)'),
         S(IOS, "showsMic: !isRecording,"), S(MIN, "showsMic: !isRecording,"), S(COMP, "if showsMic && conversationStore.conversationState != .loading {")],
        "mic glyph right-aligned in its 44 box with a 6 pt end inset, no gap before the send disc; mic hidden while dictating and during a reply, kept while there is text",
        DEVIATION + "The mic stays while typing, as in Claude's composer, so the model picker beside it does not jump.")
    row("Plus glyph and size", [C(MCI, "overflowIcon = isIOS ? CupertinoIcons.add : Icons.add;"), C(MCI, "const double _cupertinoComposerOverflowIconExtent = IconSize.large;"),
                                C(EXT, "static const double large = 24.0;", n=1, after="class IconSize {")],
        "CupertinoIcons.add, IconSize.large 24", [S(IOS, 'ComposerIcon(systemImage: "plus", color: Palette.text.opacity(0.7))'), S(COMP, ".appFont(size: Metrics.type(24))")],
        "`plus`, type(24)")
    row("Plus colour", [C(MCI, ": theme.textPrimary.withValues(alpha: Alpha.strong);"), C(EXT, "static const double strong = 0.7;")],
        "textPrimary 70%", [S(IOS, 'ComposerIcon(systemImage: "plus", color: Palette.text.opacity(0.7))'), S(MIN, 'ComposerIcon(systemImage: "plus", color: Palette.text.opacity(0.7))')],
        "`text` 70%")
    row("Mic glyph, size, colour", [C(MCI, "final iconSize = conduitScaledIconExtent(context, IconSize.large);", n=1, after=mic),
                                    C(MCI, "final secondary = context.conduitTheme.textSecondary;")],
        "CupertinoIcons.mic, 24, textSecondary", [S(REC, 'ComposerIcon(systemImage: "mic", trailingInset: 6)'), S(COMP, "var color: Color = Palette.secondaryText")],
        "`mic`, type(24), `secondaryText`")
    row("Dictation while recording", [C(MCI, "_buildDictationStopButton(size: _composerControlSize),", n=1, after=compact),
                                      C(MCI, "final background = theme.surfaceContainerHighest.withValues(alpha: 0.96);"),
                                      C(MCI, "final border = theme.cardBorder.withValues(alpha: 0.75);"), C(MCI, "final iconSize = conduitScaledIconExtent(context, IconSize.medium);")],
        "stop button replaces the plus at the leading edge: 44 circle, surfaceContainerHighest 96%, cardBorder 75% at 0.5, stop.fill 20 at textPrimary 70%",
        [S(IOS, "DictationLeading(speechRecognizer: speechRecognizer, isRecording: $isRecording.animation()) {"), S(MIN, "DictationLeading(speechRecognizer: speechRecognizer, isRecording: $isRecording.animation()) {"),
         S(REC, "DictationStopButton {"), S(REC, ".background(Circle().fill(Palette.containerHighest.opacity(0.96)))"),
         S(REC, ".overlay(Circle().strokeBorder(Palette.border.opacity(0.75), lineWidth: 0.5))"), S(REC, ".appFont(size: Metrics.type(20))")],
        "stop button replaces the plus: type(44) circle, `containerHighest` 96%, `border` 75% at 0.5, stop.fill type(20) at `text` 70%")
    row("Side margins", [C(MCI, "Spacing.screenPadding,", n=1, after="padding: EdgeInsets.fromLTRB("), C(EXT, "static const double screenPadding = 16.0;")],
        "Spacing.screenPadding 16", [S(IOS, ".padding(.horizontal, 16)", n=1, after=composer_line), S(MAC, ".padding(.horizontal, 16)", n=1, after=composer_line)], "16")
    row("Bottom gap (iOS)", [C(CP, ": const EdgeInsets.only(bottom: Spacing.sm),"), C(CP, "bottomPadding: 0,")],
        "SafeArea minimum 8: max(safe area, 8)", S(IOS, ".padding(.bottom, max(0, 8 - bottomInset))"), "safe area + max(0, 8 − safe area) = max(safe area, 8)")
    row("Attachments above the shell", C(CP, "if (hasAttachments) const SizedBox(height: Spacing.sm),"), "8 gap",
        S(COMP, "VStack(alignment: .leading, spacing: 8) {"), "8 gap")


def primary_disc():
    section("Primary disc")
    disc = "struct PrimaryDisc: View {"
    glyph = S(COMP, ".appFont(size: Metrics.type(16))", n=1, after=disc)
    row("Disc diameter", C(MCI, "static const double _composerPrimaryVisualSize = 32;"), "32 in a 44 target",
        [S(COMP, ".scaledFrame(width: Metrics.type(32), height: Metrics.type(32))"), S(COMP, ".scaledFrame(width: Metrics.control, height: Metrics.control)", n=1, after=disc)],
        "type(32) in type(44)")
    row("Glyph size", [C(MCI, "Platform.isIOS ? IconSize.small : IconSize.medium,"), C(EXT, "static const double small = 16.0;")], "IconSize.small 16",
        glyph, "type(16)")
    row("Glyph weight", C(CAB, "/// An SF Symbol drawn by UIKit at [pointSize], [symbolScale] and regular"), "regular",
        glyph, "regular")
    row("Enabled fill", [C(MCI, "final effectiveColor = color ?? theme.buttonPrimary;"), C(EXT, "Color get buttonPrimary => variant.primary;")], "buttonPrimary = primary",
        S(COMP, ".fill(Palette.primary)", n=1, after=disc), "`primary`")
    pill = "struct SendPill: View {"
    row("Send while Claude works", [C(MCI, "final bool showQueueAction ="), C(MCI, "label: l10n.queueDraftAction,"), C(MCI, "? theme.buttonPrimary.withValues(alpha: 0.10)"),
                                    C(MCI, "? theme.buttonPrimary.withValues(alpha: 0.4)"), C(MCI, "horizontal: dense ? Spacing.sm : Spacing.md,"), C(MCI, "fontWeight: isActive ? FontWeight.w600 : FontWeight.w500,"),
                                    C(EN, '"queueDraftAction": "Queue",'), C(RU, '"queueDraftAction": "В очередь",')],
        "with text typed during a reply: an active pill beside Stop, primary 10% fill, 40% border, 8 side inset, label 13 w600, “Queue” / «В очередь»",
        [S(COMP, "if canSend && !recording {"), S(COMP, "SendPill()"), S(COMP, ".background(Palette.primary.opacity(pressed ? 0.18 : 0.1), in: Capsule())"),
         S(COMP, ".overlay(Capsule().stroke(Palette.primary.opacity(0.4), lineWidth: 1))"), S(COMP, ".padding(.horizontal, 8)", n=1, after=pill),
         S(COMP, ".appFont(size: Metrics.type(13), weight: .semibold)", n=1, after=pill), S(COMP, 'Image(systemName: "arrow.up")', n=1, after=pill), xc("Send", "Отправить")],
        "with text typed while the chat works: the same pill beside Stop, arrow.up and “Send” / «Отправить»",
        DEVIATION + "The server holds the message itself (and, once it can, adds it to the running answer), so the pill sends now instead of keeping a queue on the device.")
    row("Enabled glyph", C(EXT, "Color get buttonPrimaryText => _onSurfaceColor(variant.primary);"), "buttonPrimaryText (white / black)",
        S(COMP, ".foregroundStyle(enabled ? Palette.onPrimary : Palette.text.opacity(0.38))"), "`onPrimary`")
    row("Disabled fill", [C(CPB, "context.conduitTheme.textPrimary.withValues(alpha: 0.1);"), C(MCI, "widget.enabled && !_isRecording && !isGenerating;")],
        "textPrimary 10%: a Send or voice disc that can't act (Send with sending off; voice during another person's reply in a shared chat)",
        None, "— (no shared chats; a reply shows Stop)")
    row("While dictating", [C(MCI, "if (_isRecording || _isTranscribing || _isRecoveringRecording) {"), C(MCI, "return SizedBox.square(dimension: buttonSize);", n=1, after="if (_isRecording || _isTranscribing || _isRecoveringRecording) {")],
        "the primary slot stays empty (a 44 square) while dictation records or transcribes",
        [S(COMP, "} else if recording {"), S(COMP, "Color.clear", n=1, after="} else if recording {")], "empty 44 square while dictation records")
    row("Disabled glyph", [C(MCI, "alpha: Alpha.disabled,", n=1, after="iosSymbol: hasUploadsInProgress ? null : 'arrow.up',"), C(EXT, "static const double disabled = 0.38;")],
        "textPrimary 38%", S(COMP, ".foregroundStyle(enabled ? Palette.onPrimary : Palette.text.opacity(0.38))"), "`text` 38%")
    row("Empty draft, no voice", [C(MCI, "key: const ValueKey('primary-btn-send-muted'),"), C(MCI, "isProminent: false,", n=1, after="key: const ValueKey('primary-btn-send-muted'),"),
                                  C(MCI, ": AdaptiveButtonStyle.plain)"), C(MCI, ": AdaptiveButtonStyle.glass);"), C(MCI, "color ?? theme.surfaceContainerHighest.withValues(alpha: 0.95);")],
        "muted arrow.up at 38% on a non-prominent button: glass on iOS 26, plain (no disc) before",
        [S(COMP, 'PrimaryDisc(systemImage: "arrow.up", enabled: canSend)'), S(COMP, "Color.clear.glassEffect(.regular, in: Circle())")],
        "arrow.up at 38% on glass on iOS/macOS 26, plain (no disc) before",
        "Conduit's `surfaceContainerHighest` 95% is the Android background (`androidShowBackground`).")
    row("Press scale", C(CPB, "static const double pressedScale = 0.9;"), "0.9", S(COMP, ".scaleEffect(pressed ? 0.9 : 1)"), "0.9")
    row("Press spring", [C(CPB, "static const double pressResponse = 0.2;"), C(CPB, "ratio: 1,")], "response 0.2, critically damped",
        S(COMP, ".animation(.interactiveSpring(response: 0.2, dampingFraction: 1), value: pressed)", n=1, after="struct PrimaryDisc: View {"), "response 0.2, damping 1")
    row("Press dim", [C(CPB, "static const double pressedDim = 0.2;"), C(CPB, "final page = Theme.of(context).scaffoldBackgroundColor;")], "fill blends 20% toward the page; glyph unchanged",
        S(COMP, ".overlay(Circle().fill(Palette.background.opacity(pressed ? 0.2 : 0)))"), "`background` at 20% over the fill, under the glyph")
    row("Send glyph", C(MCI, "iosSymbol: hasUploadsInProgress ? null : 'arrow.up',"), "arrow.up",
        S(COMP, 'PrimaryDisc(systemImage: "arrow.up", enabled: canSend)'), "arrow.up")
    row("Stop glyph", C(MCI, "iosSymbol: 'stop.fill',"), "stop.fill", S(COMP, 'PrimaryDisc(systemImage: "stop.fill", enabled: true)'), "stop.fill")
    row("Voice glyph", C(MCI, "iosSymbol: 'waveform',"), "waveform", S(COMP, 'PrimaryDisc(systemImage: "waveform", enabled: true)'), "waveform")


def model_pill():
    section("Model picker")
    untitled = "const horizontalInset = 13.0;"
    row("Placement", C(CP, "showsTitle: _headerShowsTitle,"), "titled selector in the top bar, beside the sidebar button",
        S(COMP, "ModelMenu(conversationStore: conversationStore, accountStore: accountStore)"), "composer controls row, right side, before the mic and the send disc",
        DEVIATION + "Andrei: the model picker leaves the top bar for the composer, like Claude's apps (docs/claude-reference.md).")
    row("Side insets", [C(TB, "const double _kConduitTitledPillInset = 14;"), C(TB, untitled)], "titled 14 (untitled 13)",
        S(MSV, ".padding(.horizontal, 10)"), "10", DEVIATION + "Compact text in the composer row.")
    row("Width", [C(TB, "width.clamp(math.min(96.0, widget.maxWidth), widget.maxWidth);"), C(TB, "const double kConduitAdaptiveToolbarMaxModelSelectorWidth = 320;")],
        "96 … 320", S(MSV, ".fixedSize()"), "the label's width", DEVIATION + "No minimum width in the composer row.")
    row("Height", C(TB, "double baseExtent = TouchTarget.minimum,"), "44",
        [S(MSV, ".scaledFrame(height: Metrics.control)"), S(MSV, ".scaledFrame(height: Metrics.type(30))")], "type(44) target, type(30) hover capsule")
    row("Label", [C(TB, "fontSize: 17,", n=1, after="const TextStyle _kConduitNativeModelTitleStyle = TextStyle("),
                  C(TB, "fontWeight: FontWeight.w400,", n=1, after="const TextStyle _kConduitNativeModelTitleStyle = TextStyle(")],
        "17 w400 textPrimary", [S(MSV, ".appFont(size: Metrics.type(15))"), S(MSV, ".foregroundStyle(Palette.secondaryText)")], "type(15) regular `secondaryText`",
        DEVIATION + "Andrei: compact secondary text with a chevron, as in Claude's composer.")
    row("Chevron size", C(TB, "const double kConduitModelSelectorChevronExtent = 13;"), "chevron_down 13",
        [S(MSV, 'Image(systemName: "chevron.down")'), S(MSV, ".appFont(size: Metrics.type(11), weight: .semibold)")], "chevron.down type(11) semibold",
        DEVIATION + "Scaled down with the 15 pt label.")
    row("Chevron colour", [C(TB, "color: style.color ?? theme.textPrimary,"), C(TB, "color: context.conduitTheme.iconSecondary,", n=1, after=untitled)],
        "titled: label colour textPrimary (untitled: iconSecondary)", S(MSV, ".foregroundStyle(Palette.secondaryText)"), "`secondaryText`, the label colour")
    row("Label–chevron gap", [C(TB, "double chevronGapAt(double size) => size < 12 ? 3.0 : 6.0;"), C(TB, "const SizedBox(width: Spacing.xs),", n=1, after=untitled)],
        "titled 6 at 13 pt (untitled 4)", S(MSV, "HStack(spacing: 4) {"), "4")
    row("Surface", C(TB, "final borderRadius = BorderRadius.circular(height / 2);", n=1, after="Widget buildConduitAdaptiveToolbarPillSurface({"),
        "glass, radius height / 2", [S(MSV, ".background(Capsule().fill(hovering ? Palette.selection : .clear))"), S(MSV, ".onHover { hovering = $0 }")],
        "none; a `selection` capsule while the pointer is over it (Mac)", DEVIATION + "Plain text inside the composer's glass, as in Claude's composer.")
    row("Menu", C(CP, "showsTitle: _headerShowsTitle,"), "the selector's model list",
        [S(MSV, "ModelMenuContent(conversationStore: conversationStore, accountStore: accountStore)"), S(MSV, 'Label(level.title, systemImage: "checkmark")')], "the levels, a checkmark on the current one")
    row("Chat title in the pill (iOS)", [C(TB, "const double _kConduitTitledPillTitleSize = 15;"), C(TB, "const double _kConduitTitledPillSubtitleSize = 12;")],
        "scrolled: title 15 w600 over the model at 12 in textSecondary", None, "—", DEVIATION + "Andrei: no chat title in the header.")
    row("Pill title trigger", [C(CP, "if (currentlyShowing) return scrolledFromTop > 8.0;"), C(CP, "if (!contentOverflowsViewport) return false;"), C(CP, "return scrolledFromTop > 20.0;", n=1, after="if (!contentOverflowsViewport) return false;")],
        "shows past 20 pt of scroll when the content overflows; hides back at 8 pt", None, "—", DEVIATION + "No title, so no trigger.")


def top_bar():
    section("Top bar (iOS)")
    header = rx(r"^\s*header$")
    row("Height", C(TB, "const double kConduitCupertinoToolbarHeight = 44;"), "44 from the safe-area top",
        S(COMP, ".scaledFrame(width: Metrics.control, height: Metrics.control)", n=1, after="struct ToolbarGlyph: View {"), "type(44) controls, no vertical padding")
    row("Sidebar button", C(CP, "iosSymbol: 'sidebar.left',"), "sidebar.left, glass circle",
        [S(IOS, 'ToolbarGlyph(systemImage: "sidebar.left")'), S(IOS, ".chromeSurface(Circle())")], "sidebar.left, `chromeSurface(Circle())`")
    row("New chat", [C(CP, "icon: Platform.isIOS ? CupertinoIcons.create : Icons.add_comment,"), C(SFS, "CupertinoIcons.create: 'square.and.pencil',")],
        "square.and.pencil", S(IOS, 'ToolbarGlyph(systemImage: "square.and.pencil")'), "square.and.pencil")
    row("More menu", C(CP, "iosSymbol: 'ellipsis',"), "ellipsis", S(IOS, 'ToolbarGlyph(systemImage: "ellipsis")'), "ellipsis")
    row("Trailing actions", C(CP, "key: const ValueKey('chat-toolbar-actions'),"), "one glass capsule (action cluster)",
        S(IOS, ".chromeSurface(Capsule())"), "one `chromeSurface(Capsule())`")
    row("Trailing capsule insets", None, "— (system bar button group)", S(IOS, ".padding(.horizontal, 4)"), "4 at each end: 44 + 44 + 8 = 96 wide",
        DEVIATION + "Andrei asked for proper insets; Claude's iPhone capsule is about 104 wide for the same two glyphs (docs/claude-reference.md).")
    row("Title and model", C(CP, "showsTitle: _headerShowsTitle,"), "model selector beside the sidebar button, with the chat title once scrolled", None, "—",
        DEVIATION + "Andrei: neither in the header; the model picker is in the composer.")
    row("Glyph size", [C(TB, "const double kConduitNativeSingleActionSymbolExtent = 17;"),
                       C(TB, "final iconExtent = conduitScaledIconExtent(context, IconSize.appBar);", n=1), C(EXT, "static const double appBar = 24.0;")],
        "17 with glass, IconSize.appBar 24 otherwise", [S(COMP, "return 17"), S(COMP, "return 24")], "17 on iOS/macOS 26, 24 before")
    row("Glyph colour", C(TB, "final effectiveIconColor = iconColor ?? context.conduitTheme.textPrimary;"), "textPrimary",
        S(COMP, ".foregroundStyle(Palette.text)", n=1, after="struct ToolbarGlyph: View {"), "`text`")
    row("Side margins", C(TB, "left: safePadding.left + Spacing.inputPadding,"), "Spacing.inputPadding 16",
        S(IOS, ".padding(.horizontal, 16)", n=1, after=header), "16")
    row("Gap", [C(TB, "const double kConduitBarTitleGap = Spacing.sm;"), C(TB, "if (index > 0) const SizedBox(width: Spacing.sm),")], "Spacing.sm 8",
        S(IOS, "HStack(spacing: 8) {"), "8")


def user_bubble():
    section("User bubble")
    surface = "key: const Key('user-message-bubble-surface'),"
    row("Corner radius", [C(UMB, "Radius.circular(AppBorderRadius.chatBubble),"), C(EXT, "static const double chatBubble = 20.0;")], "20",
        S(CMV, ".background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Palette.userBubble).paperShadow())"), "20 continuous")
    row("Fill", C(UMB, "color: theme.chatBubbleUser,"), "chatBubbleUser",
        S(CMV, ".background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Palette.userBubble).paperShadow())"), "`userBubble` with the paper shadow",
        DEVIATION + "Ilya: the bubble lies on the chat as a paper sheet.")
    row("Padding", [C(UMB, "horizontal: Spacing.md,", n=1, after=surface), C(UMB, "vertical: Spacing.sm + Spacing.xxs,")], "16 × 10",
        [S(CMV, ".padding(.horizontal, 16)"), S(CMV, ".padding(.vertical, 10)")], "16 × 10")
    row("Max width", [C(UMB, "MediaQuery.sizeOf(context).width * 0.78,"), C(UMB, "640.0,", n=1, after="final bubbleMaxWidth = math.min(")],
        "min(78% of the screen width, 640)",
        [S(MLV, "bubbleWidth: windowWidth > 0 ? min(windowWidth * 0.78, 640) : 640,"), S(CMV, ".frame(maxWidth: bubbleWidth, alignment: .trailing)"),
         S(PAL, "proxy.size.width + proxy.safeAreaInsets.leading + proxy.safeAreaInsets.trailing"), S(APP, ".tracksWindowWidth()")],
        "min(78% of the window width, 640)",
        "Both take the whole window, safe areas included: `MediaQuery.sizeOf` in Conduit, the `windowWidth` environment value read at the window root (`tracksWindowWidth`) in AK.AI.")
    row("Leading space", C(UMB, "margin: const EdgeInsets.only(bottom: Spacing.lg, left: Spacing.xxl),"), "left margin Spacing.xxl 48",
        S(CMV, "Spacer(minLength: 48)"), "48 minimum")
    row("Space below", C(UMB, "margin: const EdgeInsets.only(bottom: Spacing.lg, left: Spacing.xxl),"), "Spacing.lg 24",
        S(MLV, ".padding(.bottom, message.isUser ? 24 : 16)", n=1, after="private func row(_ message: ChatMessage) -> some View {"), "24")
    row("Text", [C(UMB, "style: AppTypography.chatMessageStyle.copyWith("), C(UMB, "color: theme.chatBubbleUserText,"), apple("bodyLargeStyle", 17)],
        "chatMessageStyle 17, chatBubbleUserText", [S(MDK, "let size = (Metrics.userMessageSize * scale).rounded()"), S(MDK, "ForegroundColor(Palette.text)", n=1, after="static func user(")],
        "`userMessageSize` 17, `text`")
    row("Attachments to bubble", C(UMB, "if (hasText) const SizedBox(height: Spacing.xs),"), "Spacing.xs 4 (also above a bubble without attachments)",
        [S(CMV, "VStack(alignment: .trailing, spacing: 4) {"), S(CMV, ".padding(.top, attachments.isEmpty ? 4 : 0)")], "4, also above a bubble without attachments")
    row("Queued caption", [C(UMB, "_buildHeldCaption(),"), C(UMB, "Platform.isIOS ? CupertinoIcons.clock : Icons.schedule,"), C(UMB, "size: IconSize.xs,", n=1, after="Widget _buildHeldCaption() {"),
                           C(UMB, "style: AppTypography.small.copyWith(color: theme.textSecondary),"), C(UMB, "const SizedBox(width: Spacing.xs),", n=1, after="Widget _buildHeldCaption() {"),
                           C(UMB, "const SizedBox(height: Spacing.xs),", n=1, after="] else if (_heldByServer) ...[")],
        "under the bubble while the server holds the message behind a running reply: clock 12, bodySmall 13 textSecondary, 4 between, 4 above",
        [S(CMV, 'QueuedCaption(text: "Queued", identifier: "message-queued")'), S(CMV, 'var systemImage = "clock"'), S(CMV, ".appFont(size: Metrics.type(12))", n=1, after="struct QueuedCaption: View {"),
         S(CMV, ".appFont(size: Metrics.type(13))", n=1, after="struct QueuedCaption: View {"), S(CMV, ".foregroundStyle(Palette.secondaryText)", n=1, after="struct QueuedCaption: View {"),
         S(CMV, "HStack(spacing: 4) {", n=1, after="struct QueuedCaption: View {"), S(CMV, ".padding(.top, 4)", n=1, after="struct QueuedCaption: View {"), S(STORE, "var queuedMessageIDs: Set<String> {")],
        "under the bubble from `run.queued` to `run.running`: clock type(12), type(13) `secondaryText`, 4 between, 4 above")
    row("Queued caption text", [C(EN, '"chatHeldMessageWaiting": "Waiting for the current reply to finish",'), C(RU, '"chatHeldMessageWaiting": "Ожидает завершения текущего ответа",')],
        "“Waiting for the current reply to finish” / «Ожидает завершения текущего ответа»", [S(CMV, 'QueuedCaption(text: "Queued"', n=1), xc("Queued", "В очереди")], "“Queued” / «В очереди»",
        DEVIATION + "Andrei's wording: the message may also wait for a free place among the person's chats, not only for this chat's reply.")
    row("Caption while Claude takes in a message", None, "— (no messages added to a running reply)",
        [S(CMV, 'QueuedCaption(text: "Claude will read it after the current step", identifier: "message-joining")'), S(STORE, "var joiningMessageIDs: Set<String> {"),
         xc("Claude will read it after the current step", "Claude прочтёт после текущего шага")],
        "the queued caption's look under a message sent into a running answer until Claude reads it: “Claude will read it after the current step” / «Claude прочтёт после текущего шага»",
        DEVIATION + "Andrei: a message sent while Claude works flows into the running answer, as in Claude Code; Conduit has no such state.")
    row("Edit and copy", C(UMB, "cupertinoIcon: CupertinoIcons.pencil,"), "Edit sits in the bubble's context menu; no action row under user messages",
        [S(MLV, 'Label("Edit", systemImage: "pencil")'), S(MLV, 'Label("Copy", systemImage: "doc.on.doc")')],
        "Edit and Copy in the message's context menu; no action row under user messages")


def assistant():
    section("Assistant message")
    copy_anchor = "static const Duration _copiedConfirmationDuration = Duration("
    row("No bubble, space below", C(AMW, "margin: const EdgeInsets.only(bottom: 16),"), "no fill, bottom 16",
        S(MLV, ".padding(.bottom, message.isUser ? 24 : 16)", n=1, after="private func row(_ message: ChatMessage) -> some View {"), "no fill, bottom 16")
    row("Text", [C(MDS, "final chatBody = AppTypography.chatMessageStyle;"), C(MDS, "color: theme.textPrimary,", n=1, after="final bodyStyle = chatBody.copyWith(")],
        "chatMessageStyle 17, textPrimary", [S(MDK, "let size = (Metrics.messageSize * scale).rounded()", n=1, after="static func assistant("), S(MDK, "ForegroundColor(Palette.text)", n=1, after="static func assistant(")],
        "`messageSize` 17, `text`")
    row("Action targets", [C(AMW, "static const double _footerActionTarget = 44;"), C(AMW, "size: _footerActionTarget,", n=1)], "44",
        S(CMV, ".scaledFrame(width: Metrics.control, height: Metrics.control)"), "type(44)")
    row("Action colour", C(AMW, "context.conduitTheme.textPrimary.withValues(alpha: 0.72);"), "textPrimary 72%",
        S(CMV, ".foregroundStyle(Palette.text.opacity(0.72))"), "`text` 72%")
    row("Copy", [C(AMW, "static const String _copySymbol = 'square.on.square';"), C(AMW, "_copySymbol: 15.5,")], "square.on.square 15.5",
        S(CMV, 'actionButton(copied ? "checkmark" : "square.on.square", size: 15.5, help: "Copy") {'), "square.on.square 15.5")
    row("Copied confirmation", [C(AMW, "sfSymbol: _showCopied ? 'checkmark' : _copySymbol,"), C(AMW, "milliseconds: 1200,", n=1, after=copy_anchor)],
        "checkmark for 1.2 s", [S(CMV, 'actionButton(copied ? "checkmark" : "square.on.square", size: 15.5, help: "Copy") {'), S(CMV, "DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {")],
        "checkmark for 1.2 s")
    row("Read aloud", C(AMW, "'speaker.wave.2': 16.5,"), "speaker.wave.2 16.5",
        S(CMV, 'actionButton("speaker.wave.2", size: 16.5, help: "Read Aloud") {'), "speaker.wave.2 16.5")
    row("Stop reading", [C(AMW, "'stop.fill': 16.5,"), C(AMW, "? 'stop.fill'", n=1, after="sfSymbol: (showStopState || showPreparingTtsState)")], "stop.fill 16.5",
        S(CMV, 'actionButton("stop.fill", size: 16.5, help: "Stop") {'), "stop.fill 16.5")
    row("Regenerate", [C(AMW, "static const double _footerActionGlyph = 17;"), C(AMW, "sfSymbol: 'arrow.clockwise',")], "arrow.clockwise 17",
        S(CMV, 'actionButton("arrow.clockwise", size: 17, help: "Regenerate") {'), "arrow.clockwise 17")
    row("First glyph on the text edge", [C(AMW, ": -leadingInset,"), C(AMW, "static const double _footerLeadingGlyphInk = 16;"),
                                         C(AMW, "(_footerActionTarget - _footerLeadingGlyphInk) / 2;")],
        "row shifted by −(44 − 16) / 2 = −14",
        S(CMV, ".padding(.leading, -14)"), "row shifted by −14")


def reasoning():
    section("Reasoning and thinking rows")
    label_anchor = "textTheme.bodyLarge?.copyWith("
    reasoning_view = "private var reasoning: some View {"
    row("Reasoning label", [C(ADH, label_anchor), C(ADH, "color: theme.textPrimary.withValues(alpha: 0.6),", n=1, after=label_anchor)],
        "bodyLarge 17, textPrimary 60%", [S(CMV, ".appFont(size: Metrics.type(17))", n=1, after=reasoning_view), S(CMV, ".foregroundStyle(Palette.text.opacity(0.6))")],
        "type(17), `text` 60%")
    row("Label–chevron gap", C(ADH, "const SizedBox(width: 4),"), "4", S(CMV, "HStack(spacing: 4) {", n=1, after=reasoning_view), "4")
    row("Chevron", [C(ADH, "size: 16,"), C(ADH, "? (widget.isExpanded ? 0 : -0.25)")], "16, right when closed, down when open (inline)",
        [S(CMV, ".appFont(size: Metrics.type(16), weight: .semibold)"), S(CMV, ".rotationEffect(.degrees(showThink ? 90 : 0))")], "chevron.right type(16), turns 90°")
    row("Chevron turn", C(ADH, "duration: const Duration(milliseconds: 180),"), "180 ms easeOutCubic",
        S(CMV, "withAnimation(.easeOut(duration: 0.18)) {", n=1, after=reasoning_view), "180 ms easeOut")
    row("Inline body", C(DBW,"Widget _buildInlineBody(BuildContext context, Widget body) {"), "inline expansion while streaming, sheet afterwards",
        S(CMV, "if showThink {"), "always inline", DEVIATION + "Reasoning expands inline instead of opening a sheet.")
    row("Inline rule", [C(DBW, "left: BorderSide(color: theme.dividerColor.withValues(alpha: 0.28)),")], "dividerColor 28%, 1 wide",
        [S(CMV, ".fill(Palette.divider.opacity(0.28))"), S(CMV, ".frame(width: 1)")], "`divider` 28%, 1 wide")
    row("Inline padding", [C(DBW, "padding: const EdgeInsets.only(top: Spacing.xs, left: Spacing.sm),"), C(DBW, "padding: const EdgeInsets.only(left: Spacing.sm),")],
        "rule 8 in from the text edge, 4 below the header; text 8 after the rule",
        [S(CMV, "VStack(alignment: .leading, spacing: 0) {", n=1, after=reasoning_view), S(CMV, "HStack(spacing: 8) {", n=1, after="if showThink {"),
         S(CMV, ".padding(.top, 4)", n=1, after="if showThink {"), S(CMV, ".padding(.leading, 8)", n=1, after="if showThink {")],
        "rule 8 in from the text edge, 4 below the header; text 8 after the rule")
    row("Header strings", [C(EN, '"thinking": "Thinking…",'), C(EN, '"thoughtForDuration": "Thought for {duration}",'),
                           C(RU, '"thinking": "Думаю...",'), C(RU, '"thoughtForDuration": "Думал {duration}",')],
        "“Thinking…”, “Thought for {duration}” / «Думаю...», «Думал {duration}»",
        [S(CMV, 'return String(localized: "Thought for \\(duration)")'), S(CMV, 'return String(localized: "Thoughts")'), S(CMV, "guard let seconds = message.reasoningSeconds, seconds >= 1 else {"),
         S(STORE, "buffers[token]?.reasoningSeconds += max(0, Int(Date.now.timeIntervalSince(started).rounded()))"), xc("Thought for %@", "Думал %@"), xc("Thoughts", "Мысли"), xc("Thinking…", "Думаю…")],
        "“Thinking…”, “Thought for {duration}”, “Thoughts” / «Думаю…», «Думал {duration}», «Мысли»; duration timed on the device from the first reasoning chunk to the first answer chunk, short localized units like Claude's “21s” (“Думал 21 с”, “Думал 1 мин”)",
        "Conduit's server times the block and formats the duration in English only; reasoning in history has no timing here, so it reads “Thoughts” like Conduit's untimed blocks. «Думаю…» uses the ellipsis character.")
    row("Thinking row height", C(STF, "const double kStreamingTurnFooterRowHeight = 44;"), "44",
        S(CMV, ".scaledFrame(height: Metrics.control)"), "type(44)")
    row("Thinking mark", C(STF, "size: 28,"), "streaming orbit 28, textSecondary 75%",
        [S(CMV, "ActivityIndicatorView(isVisible: .constant(true), type: .rotatingDots(count: 5))"), S(CMV, ".scaledFrame(width: Metrics.type(24), height: Metrics.type(24))", n=1, after="struct ThinkingRow: View {"),
         S(CMV, ".foregroundStyle(Palette.text)", n=1, after="struct ThinkingRow: View {")],
        "five dots running round a circle (`rotatingDots`), type(24), `text`",
        DEVIATION + "Andrei: the dots running round a circle from the first AK.AI version replace Conduit's streaming orbit.")
    row("Thinking label", [C(TSL, "widget.style ?? textTheme.bodyLarge ?? AppTypography.chatMessageStyle;"), C(TSL, "final restColor = theme.textSecondary;")],
        "bodyLarge 17, textSecondary",
        [S(CMV, ".appFont(size: Metrics.type(17))", n=1, after="struct ThinkingRow: View {"), S(CMV, ".foregroundStyle(Palette.secondaryText)", n=1, after="struct ThinkingRow: View {")],
        "type(17), `secondaryText`")
    row("Mark–label gap", C(STF, "start: Spacing.xs,"), "Spacing.xs 4", S(CMV, "HStack(spacing: 4) {", n=1, after="struct ThinkingRow: View {"), "4")
    row("Thinking label shown", [C(STF, "bool shouldShowThinkingLabel({"), C(STF, "if (hasStreamedContent || message.content.trim().isNotEmpty) return false;"),
                                 C(STF, "if (message.statusHistory.any((update) => update.hidden != true)) {")],
        "the orbit stays while the reply runs; “Thinking…” beside it only while the reply shows nothing else (no text, status rows, files or code runs; a reasoning block brings its own “Thinking…”)",
        [S(CMV, "ThinkingRow(label: content.isEmpty && message.reasoning.isEmpty && message.tools.isEmpty && message.prompts.isEmpty && attachments.isEmpty)"),
         S(CMV, "if label {", n=1, after="struct ThinkingRow: View {")],
        "the dots stay while the answer runs; «Думаю…» beside them only while the answer shows nothing else (no text, reasoning, steps, cards or files)")


def markdown():
    section("Markdown")
    table_cell = ".tableCell { configuration in"
    row("Body size and leading", [C(MDS, "static const double readingLineHeight = 24;"), C(MDS, "height: readingLineHeight / bodyFontSize,")], "17 / 24",
        [S(MDK, "let size = (Metrics.messageSize * scale).rounded()", n=1, after="static func assistant("), S(MDK, "static let line: CGFloat = 0.34"),
         S(MDK, ".relativeLineSpacing(.em(Rhythm.line))", n=1, after=".paragraph { configuration in")],
        "17, +0.34 em (SF 17 line ≈ 20.3 + 5.8 ≈ 26)",
        DEVIATION + "Follows Claude's answer text, converted to SF by x-height (docs/claude-reference.md). Claude: 15 px on 21 px lines, which Russian gets in Georgia.")
    for level, size, style, text_style, top, leading in (
        (1, 24, "displaySmallStyle", "textTheme.displaySmall,", "2.39", "0.17"),
        (2, 22, "headlineLargeStyle", "textTheme.headlineLarge,", "1.98", "0.23"),
        (3, 20, "headlineMediumStyle", "textTheme.headlineMedium,", "1.7", "0.23"),
        (4, 17, "headlineSmallStyle", "textTheme.headlineSmall,", "1.7", "0.23"),
        (5, 17, "titleLargeStyle", "textTheme.titleLarge,", "1.7", "0.23"),
        (6, 15, "titleMediumStyle", "textTheme.titleMedium,", "1.7", "0.23"),
    ):
        colour = "textSecondary" if level == 6 else "textPrimary"
        swift = f"heading(configuration, size: {size}, body: size, top: {top}, lineSpacing: {leading}" + (", color: secondaryText)" if level == 6 else ")")
        akai_value = f"{size} semibold, `secondaryText`" if level == 6 else f"{size} semibold"
        conduit = [C(MDS, text_style), apple(style, size)]
        if level == 6:
            conduit.append(C(MDS, "color: theme.textSecondary,", n=1, after="h6: resolveHeadingStyle("))
        row(f"H{level}", conduit, f"{size} w600 {colour}", S(MDK, swift, n=1, after=f".heading{level} {{ configuration in"), akai_value,
            "Weight: `resolveHeadingStyle` sets w600." if level == 1 else ("h6 colour is textSecondary on both." if level == 6 else ""))
    row("Heading weight and leading", C(MDS, "return themedStyle?.copyWith(color: color, fontWeight: FontWeight.w600) ??"), "w600; line heights 1.25–1.33 from the type scale",
        [S(MDK, "FontWeight(.semibold)", n=1, after="private static func heading("), S(MDK, ".relativeLineSpacing(.em(lineSpacing))")], "semibold; +0.17 em on H1, +0.23 em on H2–H6",
        DEVIATION + "Follows Claude's answer text, converted to SF by x-height (docs/claude-reference.md). Claude's heading lines are 1.25 for `#` and 1.3 below.")
    row("Heading spacing", [C(MDS, "headingTopSpacing: Spacing.md - Spacing.xs,"), C(MDS, "headingBottomSpacing: Spacing.sm,")], "top 12, bottom 8",
        [S(MDK, ".markdownMargin(top: (top * body).rounded(), bottom: (Rhythm.afterHeading * body).rounded())"), S(MDK, "static let afterHeading: CGFloat = 0.89")],
        "above H1 2.39 em, H2 1.98 em, H3–H6 1.7 em (41 / 34 / 29 at 17); below 0.89 em (15)",
        DEVIATION + "Follows Claude's answer text, converted to SF by x-height (docs/claude-reference.md). A heading keeps more room above it than a paragraph and less below.")
    row("Paragraph spacing", C(MDS, "paragraphSpacing: Spacing.md,"), "16",
        [S(MDK, "static let block: CGFloat = 1.16"), S(MDK, ".markdownMargin(top: 0, bottom: block)", n=1, after=".paragraph { configuration in"),
         S(CMV, ".padding(.top, block.id == textBlocks.first?.id ? 0 : MarkdownColours.blockSpacing(textScale) - 12)")],
        "1.16 em (20 at 17); the same gap between Markdown parts and question cards",
        DEVIATION + "Follows Claude's answer text, converted to SF by x-height (docs/claude-reference.md).")
    row("List item spacing", C(MDS, "listItemSpacing: Spacing.xs + Spacing.xxs,"), "6",
        [S(MDK, "static let item: CGFloat = 0.61"), S(MDK, ".markdownMargin(top: (Rhythm.item * size).rounded())")], "0.61 em (10 at 17)",
        DEVIATION + "Follows Claude's answer text, converted to SF by x-height (docs/claude-reference.md).")
    row("After a list", None, "—",
        [S(MDK, "static let afterList: CGFloat = 1.98"), S(MDK, ".markdownMargin(bottom: (Rhythm.afterList * size).rounded())")], "1.98 em (34 at 17)",
        DEVIATION + "Follows Claude's answer text, converted to SF by x-height (docs/claude-reference.md). Claude doubles the gap after a list.")
    row("Inline code size", [C(MDS, "static const double inlineCodeScale = 0.88;"), C(MDS, "fontSize: bodyFontSize * inlineCodeScale,")], "0.88 × 17, monospace",
        [S(MDK, "FontSize(.em(0.88))"), S(MDK, "FontFamilyVariant(.monospaced)", n=1, after=".code {")], "0.88 em, monospaced")
    row("Inline code chip", C(MDS, "alpha: dark ? 0.14 : 0.07,"), "7% / 14%", S(MDK, "BackgroundColor(Palette.inlineCode)"), "`inlineCode` 7% / 14%")
    row("Inline code chip radius", C(MDS, "codeSpanRadius: AppBorderRadius.xs + 1,"), "5", None, "—",
        DEVIATION + "MarkdownUI draws inline code as a background colour only, so the radius 5 chip can't be drawn.")
    row("Links", [C(MDS, "linkColor: theme.variant.primary,"), C(INL, "decoration: TextDecoration.underline,")], "primary, underlined",
        [S(MDK, "static let link = Palette.primary"), S(MDK, "UnderlineStyle(.single)")], "`primary`, underlined")
    row("Blockquote bar", [C(BLK, "static const double barWidth = 3;"), C(MDS, "alpha: dark ? 0.28 : 0.18,")], "3 wide, rounded, 18% / 28%",
        [S(MDK, ".frame(width: 3)"), S(MDK, "static let quoteBar = Palette.ink(0.18, 0.28)")], "capsule 3 wide, 18% / 28%")
    row("Blockquote text", [C(MDS, "blockquoteText: bodyStyle.copyWith(color: theme.textSecondary),"), C(BLK, "left: _QuoteBarPainter.barWidth + Spacing.md - Spacing.xxs,")],
        "textSecondary; text 17 from the bar's left edge (3 + 14), no trailing padding",
        [S(MDK, ".markdownTextStyle { ForegroundColor(secondaryText) }"), S(MDK, ".padding(.leading, 14)")],
        "`secondaryText`; text 14 after the 3 pt bar (17 from its left edge), no trailing padding")
    row("Blockquote spacing", C(MDS, "blockquoteSpacing: Spacing.md,"), "16", S(MDK, ".markdownMargin(top: 0, bottom: block)", n=1, after=".blockquote { configuration in"),
        "1.16 em (20 at 17), the paragraph gap", DEVIATION + "Follows Claude's answer text, converted to SF by x-height (docs/claude-reference.md).")
    row("Table text", [C(MDS, "static const double tableFontSize = 15;"), C(MDS, "static const double tableLineHeight = 20;")], "15 / 20",
        [S(MDK, "FontSize(.em(15.0 / 17))"), S(MDK, ".relativeLineSpacing(.em(Rhythm.line))", n=1, after=table_cell)], "15, +0.34 em (≈ 23), the body leading",
        DEVIATION + "Follows Claude's answer text, converted to SF by x-height (docs/claude-reference.md).")
    row("Table header", [C(MDS, "fontWeight: FontWeight.w600,", n=1, after="tableHeader: tableBase.copyWith("), C(MDS, "alpha: dark ? 0.08 : 0.04,")],
        "w600 on 4% / 8%", [S(MDK, "FontWeight(.semibold)", n=1, after=table_cell), S(MDK, "static let tableHeader = Palette.ink(0.04, 0.08)")], "semibold on 4% / 8%")
    row("Table radius", C(MDS, "tableRadius: AppBorderRadius.md,"), "12", S(MDK, ".clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))"), "12")
    row("Table rules", [C(MDS, "static const double tableRuleAlphaLight = 0.11;"), C(MDS, "static const double tableRuleAlphaDark = 0.2;")], "11% / 20%",
        [S(MDK, "static let tableRule = Palette.ink(0.11, 0.20)"), S(MDK, ".markdownTableBorderStyle(.init(color: tableRule))")], "11% / 20%")
    row("Table cell padding", [C(TBL, "horizontal: Spacing.md - Spacing.xs,"), C(TBL, "vertical: Spacing.sm + 1,")], "12 × 9",
        [S(MDK, ".padding(.horizontal, 12)"), S(MDK, ".padding(.vertical, 9)", n=1, after=table_cell)], "12 × 9")
    row("Table spacing", C(MDS, "tableSpacing: Spacing.md,"), "16", [S(MDK, "static let rule: CGFloat = 1.8"), S(MDK, ".markdownMargin(top: 0, bottom: rule)")],
        "1.8 em (31 at 17) below", DEVIATION + "Follows Claude's answer text, converted to SF by x-height (docs/claude-reference.md). Claude doubles the gap after a table.")
    row("Wide tables", [C(TBL, "scrollDirection: Axis.horizontal,"), C(TBL, "minWidth: constraints.maxWidth,")],
        "a table wider than the column scrolls sideways inside it",
        [S(MDK, "ViewThatFits(in: .horizontal) {"), S(MDK, "ScrollView(.horizontal) {", n=1, after="private struct TableScroll"),
         S(MDK, "let width = proposal.width ?? table.sizeThatFits(ProposedViewSize(width: 0, height: nil)).width"),
         S(MDK, ".frame(minWidth: longestWord(configuration.content.renderPlainText(), size: size * 15 / 17, limit: 16 * size), alignment: .leading)")],
        "laid out in the column as before when its narrowest layout (each column as wide as its longest word, at most 16 em) fits; otherwise that layout scrolls sideways inside the column",
        "Claude puts tables in a sideways-scrolling `.prose-scroll` box; neither app lets a table widen the chat.")
    row("Thematic break", [C(BLK, "top: Spacing.xs,", n=1, after="Widget _renderHorizontalRule() {"), C(BLK, "bottom: style.paragraphSpacing + Spacing.xs,"),
                           C(BLK, "child: Container(height: BorderWidth.thin, color: style.dividerColor),")],
        "0.5 line in dividerColor; 20 above (previous block's 16 + 4) and 20 below",
        [S(MDK, ".overlay(divider)"), S(MDK, ".markdownMargin(top: rule, bottom: rule)")], "`Divider()` in `divider`; 1.8 em (31 at 17) above and below",
        DEVIATION + "Follows Claude's answer text, converted to SF by x-height (docs/claude-reference.md).")


def code_block():
    section("Code block")
    header = "padding: const EdgeInsetsDirectional.only(start: Spacing.md - Spacing.xs),"
    row("Fill", C(MDC, "final codeBackground = ink.withValues(alpha: isDark ? 0.09 : 0.04);"), "4% / 9%",
        [S(MDK, "static let secondaryBackground = Palette.codeBackground"), S(CBV, ".background(MarkdownColours.secondaryBackground)")], "`codeBackground` 4% / 9%")
    row("Border", [C(MDC, "final borderColor = ink.withValues(alpha: isDark ? 0.10 : 0.07);"), C(MDC, "border: Border.all(color: borderColor, width: BorderWidth.thin),")],
        "0.5 at 7% / 10%", [S(MDK, "static let border = Palette.ink(0.07, 0.10)"), S(CBV, ".stroke(MarkdownColours.border, lineWidth: 0.5)")], "0.5 at 7% / 10%")
    row("Radius", [C(MDS, "codeBlockRadius: AppBorderRadius.md,"), C(EXT, "static const double md = 12.0;")], "12",
        S(CBV, ".clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))"), "12 continuous")
    row("Spacing below", C(MDS, "codeBlockSpacing: Spacing.md,"), "16", S(MDK, ".markdownMargin(top: 0, bottom: block)", n=1, after=".codeBlock { configuration in"),
        "1.16 em (20 at 17), the paragraph gap", DEVIATION + "Follows Claude's answer text, converted to SF by x-height (docs/claude-reference.md).")
    row("Header height", C(MDC, "static const double height = 36;"), "36", S(CBV, ".frame(height: 36)"), "36")
    row("Header leading padding", C(MDC, header), "12", S(CBV, ".padding(.leading, 12)", n=1), "12")
    row("Header rule", C(MDC, "width: BorderWidth.thin,", n=1, after=header), "0.5 in the border colour",
        [S(CBV, ".fill(MarkdownColours.border)"), S(CBV, ".frame(height: 0.5)")], "0.5 in `MarkdownColours.border`")
    row("Language label style", [C(MDC, "final chromeText = AppTypography.bodySmallStyle.copyWith("), apple("bodySmallStyle", 13), C(MDC, "final secondary = markdownStyle.textSecondary;")],
        "bodySmall 13 w400, textSecondary", [S(CBV, ".appFont(size: Metrics.type(13))", n=1), S(CBV, ".foregroundStyle(Palette.secondaryText)", n=1)], "type(13), `secondaryText`")
    row("Language label text", [C(MDC, "codeLanguageDisplayName(widget.language) ??"), C(MDC, "l10n?.codeBlockPlainText ??"), C(CLD, "String? codeLanguageDisplayName(String id) {"),
                                 C(CLD, "final RegExp _wordStart = RegExp(r'(^|[\\s_\\-./+])([a-z])');"), C(RU, '"codeBlockPlainText": "Обычный текст",')],
        "display name (“Python” for `py`), else “Plain Text” / «Обычный текст»; unknown ids capitalised after a space, `_`, `-`, `.`, `/` or `+`",
        [S(CBV, "CodeLanguage.displayName(configuration.language)"), S(CL, 'return String(localized: "Plain Text")'), S(CL, 'wordStart = character.isWhitespace || "-./+".contains(character)'), xc("Plain Text", "Обычный текст")],
        "the same 141-name table, else “Plain Text” / «Обычный текст»; unknown ids capitalised after a space, `_`, `-`, `.`, `/` or `+`")
    row("Copy glyph", [C(MDC, "static const String copySymbol = 'square.on.square';"), C(MDC, "static const double copyGlyphSize = 14;")],
        "square.on.square 14, textSecondary", [S(CBV, 'Image(systemName: copied ? "checkmark" : "square.on.square")'), S(CBV, ".appFont(size: Metrics.type(14))")],
        "square.on.square type(14), `secondaryText`", "Conduit draws 16 where the native SF Symbol is unavailable; AK.AI always has it.")
    row("Copy target", [C(MDC, "minWidth: 44,", n=1, after="label: _isCopied ? l10n?.codeCopied : l10n?.copy,"),
                        C(MDC, "horizontal: Spacing.md - Spacing.xs,", n=1, after="label: _isCopied ? l10n?.codeCopied : l10n?.copy,")],
        "at least 44 × 36, glyph 12 from the trailing edge", [S(CBV, ".padding(.horizontal, 12)"), S(CBV, ".frame(minWidth: 44, minHeight: 36)")], "at least 44 × 36, glyph 12 from the trailing edge")
    row("Copied confirmation", [C(MDC, "static const copiedConfirmationDuration = Duration(milliseconds: 1200);"), C(MDC, "l10n?.codeCopied ?? 'Copied',"),
                                C(MDC, "end: Spacing.xs + Spacing.xxs,"), C(RU, '"codeCopied": "Скопировано",')],
        "“Copied” / «Скопировано» (13) 6 before the checkmark, for 1.2 s",
        [S(CBV, "DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {"), S(CBV, 'Image(systemName: copied ? "checkmark" : "square.on.square")'), S(CBV, "HStack(spacing: 6) {"),
         S(CBV, 'Text("Copied")'), xc("Copied", "Скопировано")],
        "“Copied” / «Скопировано» (type(13)) 6 before the checkmark, for 1.2 s")
    row("Code text", [C(CST, "static const double fontSize = 13;"), C(CST, "static const double lineHeight = 19;")], "13 / 19 monospace",
        [S(CBV, "FontSize(.em(13.0 / 17))"), S(CBV, ".relativeLineSpacing(.em(0.31))"), S(CBV, "FontFamilyVariant(.monospaced)")], "13, +0.31 em (≈ 19.5), monospaced",
        DEVIATION + "Follows Claude's code lines, 1.5 (docs/claude-reference.md).")
    row("Code padding", [C(MDC, "static const double padding = Spacing.md - Spacing.xs;"), C(MDC, "static const double trailingPadding = Spacing.md;"),
                         C(MDC, "static const double verticalPadding = Spacing.sm + Spacing.xxs;")],
        "leading 12, trailing 16 (scrolling lines), vertical 10",
        [S(CBV, ".padding(.leading, 12)", n=2), S(CBV, ".padding(.trailing, 16)"), S(CBV, ".padding(.vertical, 10)")], "leading 12, trailing 16, vertical 10")


def empty_state():
    section("Empty state")
    row("Greeting size", C(CP, "static const double _emptyStateGreetingFontSize = 28;"), "28",
        [S(ECV, ".appFont(size: Metrics.type(28), weight: .bold)"), S(START, ".appFont(size: Metrics.type(28), weight: .bold)"), S(START, "let largest: CGFloat = wide ? 150 : 120"), S(START, "ProjectPlate(project: project, compact: !wide) {")],
        "type(28); a new chat shows it under the AK.AI logo (150, 120 when narrower than 560, down to 64 when the height is short) with up to 4 recent project cards below (2 columns from 560, 1 compact column below); cards that do not fit above the composer are left out, all of them when even one row does not fit; the project screen shows the greeting alone",
        DEVIATION + "Ilya: a new chat outside a project opens the start screen: the AK.AI logo and wordmark, this greeting and the recent projects as engraved cards.")
    row("Greeting line height", C(CP, "static const double _emptyStateGreetingLineHeight = 34;"), "34",
        S(ECV, ".appFont(size: Metrics.type(28), weight: .bold)"), "system (≈ 33.4 for SF 28)", "One line in practice.")
    row("Greeting weight", C(CP, "fontWeight: FontWeight.w700,", n=1, after="letterSpacing: _emptyStateGreetingTracking,"), "w700",
        S(ECV, ".appFont(size: Metrics.type(28), weight: .bold)"), "bold")
    row("Greeting tracking", C(CP, "static const double _emptyStateGreetingTracking = 0.38;"), "0.38", S(ECV, ".tracking(0.38)"), "0.38")
    row("Greeting colour", C(CP, "color: context.conduitTheme.textPrimary,", n=1, after="letterSpacing: _emptyStateGreetingTracking,"), "textPrimary",
        S(ECV, ".foregroundStyle(Palette.text)"), "`text`")
    row("Optical lift", [C(CP, "}) => availableHeight <= 0 ? 0 : availableHeight * 0.04;"), C(CP, "bottomPadding + 2 * opticalLift,")],
        "4% of the height, applied as 2 × lift of bottom padding",
        [S(ECV, "let lift = max(proxy.size.height, 0) * 0.04"), S(ECV, ".padding(.bottom, lift * 2)")], "4%, 2 × lift of bottom padding")
    row("Horizontal padding", C(CP, "Spacing.lg,", n=1, after="child: _ScrollableCenteredEmptyState("), "Spacing.lg 24",
        S(ECV, ".padding(.horizontal, 24)"), "24")
    row("Fade in", C(CP, "const Duration(milliseconds: 260),"), "260 ms easeOutCubic",
        S(ECV, "withAnimation(.easeOut(duration: 0.26)) {"), "260 ms easeOut")
    row("Greeting text", [C(EN, '"greetingTitle": "Hello, {username}",'), C(RU, '"greetingTitle": "Привет, {username}",')],
        "greetingTitle “Hello, {username}” / «Привет, {username}»",
        [S(ECV, 'return name.isEmpty ? String(localized: "Hello") : String(localized: "Hello, \\(name)")'), xc("Hello, %@", "Привет, %@")],
        "“Hello, {name}” / «Привет, {name}», with the name the person chose (`display` of `GET /x/me`), updated live")


def message_list():
    section("Message list")
    row("Horizontal padding", [C(CP, "horizontalPadding: Spacing.inputPadding,"), C(EXT, "static const double inputPadding = 16.0;")], "Spacing.inputPadding 16",
        S(MLV, ".padding(.horizontal, 16)"), "16")
    row("Column width", None, "—", [S(MLV, ".frame(maxWidth: Metrics.column)"), S(MAC, ".frame(maxWidth: Metrics.column)", n=1)], "740",
        DEVIATION + "Message column max width 740 is AK.AI's own; the Mac composer shares it.")

    section("Scroll to latest")
    button = "Widget _buildScrollToBottomButton(BuildContext context) {"
    row("Button size", C(CP, "const double _kScrollToLatestButtonSize = 40.0;"), "40",
        S(MLV, ".scaledFrame(width: Metrics.type(40), height: Metrics.type(40))"), "`Metrics.type(40)`")
    row("Glyph", [C(CP, "'chevron.down',", n=1, after=button), C(CP, "const iconSize = IconSize.medium;"), C(EXT, "static const double medium = 16.0;")],
        "SF `chevron.down` 16 in textPrimary",
        [S(MLV, 'Image(systemName: "chevron.down")'), S(MLV, ".appFont(size: Metrics.type(16))"), S(MLV, ".foregroundStyle(Palette.text)", n=1, after="struct ScrollToLatestButton: View {")],
        "`chevron.down` at `Metrics.type(16)` in `text`")
    row("Surface", [C(CP, "return NativeGlassIconButton(", n=1, after=button), C(CP, "? AdaptiveButtonStyle.filled", n=1, after=button)],
        "native glass circle; opaque surfaceContainerHighest fallback",
        S(MLV, ".chromeSurface(Circle(), shadow: true)"), "`chromeSurface(Circle(), shadow: true)`: glass on iOS 26 / macOS 26, containerHighest with a border before")
    row("Placement", [C("lib/features/chat/widgets/chat_scroll_to_latest_button.dart", "const double kChatScrollToLatestComposerGap = 12;"), C(CP, "bottom: _composerTopInset(context),")],
        "centred, 12 above the composer",
        [S(MLV, ".overlay(alignment: .bottom) {"), S(MLV, ".offset(y: 20)"), S(IOS, ".padding(.top, 32)"), S(MAC, ".padding(.top, 32)")],
        "centred over the list, 12 above the composer stack (its safe-area inset starts 32 above it, so the button drops 20)")
    row("Shown when", [C(CP, "static const double _scrollButtonShowThreshold = 48.0;"), C(CP, "static const double _scrollButtonHideThreshold = 12.0;"), C(CP, "bottomAnchorDetached: _bottomAnchorController.isUserDetachedFromBottom,")],
        "the user detached from the bottom and is more than 48 from the latest (hides under 12)",
        [S(MLV, "!following && !nearBottom"), S(MLV, "near: geometry.contentSize.height - bottom < 120")],
        "the list stopped following the latest message and is more than 120 from the end; following resumes only at the very end",
        DEVIATION + "AK.AI shows the button only past 120 from the end, so a short scroll up while reading the newest lines does not bring it up.")
    row("Appear and hide", [C("lib/features/chat/widgets/chat_scroll_to_latest_button.dart", "stiffness: 380,"), C("lib/features/chat/widgets/chat_scroll_to_latest_button.dart", "static const double riseDistance = 10;")],
        "critically damped spring (stiffness 380), fades and rises 10",
        [S(MLV, ".interpolatingSpring(mass: 1, stiffness: 380, damping: 39)"), S(MLV, ".transition(.opacity.combined(with: .offset(y: 10)))")],
        "same spring (damping 2√380), fades and rises 10")
    row("Tap", [C(CP, "ConduitHaptics.selectionClick();", n=1, after="void _userScrollToBottom() {"), C(CP, "_scrollToBottom(smooth: true, explicitNavigation: true);", n=1, after="void _userScrollToBottom() {")],
        "selection haptic, smooth scroll to the latest, following resumes",
        [S(MLV, "Haptics.shared.selection()"), S(MLV, "withAnimation(nil) {", n=1, after="private func jumpToLatest(")],
        "selection haptic, an instant jump to the latest message, following resumes",
        DEVIATION + "AK.AI scrolls the list without animation: an animated programmatic scroll locks up SwiftUI's lazy stack (4 of 5 sends hung the iPhone app in 27.1).")
    row("Label", [C(EN, '"scrollToBottom": "Scroll to Bottom",'), C(RU, '"scrollToBottom": "Прокрутить вниз",')], "Scroll to Bottom / Прокрутить вниз",
        [S(MLV, '.help(Text("Scroll to bottom"))'), xc("Scroll to bottom", "Прокрутить вниз")], "tooltip and accessibility label «Scroll to bottom» / «Прокрутить вниз»")
    row("Position per chat", [C(CP, "_savedScrollAnchors[id] = anchor;"), C(CP, "while (_savedScrollAnchors.length > 20) {"), C("lib/features/chat/widgets/chat_timeline_viewport.dart", "offsetWithinMessage: best.rect.top - insetY,")],
        "top visible message and the offset into it, for the last 20 chats, in memory",
        [S(MLV, "return ChatScrollMark(id: pick.id, offset: top - pick.frame.minY)"), S(STORE, "while scrollOrder.count > 20 {")],
        "top visible message and the offset into it, for the last 20 chats, in memory",
        DEVIATION + "A chat left at the bottom is not saved and reopens at the latest message (Andrei, 2026-12-10); Conduit restores the saved spot even then.")


def sidebar():
    section("Sidebar")
    header = rx(r"^\s*header$")
    searching = "if searching {"
    settings = "Button(action: onSettingsTap) {"
    row_fn = "private func row(_ conversation: Conversation, group: String, guide last: Bool? = nil) -> some View {"
    native_search = "if (nativeOnIOS26 && PlatformUiCapabilities.usesNativeIOS26) {"
    home = "private var newChatButton: some View {"
    clear = 'Image(systemName: "xmark.circle.fill")'
    section_header = "struct SidebarSectionHeader<Trailing: View>: View {"
    pinned_header = 'SidebarSectionHeader(title: String(localized: "Pinned"), first: !showsProjects, expanded: $showPinned)'
    recent_header = 'SidebarSectionHeader(title: String(localized: "Recent"), first: pinned.isEmpty && !showsProjects, expanded: $showRecent)'
    row("Background", [C(SP, "final surface = theme.surfaceBackground;"), C(SP, "final backgroundColor = context.conduitTheme.surfaceBackground;")],
        "surfaceBackground", S(SBV, ".background(Palette.sidebar.ignoresSafeArea())"), "`sidebar`, a shade darker than `background`",
        DEVIATION + "Ilya: the sidebar is a paper sheet beside the chat.")
    row("Header side insets", C(TB, "left: safePadding.left + Spacing.inputPadding,"), "16", S(SBV, ".padding(.horizontal, 16)", n=1, after=header), "16")
    row("Header vertical inset", [C(TB, "const double kConduitCupertinoToolbarHeight = 44;"), C(TB, "top: safePadding.top,")], "none: a 44 row from the safe-area top",
        [S(SBV, ".padding(.horizontal, 16)", n=1, after=header), S(SBV, "ScrollView {", n=1, after=header)], "none: the type(44) header row, then the list")
    row("Header gaps", [C(SP, "const SizedBox(width: Spacing.sm),", n=1), C(SIS, "spacing: 8,")], "8",
        [S(SBV, "HStack(spacing: 8) {", n=1), S(SBV, ".frame(maxWidth: .infinity)", n=1, after=home)], "8; the New chat button fills the space between the profile and search buttons")
    row("Profile button", [C(SUP, "const double _sidebarProfileAvatarSize = 36;"), C(SUP, "dimension: TouchTarget.minimum,"), C(SUP, "style: CNButtonStyle.glass,")],
        "avatar 36 in a 44 glass circle",
        [S(SBV, ".scaledFrame(width: Metrics.type(36), height: Metrics.type(36))"), S(SBV, ".scaledFrame(width: Metrics.control, height: Metrics.control)", n=1, after=settings),
         S(SBV, ".chromeSurface(Circle())", n=1, after=settings)], "type(36) in type(44), `chromeSurface(Circle())`")
    row("Monogram gradient", [C(SMA, "begin: Alignment.topCenter,"), C(SMA, "end: Alignment.bottomCenter,")], "top → bottom, monogramTop → monogramBottom",
        S(SBV, ".background(Circle().fill(LinearGradient(colors: [Palette.monogramTop, Palette.monogramBottom], startPoint: .top, endPoint: .bottom)))"), "top → bottom")
    row("Monogram text", [C(SMA, "fontSize: rect.height * 0.4,"), C(SMA, "fontWeight: FontWeight.w600,"), C(SMA, "foreground: Color(0xFFFFFFFF),", n=1)],
        "0.4 × diameter, w600, white", [S(SBV, ".appFont(size: Metrics.type(36 * 0.4), weight: .semibold)"), S(SBV, ".foregroundStyle(.white)", n=1, after=settings)], "0.4 × 36, semibold, white")
    row("Search and new chat buttons", [C(SIS, "key: const ValueKey<String>('sidebar-toolbar-actions'),"), C(SIS, "? ConduitToolbarActionCluster(")],
        "one glass capsule holding both (iOS 26)",
        [S(SBV, "searchButton", n=1, after=settings), S(SBV, ".chromeSurface(Circle())", n=2, after=settings), S(SBV, home),
         S(SBV, 'Text("New chat")', n=1, after=home), S(SBV, 'Image(systemName: "square.and.pencil")'), S(SBV, ".scaledFrame(height: Metrics.control)", n=1, after=home),
         S(SBV, ".background(Capsule().fill(LinearGradient(colors: [Palette.homeTop, Palette.homeBottom], startPoint: .top, endPoint: .bottom)))"),
         S(PAL, "static let homeTop = dynamic(0x9A416C, 0xA54D7D)"), S(PAL, "static let homeBottom = dynamic(0x7A2A52, 0x86385F)"), xc("New chat", "Новый чат")],
        "search in a glass circle at the trailing end; new chat is the wide capsule beside the profile button: square.and.pencil sidebar(17) "
        "and “New chat” / «Новый чат» sidebar(16) semibold in white on a purple gradient 0x9A416C → 0x7A2A52 / 0xA54D7D → 0x86385F, type(44) tall",
        DEVIATION + "Ilya: new chat is the sidebar's one wide brand button; Andrei: it is named for what it does, not «Главная».")
    row("Search field", [C(CC, "return AdaptiveNativeSearchBar("), C(CC, "height: TouchTarget.minimum,", n=1, after=native_search)],
        "system search bar, 44 tall (iOS 26)", [S(SBV, ".scaledFrame(height: Metrics.control)", n=1, after=searching), S(SBV, ".chromeSurface(Capsule())", n=1, after=searching)], "type(44) glass capsule")
    row("Search icon and text", [C(CC, "prefixIcon: Icon(CupertinoIcons.search, color: hintColor, size: 16),"), C(CC, "style: AppTypography.standard.copyWith(color: textColor),", n=1),
                                 apple("bodyMediumStyle", 16)],
        "icon 16 in iconSecondary, text 16 (Flutter field)", [S(SBV, ".appFont(size: Metrics.sidebar(16))", n=1, after=searching), S(SBV, ".appFont(size: Metrics.sidebar(16))", n=2, after=searching)],
        "icon sidebar(16) in `secondaryText`, text sidebar(16)")
    row("Search insets", [C(CC, "prefixInsets: const EdgeInsetsDirectional.fromSTEB(14, 0, 9, 0),"), C(CC, "suffixInsets: const EdgeInsetsDirectional.fromSTEB(0, 0, 10, 0),")],
        "14 before the icon, 9 to the text, 10 trailing",
        [S(SBV, ".padding(.leading, 14)", n=1, after=searching), S(SBV, ".padding(.trailing, 9)", n=1, after=searching), S(SBV, ".padding(.trailing, 10)", n=1, after=searching)],
        "14 before the icon, 9 to the text, 10 trailing")
    row("Search placeholder", [C(CC, "final hintColor = context.conduitTheme.iconSecondary;"), C(CC, "color: hintColor.withValues(alpha: 0.5),"),
                               C(EXT, "Color get iconSecondary => tokens.textSecondaryTone;")], "iconSecondary (= textSecondary) 50%",
        S(SBV, 'TextField("", text: $searchText, prompt: Text("Search").foregroundStyle(Palette.secondaryText.opacity(0.5)))'), "`secondaryText` 50%")
    row("Search clear button", C(CC, "itemColor: hintColor,"), "xmark_circle_fill in iconSecondary",
        S(SBV, ".foregroundStyle(Palette.secondaryText)", n=1, after=clear), "xmark.circle.fill in `secondaryText`")
    row("Row margin", [C(CT, "const double kConversationTileHorizontalGutter = Spacing.sm;"), C(CT, "top: 1,")], "8 × 1",
        [S(CHL, ".padding(.horizontal, 8)", n=1, after=row_fn), S(CHL, ".padding(.vertical, 1)", n=1, after=row_fn)], "8 × 1")
    row("Row padding", [C(CT, "const double kSidebarRowHorizontalPadding = Spacing.md;"), C(CT, "vertical: Spacing.sm,", n=1, after="minHeight: kConversationTileMinHeight,")],
        "16 × 8 (content at 24)", [S(CHL, ".padding(.horizontal, 16)", n=1, after=row_fn), S(CHL, ".padding(.vertical, TextScale.isMac ? 6 : 8)", n=1, after=row_fn)], "16 × 8; 16 × 6 on the Mac")
    row("Row min height", C(CT, "const double kConversationTileMinHeight = TouchTarget.minimum;"), "44", S(CHL, ".scaledFrame(minHeight: TextScale.isMac ? 0 : Metrics.control)", n=1, after=row_fn), "type(44); none on the Mac", DEVIATION + "Ilya: on the Mac sidebar rows take the height of their text.")
    row("Row radius", [C(CT, "borderRadius: BorderRadius.circular(AppBorderRadius.md),"), C(EXT, "static const double md = 12.0;")], "12",
        [S(CHL, "RoundedRectangle(cornerRadius: 12, style: .continuous)", n=1, after=row_fn), S(CHL, "RoundedRectangle(cornerRadius: 12, style: .continuous)", n=2, after=row_fn)], "12 continuous")
    row("Row selected", C(CT, ": (theme.isDark ? 0.13 : 0.08);"), "8% / 13%", S(CHL, ".fill(Palette.selection)", n=1, after=row_fn), "`selection` 8% / 13%, as Mail and ChatGPT fill the open row")
    row("Row pressed", C(CT, "? (theme.isDark ? 0.19 : 0.13)"), "13% / 19%", S(CHL, ".fill(Palette.pressed)"), "`pressed` 13% / 19%")
    row("Row title", [C(CT, "AppTypography.sidebarTitleStyle.copyWith(height: 1.4);"), C(EXT, "static TextStyle get sidebarTitleStyle => bodyLargeStyle;"),
                      C(CT, "fontWeight: unread ? FontWeight.w600 : FontWeight.w400,"), C(CT, "color: theme.textPrimary,", n=1, after="final textStyle = sidebarRowTitleLineStyle().copyWith(")],
        "17 w400, w600 unread, textPrimary, line 1.4",
        [S(CHL, ".appFont(size: Metrics.sidebar(17), weight: unread ? .semibold : .regular)"), S(CHL, ".foregroundStyle(Palette.text)", n=1, after="Text(conversation.name)")],
        "sidebar(17) regular, semibold unread, `text`")
    row("Row date", [C(CT, "style: AppTypography.titleMediumStyle.copyWith(", n=1, after="semanticsLabel: stamp.spoken,"), apple("titleMediumStyle", 15),
                     C(CT, "color: context.conduitTheme.textSecondary,"), C(CT, "fontFeatures: const [FontFeature.tabularFigures()],")],
        "15 textSecondary, tabular figures",
        [S(CHL, ".appFont(size: Metrics.sidebar(15))", n=1, after="Text(verbatim: RecencyStamp.text(conversation.updatedAt))"), S(CHL, ".monospacedDigit()", n=1, after="Text(verbatim: RecencyStamp.text(conversation.updatedAt))")],
        "sidebar(15) `secondaryText`, monospaced digits")
    row("Working chat", [C(CT, "} else if (isLoading || isGenerating) {"), C(CT, "child: AdaptiveProgressIndicator(", n=1, after="} else if (isLoading || isGenerating) {"),
                         C(CT, "width: IconSize.sm,", n=1, after="} else if (isLoading || isGenerating) {")],
        "a 16 spinner in place of the date while the server generates",
        [S(CHL, "let status: ChatStatus = state == .working ? .working : (state == .background ? .background : (unread ? .ready : .idle))"), S(CHL, ".scaledFrame(width: Metrics.sidebar(14), height: Metrics.sidebar(14))"),
         S(CHL, "PulsingMark(pulsing: !reduceMotion)"), S(CHL, "animation.toValue = 0.35"), S(CHL, "static let duration: CFTimeInterval = 0.6"), S(STORE, "func activity(for conversation: Conversation) -> Activity {")],
        "the AK.AI mark sidebar(14) before the title, pulsing (opacity 1 → 0.35 and back, 0.6 s each way, run by Core Animation; still under Reduce Motion), "
        "while the chat has a running run (the server's `runs` or the device's own); the date stays",
        DEVIATION + "Ilya: a working chat shows the app's mark instead of a spinner; nothing in the row is redrawn per frame.")
    row("Chat waiting for an answer", [C(CT, "if (isAwaitingApproval && !isLoading) {"), C(CT, "Platform.isIOS", n=1, after="if (isAwaitingApproval && !isLoading) {"),
                                       C(CT, "color: theme.warning,", n=1, after="if (isAwaitingApproval && !isLoading) {"), C(CT, "size: IconSize.sm,", n=1, after="if (isAwaitingApproval && !isLoading) {")],
        "hand_raised_fill 16 in warning, in place of the spinner while a tool call waits for approval",
        [S(CHL, "case .waiting:", n=1, after=row_fn), S(CHL, 'Image(systemName: "hand.raised.fill")'), S(CHL, ".foregroundStyle(Palette.warning)", n=1, after=(row_fn, "case .waiting:")), S(CHL, ".appFont(size: Metrics.sidebar(16))", n=1, after=(row_fn, "case .waiting:"))],
        "hand.raised.fill sidebar(16) in `warning`, in place of the spinner while a run waits on an approval card or a question")
    row("Queued chat", None, "— (no chat-level queued state)",
        [S(CHL, "case .queued:", n=1, after=row_fn), S(CHL, 'Image(systemName: "clock")', n=1, after=(row_fn, "case .queued:")), S(CHL, ".foregroundStyle(Palette.secondaryText)", n=1, after=(row_fn, "case .queued:")),
         S(CHL, ".appFont(size: Metrics.sidebar(15))", n=1, after=(row_fn, "case .queued:")), S(STORE, "return .queued", n=1, after="func activity(for conversation: Conversation) -> Activity {")],
        "clock sidebar(15) in `secondaryText` in a sidebar(16) box in place of the date while every run of the chat is queued",
        DEVIATION + "Andrei: a chat waiting for a free place among the person's four chats must show that it waits; it takes the clock of the queued caption instead of a spinner.")
    row("Working labels", [C(EN, '"chatWaitingForApproval": "Waiting for approval",'), C(RU, '"chatWaitingForApproval": "Ожидает подтверждения",')],
        "spoken and tooltip: “Waiting for approval” / «Ожидает подтверждения»",
        [S(CHL, '.accessibilityValue(state == .idle && unread ? Text("Unread") : activityLabel(state))'), xc("Claude is working", "Claude работает"), xc("Waiting for your answer", "Ждёт вашего ответа"), xc("Queued", "В очереди")],
        "the row's value (and the tooltips of the waiting and queued glyphs): “Claude is working” / «Claude работает», “Waiting for your answer” / «Ждёт вашего ответа», “Queued” / «В очереди»",
        DEVIATION + "Claude's questions wait on the same mark, so the label names an answer, not an approval; the spinner gets a spoken label too.")
    row("Unread dot", [C(CT, "const double kSidebarUnreadDotDiameter = 8;"), C(CT, "color: theme.textPrimary,", n=1, after="key: const ValueKey<String>('conversation-unread-indicator'),"),
                       C(CT, "if (unread) ...[unreadDot, const SizedBox(width: Spacing.sm)],")],
        "8, textPrimary, 8 before the title", [S(CHL, ".fill(Palette.success)"), S(CHL, ".scaledFrame(width: Metrics.sidebar(8), height: Metrics.sidebar(8))"),
                                              S(CHL, "HStack(spacing: 8) {", n=1, after=row_fn)],
        "sidebar(8) in `success` green, 8 before the title; only unread and working rows carry a mark, so other titles keep their place",
        DEVIATION + "Ilya: a finished chat not yet read is marked green.")
    row("Pin", [C(CT, "Platform.isIOS ? CupertinoIcons.pin_fill : Icons.push_pin_rounded,"), C(CT, "size: IconSize.sm - 2,"), C(CT, "color: theme.textSecondary,", n=1, after="if (pinned) {"),
                C(CD, "showPinnedIndicator: false,")],
        "pin_fill 14, textSecondary; left out on the rows of Pinned, whose header says it",
        [S(CHL, pinned_header)], "no pin on rows: every pinned chat sits under Pinned")
    row("Title to trailing items", C(CT, "const SizedBox(width: Spacing.sm),", n=1, after="if (pinned) {"), "8",
        [S(CHL, ".frame(maxWidth: .infinity, alignment: .leading)", n=1, after=row_fn), S(CHL, "HStack(spacing: 8) {", n=1, after=row_fn)], "8: the title fills the row, HStack spacing 8")
    row("Section header", [C(SSH, "AppTypography.titleMediumStyle.copyWith("), apple("titleMediumStyle", 15), C(SSH, "fontWeight: FontWeight.w600,")],
        "15 w600", S(CHL, ".appFont(size: Metrics.sidebar(15), weight: .semibold)", n=1, after="Text(verbatim: title)"), "sidebar(15) semibold")
    row("Section header colour", [C(SSH, "if (!theme.isDark) return theme.textSecondary;"), C(SSH, "Color.lerp(theme.textSecondary, page, _kDarkSectionHeaderQuieting)!,")],
        "0xFF6E6E73 / 0xFF818187, title and chevron", S(CHL, ".foregroundStyle(Palette.sectionHeader)"), "`sectionHeader` 0x6E6E73 / 0x818187, title and chevron")
    row("Section header spacing", [C(SSH, "const double kSidebarFirstSectionTopSpacing = Spacing.md;"), C(SSH, "const double kSidebarSectionTopSpacing = 20;"),
                                   C(SSH, "const double kSidebarSectionHeaderBottomSpacing = Spacing.xs;")],
        "top 16 first, 20 others; bottom 4", [S(CHL, "first ? 16 : 20"), S(CHL, ".padding(.top, top)", n=1, after=section_header), S(CHL, ".padding(.bottom, 4)", n=1, after=section_header)], "top 16 first, 20 others; bottom 4")
    row("Section header inset", [C(SSH, "const double kSidebarSectionHeaderInset = Spacing.md;"), C(SSH, "MediaQuery.textScalerOf(context).scale(IconSize.listItem),"),
                                 C(SSH, "const SizedBox(width: Spacing.xxs),")],
        "16 on both sides, then a 20 chevron column (empty when the section can't collapse) and 2: title at 38",
        [S(CHL, ".padding(.horizontal, 16)", n=1, after=section_header), S(CHL, ".scaledFrame(width: Metrics.sidebar(20))"), S(CHL, "HStack(spacing: 2) {")],
        "16 on both sides, then a sidebar(20) chevron column and 2: title at 38")
    row("Chat list grouping", [C(CD, "title: AppLocalizations.of(context)!.pinned,"), C(CD, "title: AppLocalizations.of(context)!.recent,"), C(CD, "if (pinned.isEmpty) return const <Widget>[];")],
        "Pinned, Folders, Recent; each only when it has chats",
        [S(CHL, "if showsProjects {"), S(CHL, pinned_header), S(CHL, recent_header), S(CHL, "if !pinned.isEmpty {"), S(CHL, "if !recent.isEmpty {"),
         S(CHL, "conversations.filter { $0.pinned && !inProject($0) }"), S(CHL, "conversations.filter { !$0.pinned && !inProject($0) }")],
        "Projects (when the server has them), then Pinned and Recent, each only when it has chats; a chat in a project sits under its project only, and search lists it again",
        DEVIATION + "Andrei: projects come first, above the chat sections; Conduit puts Folders between Pinned and Recent. AK.AI's projects stand in for Conduit's folders.")
    row("Section: Pinned", [C(EN, '"pinned": "Pinned",'), C(RU, '"pinned": "Закреплено",')], "“Pinned” / «Закреплено»",
        [S(CHL, pinned_header), xc("Pinned", "Закреплено")], "“Pinned” / «Закреплено»")
    row("Section: Recent", [C(EN, '"recent": "Recent",'), C(RU, '"recent": "Недавние",')], "“Recent” / «Недавние»",
        [S(CHL, recent_header), xc("Recent", "Недавние")], "“Recent” / «Недавние»")
    row("Section collapse", [C(DSN, "return PreferencesStore.getBool(PreferenceKeys.drawerShowPinned) ?? true;"), C(DSN, "return PreferencesStore.getBool(PreferenceKeys.drawerShowRecent) ?? true;"),
                             C(SSH, "onTap: _toggle,")],
        "open by default, remembered across launches; the whole header toggles",
        [S(CHL, '@AppStorage("sidebar.showPinned") private var showPinned = true'), S(CHL, '@AppStorage("sidebar.showRecent") private var showRecent = true'),
         S(CHL, ".contentShape(Rectangle())", n=1, after=section_header)],
        "open by default, remembered across launches; the whole header toggles")
    row("Section chevron", [C(SSH, "const double _kSectionChevronWidthPerPoint = 0.917;"), C(SSH, "strokeWidth: fontSize * _kSectionChevronStrokePerPoint,"),
                            C(SSH, "color: style.color ?? theme.iconSecondary,")],
        "SF chevron.down as drawn at the header's 15 pt semibold (13.75 wide), painted in the header tone",
        [S(CHL, 'Image(systemName: "chevron.down")'), S(CHL, ".appFont(size: Metrics.sidebar(15), weight: .semibold)", n=1, after=section_header)],
        "chevron.down sidebar(15) semibold in `sectionHeader`", "Conduit paints the symbol's outline; AK.AI draws the symbol.")
    row("Chevron turn", [C(SSH, "turns: expanded ? 0 : closedTurns,"), C(SSH, ": -0.25;"), C(SSH, "duration: context.motionDuration(AnimationDuration.fast),"),
                         C(SSH, "curve: Curves.easeOutCubic,"), C(EXT, "static const Duration fast = Duration(milliseconds: 200);")],
        "down when open, −90° (toward the trailing edge) when closed, 200 ms easeOutCubic",
        [S(CHL, ".rotationEffect(.degrees(expanded ? 0 : -90))"), S(CHL, "withAnimation(.easeOut(duration: 0.2)) {", n=1, after=section_header)],
        "down when open, −90° when closed, 200 ms easeOut")
    row("Toggle haptic", C(SSH, "ConduitHaptics.selectionClick();"), "selection click",
        [S(CHL, "Haptics.shared.selection()", n=1, after=section_header), S(HAP, "UISelectionFeedbackGenerator().selectionChanged()")], "selection click")


def sidebar_projects():
    section("Projects in the sidebar")
    project_fn = "private func projectRow(_ project: HubProject) -> some View {"
    folder_fn = "Widget _buildFolderHeader({"
    plus = 'Image(systemName: "plus")'
    disclosure = "icon: sidebarSectionDisclosureIcon(isExpanded),"
    guide = "row(conversation, group: project.id, guide: !more && index == items.count - 1)"
    chat_fn = "private func row(_ conversation: Conversation, group: String, guide last: Bool? = nil) -> some View {"
    section_header = "struct SidebarSectionHeader<Trailing: View>: View {"
    row("Section", [C(CD, "title: l10n.folders,"), C(CD, "isExpanded: collapsible ? ref.watch(showFoldersProvider) : null,"), C(EN, '"folders": "Folders",')],
        "Folders, with New Folder at the trailing end; no chevron while there are no folders",
        [S(CHL, 'SidebarSectionHeader(title: String(localized: "Projects"), first: true, expanded: $showProjects, collapsible: !list.isEmpty && !isSearching) {'),
         S(CHL, '@AppStorage("sidebar.showProjects") private var showProjects = true'), xc("Projects", "Проекты")],
        "“Projects” / «Проекты», with + at the trailing end; no chevron while there are no projects or while searching; open state remembered",
        "Shown only when the server says `hub_projects`.")
    row("New button", [C(CD, "? CupertinoIcons.folder_badge_plus"), C(CD, "iconColor: theme.iconSecondary,", n=1, after="tooltip: l10n.newFolder,"),
                       C(CD, "isCompact: true,", n=1, after="tooltip: l10n.newFolder,")],
        "folder_badge_plus in iconSecondary, a compact icon button",
        [S(CHL, plus), S(CHL, ".foregroundStyle(Palette.secondaryText)", n=1, after=plus), S(CHL, ".scaledFrame(width: Metrics.control, height: Metrics.control)", n=1, after=plus),
         xc("New project", "Новый проект")],
        "plus sidebar(17) medium in `secondaryText`, a type(44) square; tooltip and label “New project” / «Новый проект»",
        DEVIATION + "Andrei asked for a «+».")
    row("Header trailing control", [C(SSH, "end: kSidebarRowContentInset,"), C(SSH, "width: TouchTarget.minimum,", n=1, after="end: kSidebarRowContentInset,"),
                                    C(SSH, "(topSpacing - kSidebarSectionHeaderBottomSpacing) / 2,"), C(SSH, "TouchTarget.minimum +")],
        "44 wide at the rows' content inset (24), the header's full height, drawn down onto the title's line; the title leaves room for it",
        [S(CHL, ".padding(.trailing, 24)", n=1, after=section_header), S(CHL, ".padding(.top, top - 4)"), S(CHL, ".frame(maxHeight: .infinity)", n=1, after=section_header),
         S(CHL, ".padding(.trailing, hasTrailing ? 8 + Metrics.control + 24 - 16 : 0)")],
        "type(44) wide at 24 from the edge, the header's full height, moved down by half of top − 4; the title leaves 8 + 44 + 24 − 16")
    row("Project row", [C(CD, "constraints: const BoxConstraints(minHeight: TouchTarget.listItem),", n=1, after=folder_fn), C(EXT, "static const double listItem = 48.0;"),
                        C(CD, "horizontal: kSidebarRowHorizontalPadding,", n=1, after=folder_fn), C(CD, "vertical: Spacing.xxs,", n=1, after=folder_fn)],
        "min height 48, padding 16 × 2, on the chat row's tile",
        [S(CHL, ".scaledFrame(minHeight: TextScale.isMac ? 0 : Metrics.type(48))"), S(CHL, ".padding(.horizontal, 16)", n=1, after=project_fn), S(CHL, ".padding(.vertical, TextScale.isMac ? 6 : 2)", n=1, after=project_fn),
         S(CHL, ".padding(.horizontal, 8)", n=1, after=project_fn), S(CHL, ".padding(.vertical, 1)", n=1, after=project_fn), S(CHL, ".buttonStyle(SidebarRowStyle())", n=1, after=project_fn)],
        "min height type(48), padding 16 × 2; on the Mac no min height, padding 16 × 6; in the chat row's 8 × 1 margin, with its selected and pressed fills", DEVIATION + "Ilya: on the Mac sidebar rows take the height of their text.")
    row("Project icon", [C(FIC, "? (Platform.isIOS ? CupertinoIcons.folder_open : Icons.folder_open)"), C(CD, "size: IconSize.listItem,", n=1, after=folder_fn),
                         C(CD, "? theme.iconPrimary", n=1, after=folder_fn), C(CD, ": theme.iconSecondary,", n=1, after=folder_fn), C(CD, "const SizedBox(width: Spacing.sm),", n=1, after=folder_fn)],
        "folder 20 (open folder while expanded), iconPrimary while its page is open, iconSecondary otherwise; 8 to the name",
        [S(CHL, 'Image(systemName: "folder")', n=1, after=project_fn), S(CHL, ".appFont(size: Metrics.sidebar(20))", n=1, after=project_fn),
         S(CHL, ".foregroundStyle(selected ? Palette.text : Palette.secondaryText)", n=1, after=project_fn), S(CHL, "HStack(spacing: 8) {", n=1, after=project_fn)],
        "folder sidebar(20) in a sidebar(22) column, `text` while its screen is open, `secondaryText` otherwise; 8 to the name",
        DEVIATION + "SF Symbols has no open folder, so the icon stays closed; the chevron shows the state.")
    row("Project name", [C(CD, "style: AppTypography.sidebarTitleStyle.copyWith(", n=1, after=folder_fn), C(CD, ": theme.textSecondary,", n=1, after=folder_fn),
                         C(CD, "? FontWeight.w600", n=1, after=folder_fn)],
        "17, textPrimary w600 while its page is open, textSecondary w400 otherwise",
        [S(CHL, ".appFont(size: Metrics.sidebar(17), weight: selected ? .semibold : .regular)"), S(CHL, ".foregroundStyle(selected ? Palette.text : Palette.secondaryText)", n=2, after=project_fn)],
        "sidebar(17), `text` semibold while its screen is open, `secondaryText` regular otherwise")
    row("Disclosure", [C(CD, disclosure), C(CD, "? CupertinoIcons.chevron_down", n=1), C(CD, "iconColor: theme.iconSecondary,", n=1, after=disclosure),
                       C(CD, "ConduitHaptics.selectionClick();", n=1, after=disclosure)],
        "chevron_right, chevron_down when open, in iconSecondary, its own compact button at the row's end; selection click",
        [S(CHL, 'Image(systemName: "chevron.right")'), S(CHL, ".rotationEffect(.degrees(open ? 90 : 0))"), S(CHL, ".foregroundStyle(Palette.secondaryText)", n=1, after='Image(systemName: "chevron.right")'),
         S(CHL, ".scaledFrame(width: Metrics.control, height: Metrics.control)", n=1, after='Image(systemName: "chevron.right")'), S(CHL, "Haptics.shared.selection()", n=1, after=project_fn),
         xc("Show chats", "Показать чаты"), xc("Hide chats", "Скрыть чаты")],
        "chevron.right sidebar(15) semibold in `secondaryText`, turned 90° when open, a type(44) button at the row's end; selection click; hint “Show chats” / «Показать чаты», “Hide chats” / «Скрыть чаты»",
        DEVIATION + "Shown only while the project has chats: its instructions, skills, folders and files live on its screen, not in the tree.")
    row("Tree guides", [C(FTC, "const double folderTreeSegmentWidth = 15;"), C(FTC, "const double folderTreeGuideStrokeWidth = 1.25;"), C(FTG, "sidebarTheme.foreground.withValues(alpha: 0.30),", n=1),
                        C(FTG, "..strokeCap = StrokeCap.square", n=1), C(FTC, "final branchX = (ancestorHasMoreSiblings.length * seg) + (seg / 2);"),
                        C(CD, "guideInset: kConversationTileHorizontalGutter,", n=1, after=folder_fn)],
        "segments of 15, stroke 1.25 with a square cap in foreground 30%, 8 in from the edge; each chat: down from the top to its middle, across to the row, on down while more chats follow",
        [S(CHL, "static let segment: CGFloat = 15"), S(CHL, "static let lineWidth: CGFloat = 1.25"), S(PAL, "static let treeGuide = ink(0.3, 0.3)"),
         S(CHL, "lineCap: .square", n=1, after=chat_fn), S(CHL, "let x = rect.minX + Self.segment + Self.segment / 2"), S(CHL, ".padding(.leading, 8)", n=1, after=chat_fn), S(CHL, "if !last {")],
        "a 30 column (two segments of 15), stroke 1.25 with a square cap in `treeGuide` (`text` 30%), 8 in from the edge; the same branch at 22.5")
    row("Chats under a project", None, "— (every chat of the folder)",
        [S(CHL, "static let projectChats = 5"), S(CHL, "var items = Array(all.prefix(Self.projectChats))"), S(CHL, 'Text("All chats")', n=1, after="private func allChatsRow(_ project: HubProject, count: Int) -> some View {"), S(CHL, "Button(action: { projects.onOpen(project) }) {", n=1, after="private func allChatsRow(_ project: HubProject, count: Int) -> some View {"),
         xc("All chats", "Все чаты")],
        "the 5 latest, plus the open chat when it is older; below them “All chats” / «Все чаты» with the project's chat count in `secondaryText`, on the last branch of the tree, opens the project's screen with the full list",
        DEVIATION + "Andrei: as in ChatGPT's sidebar projects.")
    row("Tree spacing", [C(CD, "slivers.add(const SliverToBoxAdapter(child: SizedBox(height: Spacing.xs)));"),
                         C(CD, "const SliverToBoxAdapter(child: SizedBox(height: Spacing.sm)),", n=1, after="} else if (conversations.isNotEmpty) {")],
        "4 under the folder row, 8 after its chats",
        [S(CHL, ".padding(.bottom, 4)", n=1, after=project_fn), S(CHL, ".frame(height: 8)", n=1, after=guide)],
        "4 under the project row, 8 after its chats")
    row("Open folders", C(CD, "final expandedMap = ref.watch(expandedFoldersProvider);"), "each folder's open state kept",
        [S(CHL, '@AppStorage("sidebar.openProjects") private var openProjects = ""'), S(CHL, "setOpen(id, true)")],
        "each project's open state remembered across launches; a chat opened in a project opens its project")


def recency():
    section("Recency stamps")
    row("Stamp: today", [C(RS, "if (days <= 0) return RecencyStampKind.time;"), C(RST, "(use24HourTime ? DateFormat.Hm(verified) : DateFormat.jm(verified))")],
        "time, 12/24 h per system", S(CHL, "return date.formatted(date: .omitted, time: .shortened)"), "time, short")
    row("Stamp: yesterday", [C(RS, "if (days == 1) return RecencyStampKind.yesterday;"), C(RST, "return RecencyStamp(text: l10n.yesterday, spoken: l10n.yesterday);")],
        "l10n `yesterday`", [S(CHL, "if calendar.isDateInYesterday(date) {"), S(CHL, 'return String(localized: "Yesterday")')], "“Yesterday”")
    row("Stamp: 2–6 days", [C(RS, "if (days < 7) return RecencyStampKind.weekday;"), C(RST, "DateFormat('cccc', verified).format(zoned),")],
        "stand-alone weekday, first letter capitalised",
        [S(CHL, "if days(from: date, to: now) < 7 {"), S(CHL, "return date.formatted(.dateTime.weekday(.wide).locale(AppLanguage.locale)).capitalizedFirst")], "wide weekday, first letter capitalised")
    row("Stamp: older", [C(RS, "return RecencyStampKind.date;"), C(RST, ").dateSymbols.DATEFORMATS[3];")], "locale short date (11/2/26, 02.11.26)",
        S(CHL, "return date.formatted(.dateTime.day().month(.defaultDigits).year(.twoDigits))"), "day, numeric month, two-digit year")
    row("Capitalisation", C(RST, "final text = capitalizeFirstLetter("), "first letter",
        S(CHL, "prefix(1).uppercased() + dropFirst()"), "first letter")


def mac():
    section("Mac")
    row("Sidebar width", [C(SL, "const double minimumSidebarTabletWidth = 320.0;"), C(SL, "const double defaultSidebarTabletWidth = 320.0;"), C(SL, "const double maximumSidebarTabletWidth = 480.0;")],
        "320 … 480, default 320", S(MAC, ".navigationSplitViewColumnWidth(min: 320, ideal: 320, max: 480)"), "320 … 480, ideal 320")
    row("Toolbar", C(TB, "Widget buildConduitAdaptiveToolbarPillSurface({"), "glass model pill and the action cluster in the bar",
        [S(MAC, "ToolbarItem(placement: .primaryAction) {"), S(OMV, 'Label("More", systemImage: "ellipsis")'), S(OMV, ".menuIndicator(.hidden)"),
         S(MAC, ".toolbar(removing: .sidebarToggle)"), S(MAC, 'Label("Chats", systemImage: "sidebar.left")'),
         S(MAC, ".controlSize(.large)", n=1), S(MAC, ".controlSize(.large)", n=2)],
        "the sidebar button (in the sidebar column, after the window controls) and «···», the chat menu, while a chat is open: "
        "system toolbar items at the large control size, glass circles about 33 × 35",
        DEVIATION + "Andrei: no model pill, title or new-chat button in the Mac toolbar; new chat is in the sidebar, the model picker in the composer. "
        "The large size keeps both buttons round, like Finder's single toolbar buttons; at the regular size macOS 26 draws a SwiftUI toolbar item "
        "as a pill only as wide as its glyph. The sidebar button replaces the split view's own toggle and sits where Claude's does.")
    row("New chat shortcut", None, "—", S(MAC, '.keyboardShortcut(KeyEquivalent("n"), modifiers: .command)'), "⌘N, without a toolbar button")
    row("Chat title", [C(TB, "const double _kConduitTitledPillTitleSize = 15;"), C(TB, "fontWeight: FontWeight.w600,", n=1, after="TextStyle _titledPillTitleStyle(TextStyle base, double size) => base.copyWith(")],
        "15 w600, inside the pill, only when scrolled", None, "—", DEVIATION + "Andrei: no chat title in the Mac toolbar.")
    row("Composer bottom gap", [C(CP, ": const EdgeInsets.only(bottom: Spacing.sm),")], "max(safe area, 8): 8 without a safe area",
        S(MAC, ".padding(.bottom, 8)", n=1, after=rx(r"^\s*composer$")), "8")


def phone_drawer():
    section("Phone drawer")
    row("Drawer kind", [C(DSP, "? 0.84"), C(DSP, "roundPushedContent: sliding,"), C(SETS, "get<bool>(PreferenceKeys.slidingSidebarEnabled) ?? false,")],
        "sliding drawer (0.84 of the width, rounded pushed content) when the Sliding sidebar setting is on; off by default, when the sidebar takes the full width",
        S(SBM, "init(fraction: CGFloat = 0.84,"), "always the sliding drawer",
        DEVIATION + "AK.AI always uses Conduit's opt-in sliding drawer.")
    row("Width", [C(RDL, "return (w * widget.maxFraction).clamp(maximum.clamp(0.0, 280.0), maximum);"), C(RDL, ": (w - 48.0).clamp(0.0, 520.0);")],
        "0.84 × width, kept within 280 … min(width − 48, 520)", S(SBM, "(view.bounds.width * fraction).rounded()"), "0.84 × width, rounded, no limits",
        "The same on every phone 375 pt and wider.")
    row("Push", [C(RDL, "final dx = (widget.pushContent ? _panelWidth * t : 0.0)"), C(RDL, "left: -_panelWidth * (1.0 - t),"), C(DSP, "contentScaleDelta: 0.0,")],
        "the chat moves right by the drawer's width, unscaled, as the drawer slides in from the leading edge",
        [S(SBM, "chat.transform = CGAffineTransform(translationX: position, y: 0)"), S(SBM, "sidebarHost.view.center = CGPoint(x: width / 2, y: bounds.midY)")],
        "the chat moves right by the drawer's width, unscaled, in one piece; the drawer stays still underneath and is uncovered",
        DEVIATION + "Andrei: the whole chat slides as one piece and uncovers the sidebar underneath, like the ChatGPT and Claude iPhone apps.")
    row("Corner radius", [C(RDL, "static const double _kPushedContentCornerRadius = 36.0;"), C(RDL, "return fillsScreen ? device : _kPushedContentCornerRadius;"),
                          C(RDL, "radius: cornerRadius * t,")],
        "the display's own corner radius when the app fills the screen, else 36; × progress", S(SBM, "let radius = 36 * progress"), "36 × progress",
        DEVIATION + "iOS has no public API for the display's corner radius; 36 everywhere.")
    row("Veil", [C(RDL, "static const double _kPushedContentVeilOpacity = 0.5;"), C(RDL, "static const double _kPushedContentVeilTone = 0.16;"),
                 C(RDL, "theme.surfaceBackground,", n=1, after="final veil = Color.lerp(")],
        "lerp(surfaceBackground → textPrimary, 0.16) = 0xFFD6D6D6 / 0xFF262626 at 0.5 × progress",
        [S(SBM, "Palette.dynamic(0xD6D6D6, 0x262626)"), S(SBM, "dim.alpha = 0.5 * progress")], "0xD6D6D6 / 0x262626 at 0.5 × progress",
        "0xFF × 0.84 = 0xD6; 0xEC × 0.16 = 0x26.")
    row("Edge line", [C(RDL, "static const double _kPushedContentEdgeOpacity = 0.12;"), C(RDL, "static const double _kPushedContentEdgeWidth = 1.0;")],
        "textPrimary 12% × progress, 1 wide", [S(SBM, "edge.layer.borderWidth = 1"), S(SBM, "UIColor(Palette.text).withAlphaComponent(0.12)"), S(SBM, "edge.alpha = progress")], "`text` 12% × progress, 1 wide")
    row("Spring", [C(RDL, "stiffness: 600.0,"), C(RDL, "damping: 44.0,")], "mass 1, stiffness 600, damping 44, for every open and close",
        [S(SBM, "mass: 1,"), S(SBM, "static let stiffness: CGFloat = 600"), S(SBM, "static let damping: CGFloat = 44"),
         S(SBM, "initialVelocity: CGVector(dx: velocity / slowMotion, dy: 0)")],
        "mass 1, stiffness 600, damping 44 for every open and close: one UIKit spring moves the chat, veil and edge together and starts at the finger's speed")
    row("Open gesture", [C(DSP, "edgeFraction: isTablet ? 0.36 : 1.0,"), C(RDL, "static const double _kDrawerEdgeDragWidth = 20.0;"),
                         C(RDL, "_kDrawerEdgeDragWidth + MediaQuery.paddingOf(context).left;")],
        "a rightward drag anywhere on the chat, except over editable text and horizontal scrollers; the leading 20 (+ safe inset) also wins over vertical scrolling",
        [S(SBM, "guard abs(movement.x) > abs(movement.y) * 1.2 else { return false }"), S(SBM, "if current is UITextView || current is UITextField {"),
         S(SBM, "if let scroll = current as? UIScrollView, scroll.canScrollHorizontally(followingFinger: movement.x) {")],
        "a mostly horizontal rightward drag anywhere on the chat, except over editable text and horizontal scrollers that can still scroll that way",
        "No separate 20 pt edge strip: a mostly horizontal drag wins over vertical scrolling anywhere.")
    row("Release", [C(DSP, "settleFraction: 0.06,"), C(RDL, "final endpoint = vMag > 300.0")],
        "flings faster than 300 pt/s go their way; otherwise open past 6% of the width, closed below",
        [S(SBM, "static let flickVelocity: CGFloat = 300"), S(SBM, "return position > width / 2")],
        "flings of 300 pt/s or more go their way; otherwise it settles to the nearer side, open past half the width",
        DEVIATION + "Half the width instead of 6%, so a slow short drag springs back instead of opening the drawer.")
    row("Tap to close", C(RDL, "onTap: close,"), "a tap on the pushed chat closes", [S(SBM, "dim.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(dimTapped)))"), S(SBM, "settle(open: false, velocity: 0, notify: true)", n=1, after="@objc private func dimTapped() {")], "the same")
    row("Haptic", [C(DSP, "settleHaptics: sliding,"), C(RDL, "if (widget.settleHaptics) unawaited(ConduitHaptics.lightImpact());")],
        "light impact when the drawer lands open or closed, however it got there",
        [S(SBM, "if changed {"), S(SBM, "Haptics.shared.lightTap()")], "light tap whenever the drawer opens or closes")


def prompt_cards():
    section("Prompt cards")
    banner = "struct ClaudeBannerView: View {"
    card_shadow = "static List<BoxShadow> card(BuildContext context) => _shadow("
    row("Surface", [C(CPS, "padding: const EdgeInsets.all(Spacing.md),"), C(CPS, "color: theme.surfaceBackground,"),
                    C(CPS, "borderRadius: BorderRadius.circular(AppBorderRadius.card),"), C(EXT, "static const double card = 16.0;"),
                    C(CPS, "border: Border.all(color: theme.cardBorder),")],
        "ComposerPromptSurface: padding 16, surfaceBackground, radius 16, cardBorder 1",
        [S(UAV, ".padding(16)"), S(UAV, ".background(Palette.background, in: RoundedRectangle(cornerRadius: 16, style: .continuous))"),
         S(UAV, ".stroke(Palette.border, lineWidth: 1)")],
        "`promptCardSurface()`: padding 16, `background`, radius 16 continuous, `border` 1",
        "Conduit's surface for approval and question cards over the composer.")
    row("Shadow", [C(CPS, "boxShadow: ConduitShadows.card(context),"), C(EXT, "opacity: 0.06,", n=1, after=card_shadow), C(EXT, "blurRadius: 12,", n=1, after=card_shadow),
                   C(EXT, "offset: const Offset(0, 3),", n=1, after=card_shadow), C(EXT, "final Color base = tokens.overlayStrong.withValues(alpha: 1.0);"),
                   gen("overlayStrong", "52000000"), gen("overlayStrong", "5CECECEC", True)],
        "overlayStrong at full alpha (black / 0xECECEC) at 6%, blur 12, y 3",
        S(UAV, ".shadow(color: Palette.dynamic(0x000000, 0xECECEC).opacity(0.06), radius: 6, x: 0, y: 3)"), "black / 0xECECEC 6%, radius 6, y 3",
        "Flutter blurRadius 12 → SwiftUI radius 6.")
    row("Title", [C(HAC, "style: AppTypography.standard.copyWith(", n=1), C(HAC, "fontWeight: FontWeight.w600,", n=1), C(EXT, "static TextStyle get standard => bodyMediumStyle;"),
                  apple("bodyMediumStyle", 16)],
        "standard (bodyMedium 16) w600, textPrimary",
        [S(UAV, ".appFont(size: Metrics.type(16), weight: .semibold)", n=1, after=banner), S(UAV, ".foregroundStyle(Palette.text)", n=1, after=banner)],
        "type(16) semibold `text`")
    row("Text", [C(HAC, "const SizedBox(height: Spacing.xs),", n=1), C(HAC, "style: AppTypography.bodySmallStyle.copyWith("), C(HAC, "color: theme.textSecondary,")],
        "4 below the title, bodySmall 13 textSecondary",
        [S(UAV, "VStack(alignment: .leading, spacing: 4) {"), S(UAV, ".appFont(size: Metrics.type(13))"), S(UAV, ".foregroundStyle(Palette.secondaryText)", n=1, after=banner)],
        "4 below the title, type(13) `secondaryText`")
    row("Action button", [C(HAC, "const SizedBox(height: Spacing.md),"), C(CC, "final height = isCompact ? TouchTarget.minimum : TouchTarget.comfortable;"),
                          C(CC, "final horizontalPadding = isCompact ? Spacing.md : Spacing.buttonPadding;", n=1, after="class ConduitButton extends StatelessWidget {"),
                          C(CC, "fontWeight: FontWeight.w600,", n=1, after="final textStyle = AppTypography.standard.copyWith("),
                          C(CC, ": AdaptiveButtonStyle.prominentGlass", n=1, after="final textStyle = AppTypography.standard.copyWith(")],
        "16 below the text; compact ConduitButton: 44 pill, 16 side padding, 16 w600, buttonPrimary / buttonPrimaryText, prominent glass on iOS 26",
        [S(UAV, ".padding(.top, 12)"), S(UAV, ".padding(.horizontal, 16)", n=1, after="Text(actionTitle)"), S(UAV, ".scaledFrame(height: Metrics.control)"),
         S(UAV, ".modifier(ProminentCapsule())"), S(UAV, "content.glassEffect(.regular.tint(Palette.primary).interactive(), in: Capsule())")],
        "12 + the stack's 4 = 16 below the text; type(44) capsule, 16 side padding, type(16) semibold `onPrimary`; `primary`-tinted glass on iOS 26, solid `primary` before and on the Mac")
    row("Placement", [C(MCI, "padding: const EdgeInsets.only(bottom: Spacing.xs),", n=1, after="if (widget.attachedOverlay != null)")],
        "inside the composer column, 4 above the shell",
        [S(IOS, "VStack(spacing: 8) {", n=1, after=".safeAreaInset(edge: .bottom, spacing: 0) {"), S(IOS, ".padding(.bottom, -4)", n=2), S(UAV, ".padding(.horizontal, 16)", n=2, after=banner)],
        "4 above the composer (the stack's 8 less 4), 16 side margins")
    row("Banner title fallback", None, "—",
        [S(UAV, 'content.title.isEmpty ? String(localized: "Claude is not connected") : content.title'), xc("Claude is not connected", "Claude не подключён")],
        "“Claude is not connected” / «Claude не подключён»", "AK.AI's own: the server's Claude banner.")
    row("Reconnecting card", None, "—",
        [S(UAV, 'Text("No connection to the server. Reconnecting…")'), S(UAV, ".scaledFrame(width: 21, height: 21)"),
         xc("No connection to the server. Reconnecting…", "Нет связи с сервером. Переподключаюсь…")],
        "the prompt surface: type(16) semibold “No connection to the server. Reconnecting…” / «Нет связи с сервером. Переподключаюсь…», a 21 pt growing-circle indicator in `secondaryText`",
        "AK.AI's own; Conduit has no reconnecting card in the chat.")


def message_files():
    section("Files in messages")
    card = "final card = Container("
    icon_fn = "String _fileIconFor(String filename) {"
    wrap = "Widget _wrapImage(Widget imageWidget) {"
    items = "Widget _buildAttachmentItems() {"
    user_images = "Widget _buildFileImageLayout(List<dynamic> imageFiles, int imageCount) {"
    flow = S(MAV, "AttachmentFlow(spacing: trailing ? 4 : 8, maxItemWidth: trailing ? 280 : 300, trailing: trailing)")
    user = S(CMV, "MessageAttachmentsView(attachments: attachments, trailing: true)")
    single = [S(MAV, "trailing ? CGSize(width: 280, height: 350) : CGSize(width: 500, height: 400)"),
              S(MAV, ".frame(maxWidth: singleLimit.width)"), S(MAV, ".frame(height: singleLimit.height)"),
              S(MAV, "ChatImage(file: image, size: singleLimit)", n=1, after="private func singleImage(_ image: ChatAttachment) -> some View {")]
    grid = S(MAV, "AttachmentFlow(spacing: trailing ? 4 : 8, maxItemWidth: .infinity, trailing: trailing) {")
    fill = S(FC, ".background(Palette.containerHighest, in: RoundedRectangle(cornerRadius: 12, style: .continuous))")
    row("Card padding", C(EA, "padding: const EdgeInsets.all(Spacing.md),", n=1, after=card), "Spacing.md 16", S(FC, ".padding(16)"), "16")
    row("Card fill", [C(EA, "color: context.conduitTheme.cardBackground,"), C(EXT, "Color get cardBackground => surfaces.card;")],
        "cardBackground = card 0xFFF4F4F4 / 0xFF141414", fill, "`containerHighest` 0xE8EEF5 / 0x202B3C")
    row("Card radius", [C(EA, "borderRadius: BorderRadius.circular(AppBorderRadius.md),", n=1, after=card), C(EXT, "static const double md = 12.0;")], "12",
        fill, "12 continuous")
    row("Card border", [C(EA, "color: context.conduitTheme.textPrimary.withValues(alpha: 0.12),"), C(EA, "width: BorderWidth.regular,", n=1, after=card),
                        C(EXT, "static const double regular = 1.0;")],
        "textPrimary 12%, 1", S(FC, ".stroke(Palette.ink(0.12, 0.12), lineWidth: 1)"), "12% / 12%, 1")
    row("Card icon", [C(EA, "Text(_fileIconFor(filename), style: AppTypography.headlineLargeStyle),"), apple("headlineLargeStyle", 22)],
        "emoji in headlineLarge 22", [S(FC, "Text(verbatim: file.emoji)"), S(FC, ".appFont(size: Metrics.type(22))")], "emoji at type(22)")
    row("Emoji by extension", [C(EA, icon_fn), C(EA, "if (['pdf', 'doc', 'docx'].contains(ext)) return '📄';"), C(EA, "return '📎';", n=1, after=icon_fn)],
        "📄 📊 🖼️ 💻 🌐 📦 🎵 🎬 by extension, else 📎",
        [S(FK, "static func emoji(forName name: String) -> String {"), S(FK, 'if ["pdf", "doc", "docx", "txt", "md", "rtf", "pages", "odt"].contains(ext) {'),
         S(FK, 'return "📎"')],
        "the same emoji and groups, each with more extensions (txt, md, csv, heic, swift, yaml, tgz, ogg, webm …), else 📎",
        DEVIATION + "Longer extension lists; Conduit shows 📎 for the extra extensions.")
    row("Icon–text gap", C(EA, "const SizedBox(width: Spacing.sm),", n=1, after=card), "Spacing.sm 8", S(FC, "HStack(spacing: 8) {"), "8")
    row("Card name", [C(EA, "style: AppTypography.labelStyle.copyWith("), C(EA, "fontWeight: FontWeight.w600,", n=1, after=card),
                      C(EXT, "static TextStyle get labelStyle => _primaryFont(_scale.labelLargeStyle);"), apple("labelLargeStyle", 16)],
        "labelLarge 16 w600, textPrimary, one line", [S(FC, ".appFont(size: Metrics.type(16), weight: .semibold)"), S(FC, ".lineLimit(1)", n=1)],
        "type(16) semibold `text`, one line")
    row("Card meta", [C(EA, "style: AppTypography.labelMediumStyle.copyWith(", n=1, after=card), apple("labelMediumStyle", 13), C(EA, "alpha: 0.7,", n=1, after="if (metaLabel.isNotEmpty)")],
        "labelMedium 13 w600, textSecondary 70%",
        [S(FC, ".appFont(size: Metrics.type(13), weight: .semibold)"), S(FC, ".foregroundStyle(Palette.secondaryText.opacity(0.7))")], "type(13) semibold `secondaryText` 70%")
    row("Meta text", [C(EA, "metaParts.add('.${fileExtension.toUpperCase()}');"), C(EA, "final metaLabel = metaParts.join(' • ');"),
                      C(EA, "return '${(bytes / 1024).toStringAsFixed(1)} KB';")],
        "“.EXT • size”, size in steps of 1024 with one decimal (“12.3 KB”)",
        [S(FK, 'parts.append("." + fileExtension.uppercased())'), S(FK, 'return parts.joined(separator: " • ")'),
         S(FK, "ByteCountFormatter.string(fromByteCount: bytes, countStyle: .binary)")],
        "“.EXT • size”, size from `ByteCountFormatter` (.binary)",
        DEVIATION + "The system formatter localizes the units and picks the digits.")
    row("Deleted file", C(EXT, "static const double medium = 0.5;", n=1, after="class Alpha {"), "— (no deleted state; Alpha.medium is 0.5)",
        [S(FC, ".opacity(file.isDeleted ? 0.5 : 1)"), S(FK, 'parts.append(String(localized: "File deleted"))'), xc("File deleted", "Файл удалён")],
        "card at 50%, meta “.EXT • File deleted” / «Файл удалён», not tappable", "AK.AI's own state.")
    row("Assistant files", [C(AMW, "spacing: Spacing.sm,", n=1, after="Widget _buildNonImageFiles(List<dynamic> nonImageFiles) {"),
                            C(AMW, "constraints: const BoxConstraints(maxWidth: 300, maxHeight: 100),")],
        "Wrap, 8 apart both ways, cards up to 300 wide", flow, "flow layout, 8 apart, cards up to 300 wide")
    row("User files", [C(UMB, "alignment: WrapAlignment.end,", n=1, after="Widget _buildUserNonImageFiles(List<dynamic> nonImageFiles) {"),
                       C(UMB, "spacing: Spacing.xs,", n=1, after="Widget _buildUserNonImageFiles(List<dynamic> nonImageFiles) {"),
                       C(UMB, "constraints: const BoxConstraints(maxWidth: 280, maxHeight: 80),")],
        "Wrap to the trailing edge, 4 apart, cards up to 280 wide", [flow, user], "flow to the trailing edge, 4 apart, cards up to 280 wide")
    cover = C(EIA, "fit: BoxFit.cover,", n=1, after="Widget _buildNetworkImage() {")
    row("Assistant images", [C(AMW, "constraints: const BoxConstraints(maxWidth: 500, maxHeight: 400),", n=1, after=items), C(AMW, "key: const ValueKey('assistant-attachment-grid'),"),
                             C(AMW, "runSpacing: Spacing.sm,", n=1, after=items), C(AMW, "maxWidth: imageCount == 2 ? 245 : 160,", n=1, after=items), cover],
        "one: a 500 × 400 box (narrower in a narrower column), the image cropped to fill it; more: a Wrap, 8 apart both ways, of 245 (two) or 160 (three or more) squares, cropped to fill",
        [*single, grid, S(MAV, "case (false, 2): CGSize(width: 245, height: 245)"), S(MAV, "case (false, _): CGSize(width: 160, height: 160)"),
         S(FC, "struct AttachmentFlow: Layout {")],
        "one: a 500 × 400 box (narrower in a narrower column), the image cropped to fill it; more: a flow layout that wraps onto new rows, 8 apart both ways, of 245 (two) or 160 (three or more) squares, cropped to fill")
    row("User images", [C(UMB, "maxHeight: 350,", n=1, after=user_images), C(UMB, "maxHeight: 180,", n=1, after=user_images),
                        C(UMB, "padding: EdgeInsets.only(left: index == 0 ? 0 : Spacing.xs),", n=1, after=user_images),
                        C(UMB, "constraints: const BoxConstraints(maxWidth: 280),", n=1, after=user_images), C(UMB, "alignment: WrapAlignment.end,", n=1, after=user_images),
                        C(UMB, "maxWidth: imageCount == 3 ? 135 : 90,", n=1, after=user_images), cover],
        "one: a 280 × 350 box, the image cropped to fill it; two: 135 × 180 side by side, 4 apart; more: 135 (three) or 90 squares wrapping to the trailing edge within 280, 4 apart",
        [user, *single, S(MAV, "case (true, 2): CGSize(width: 135, height: 180)"), S(MAV, "case (true, 3): CGSize(width: 135, height: 135)"),
         S(MAV, "case (true, _): CGSize(width: 90, height: 90)"), grid, S(MAV, ".frame(maxWidth: trailing ? 280 : .infinity, alignment: trailing ? .trailing : .leading)")],
        "one: a 280 × 350 box, the image cropped to fill it; two: 135 × 180, 4 apart; more: 135 (three) or 90 squares in a flow to the trailing edge within 280, 4 apart")
    row("Image radius and shadow", [C(EIA, "borderRadius: BorderRadius.circular(AppBorderRadius.md),", n=1, after=wrap),
                                    C(EIA, "color: context.conduitTheme.cardShadow.withValues(alpha: 0.1),"), C(EXT, "Color get cardShadow => shadows.shadowSm.first.color;"),
                                    C(EIA, "blurRadius: 8,", n=1, after=wrap), C(EIA, "offset: const Offset(0, 2),", n=1, after=wrap)],
        "radius 12; cardShadow (black) at 10%, blur 8, y 2",
        [S(MAV, ".clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))", n=1), S(MAV, ".clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))", n=2),
         S(MAV, ".shadow(color: Color.black.opacity(0.1), radius: 4, y: 2)", n=1), S(MAV, ".shadow(color: Color.black.opacity(0.1), radius: 4, y: 2)", n=2)],
        "radius 12 continuous; black 10%, radius 4, y 2",
        "Flutter blurRadius 8 → SwiftUI radius 4.")
    row("Image margin", C(EIA, "? const EdgeInsets.symmetric(vertical: Spacing.sm)", n=1, after=wrap), "8 above and below each image in assistant messages, none in user messages",
        [S(MAV, ".padding(.vertical, trailing ? 0 : 8)", n=1), S(MAV, ".padding(.vertical, trailing ? 0 : 8)", n=2)], "8 above and below each image in assistant messages, none in user messages")
    row("Context menu", None, "—",
        [S(MAV, 'Label("Open", systemImage: "eye")'), S(MAV, 'Label("Share or Save", systemImage: "square.and.arrow.up")'), S(MAV, 'Label("Copy Link", systemImage: "link")'),
         xc("Open", "Открыть"), xc("Share or Save", "Поделиться или сохранить"), xc("Copy Link", "Скопировать ссылку")],
        "Open, Share or Save (iOS) / Save As…, Open in Default App (Mac), Copy Link: «Открыть», «Поделиться или сохранить», «Скопировать ссылку»",
        "AK.AI's own.")


def file_viewer():
    section("File viewer")
    header_view = "private var header: some View {"
    header_c = "class ConduitModalSheetHeader extends StatelessWidget {"
    close_c = "class SheetCloseButton extends StatelessWidget {"
    button_view = "struct ViewerIconButton: View {"
    bar = "struct FileProgressBar: View {"
    upload_bar = "Widget _buildProgressBar(BuildContext context) {"
    download = "struct FileDownloadCard: View {"
    padding_fn = "private var horizontalPadding: CGFloat {"
    row("Presentation", [C(TS, "static Future<T?> showRoundedPage<T>({"), C(TS, "heightFactor: DraggableModalSheetSizes.maxChildSize,"),
                         C(TS, "static const double maxChildSize = 0.92;")],
        "no single file viewer: code and HTML previews open in a rounded page sheet 92% of the screen tall, images in a full-screen viewer",
        [S(FVH, "FileViewerDrawer(file: file, onClose: presenter.close)"), S(FVH, ".transition(.move(edge: .bottom))")],
        "one viewer for every file: a drawer from the bottom over the whole chat (iPhone and iPad)",
        DEVIATION + "Andrei asked for one viewer that slides up to full screen and closes with a swipe down, so the drawer reaches the top of the chat instead of 92%.")
    row("Sheet radius", [C(TS, "static double cornerRadiusFor(BuildContext context) =>"), C(EXT, "static const double bottomSheet = 24.0;", n=1)],
        "AppBorderRadius.bottomSheet 24, top corners",
        S(FVH, "UnevenRoundedRectangle(topLeadingRadius: 24, topTrailingRadius: 24, style: .continuous)"), "24 continuous, top corners")
    row("Dimming", [C(FSIV, "final dragProgress = (_dragOffset.abs() / 400).clamp(0.0, 1.0);"), C(FSIV, "alpha: 1 - dragProgress * 0.8,")],
        "image viewer: an opaque page (neutralTone10, white / black) fading to 20% over 400 pt of drag",
        [S(FVH, "min(1, max(0, offset) / 400)"), S(FVH, ".opacity(0.3 * (1 - progress))")], "black 30% under the drawer, fading out over 400 pt of drag",
        DEVIATION + "Images open in the same drawer as every other file (Andrei's one-viewer request), over a 30% dim instead of Conduit's opaque full-screen page.")
    row("Swipe to close", [C(FSIV, "static const _dismissDistance = 120.0;"), C(FSIV, "static const _dismissVelocity = 900.0;")],
        "image viewer: past 120 pt or faster than 900 pt/s",
        [S(FVH, "static let dismissDistance: CGFloat = 120"), S(FVH, "static let dismissVelocity: CGFloat = 900"),
         S(FVH, "if translation > FileViewerLayout.dismissDistance || velocity > FileViewerLayout.dismissVelocity {")],
        "past 120 pt or faster than 900 pt/s, dragging the header", "Conduit's code preview sheet closes on a downward fling of its header only.")
    row("Handle", [C(SHD, "width: 40,"), C(SHD, "height: 4,"), C(SHD, "alpha: Alpha.medium,"), C(EXT, "static const double medium = 0.5;", n=1, after="class Alpha {"),
                   C(TS, "const SheetHandle(margin: EdgeInsets.only(top: Spacing.sm)),")],
        "40 × 4, radius 4, textPrimary 50%, 8 from the top",
        [S(FVV, ".fill(Palette.ink(0.5, 0.5))"), S(FVV, ".frame(width: 40, height: 4)"), S(FVV, ".padding(.top, 8)", n=1, after=header_view)],
        "capsule 40 × 4, 50% / 50%, 8 from the top (iOS)")
    row("Header padding", [C(TS, "horizontal: Spacing.lg,", n=1, after=header_c), C(TS, "vertical: Spacing.sm,", n=1, after=header_c),
                           C(TS, "const SizedBox(width: Spacing.sm),", n=1, after=header_c)],
        "24 × 8, 8 between the parts",
        [S(FVV, "return 16", n=1, after=padding_fn), S(FVV, "return 24", n=1, after=padding_fn), S(FVV, ".padding(.vertical, 8)", n=1, after=header_view),
         S(FVV, "HStack(spacing: 8) {", n=1, after=header_view)],
        "24 × 8 on iOS, 16 × 8 in the Mac panel; 8 between the parts", DEVIATION + "The narrower Mac side panel takes 16.")
    row("Header title", [C(MDC, "size: 18,", n=1, after="static Future<void> showCodePreviewSheet("), C(MDC, "titleStyle: markdownStyle.sheetTitle,", n=1, after="static Future<void> showCodePreviewSheet("),
                         C(MDS, "h5.copyWith(color: textPrimary, fontWeight: FontWeight.w600);")],
        "code preview: an 18 glyph in textSecondary, then the title in h5 w600 textPrimary",
        [S(FVV, ".appFont(size: Metrics.type(22))", n=1, after=header_view), S(FVV, ".appFont(size: Metrics.type(16), weight: .semibold)", n=1, after=header_view),
         S(FVV, ".appFont(size: Metrics.type(13), weight: .semibold)", n=1, after=header_view)],
        "the file card's emoji type(22), name type(16) semibold (middle truncation) and meta type(13) semibold at 70%",
        DEVIATION + "The header repeats the file card.")
    row("Header divider", C(TS, "Divider(height: 1, color: theme.dividerColor.withValues(alpha: 0.3)),"), "1, dividerColor 30%",
        [S(FVV, ".fill(Palette.divider.opacity(0.3))"), S(FVV, ".frame(height: 1)", n=1)], "1, `divider` 30%")
    row("Header buttons", [C(TS, "this.buttonSize = 36,"), C(TS, "final hitSize = math.max(buttonSize, TouchTarget.minimum);"), C(TS, "this.iconSize = IconSize.md,"),
                           C(TS, "style: AdaptiveButtonStyle.glass,", n=1, after=close_c), C(TS, "color: theme.textSecondary,", n=1, after=header_c)],
        "close only: 36 glass circle (iOS 26) in a 44 target, xmark 20, textSecondary",
        [S(FVV, ".scaledFrame(width: Metrics.type(36), height: Metrics.type(36))"), S(FVV, ".appFont(size: Metrics.type(20))", n=1, after=button_view),
         S(FVV, "content.glassEffect(.regular.interactive(), in: Circle())"),
         S(FVV, 'ViewerIconButton(systemImage: "xmark", label: "Close", color: Palette.secondaryText, action: onClose)')],
        "type(36) glass circle (iOS/macOS 26) in type(44), glyph type(20); Close in `secondaryText`, Save and Share in `text`, 4 apart",
        "Save and Share are AK.AI's.")
    row("Header button labels", None, "—",
        [S(FVV, 'ViewerIconButton(systemImage: "square.and.arrow.down", label: "Save to Files") {'), S(FVV, 'ViewerIconButton(systemImage: "square.and.arrow.up", label: "Share") {', n=1),
         xc("Save to Files", "Сохранить в Файлы"), xc("Share", "Поделиться"), xc("Save", "Сохранить"), xc("Close", "Закрыть")],
        "“Save to Files”, “Share” (iOS), “Save”, “Share” (Mac), “Close”: «Сохранить в Файлы», «Поделиться», «Сохранить», «Закрыть»")
    row("Download progress", [C(FAW, "minHeight: 4,"), C(FAW, "borderRadius: BorderRadius.circular(AppBorderRadius.xs),", n=1, after=upload_bar),
                              C(FAW, "alpha: 0.1,", n=1, after=upload_bar), C(FAW, "context.conduitTheme.buttonPrimary,", n=1, after=upload_bar)],
        "upload bar: 4 tall, radius 4, track textPrimary 10%, fill buttonPrimary",
        [S(FVV, bar), S(FVV, ".fill(Palette.ink(0.1, 0.1))"), S(FVV, ".fill(Palette.primary)", n=1, after=bar), S(FVV, ".frame(height: 4)"),
         S(FVV, ".clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))")],
        "4 tall, radius 4, track 10% / 10%, fill `primary`",
        "Conduit draws it under an attachment uploading from the composer; AK.AI under a file downloading into the viewer.")
    row("Download card", None, "—",
        [S(FVV, download), S(FVV, ".appFont(size: Metrics.type(48))", n=1, after=download), S(FVV, ".frame(maxWidth: 240)", n=1, after=download),
         S(FVV, ".appFont(size: Metrics.type(15), weight: .semibold)", n=1, after="struct ViewerCapsuleButtonStyle: ButtonStyle {"),
         xc("%@ of %@", "%@ из %@"), xc("Downloading…", "Загрузка…"), xc("Download", "Скачать"), xc("Cancel", "Отменить")],
        "emoji type(48), name, a bar up to 240 wide, “x of y” type(13) semibold at 70%, Cancel; or a Download capsule (type(15) semibold `onPrimary` on `primary`, type(44))",
        "AK.AI's own, built from the file card's styles.")
    row("Notices", C(RU, '"retry": "Повторить",'), "retry «Повторить»",
        [S(FVV, 'FileNotice(file: file, message: String(localized: "This file was deleted."))'), xc("This file was deleted.", "Этот файл удалён."),
         xc("Could not download %@.", "Не удалось скачать %@."), xc("Try Again", "Повторить")],
        "emoji type(48), message type(15) `secondaryText`: «Этот файл удалён.», «Не удалось скачать %@.» with «Повторить»")
    row("Image zoom", [C(FSIV, "static const _doubleTapScale = 2.5;"), C(FSIV, "minScale: 1,"), C(FSIV, "maxScale: 5,")],
        "double tap to 2.5×, pinch 1 … 5×",
        [S(FVP, "minimumZoomScale = 1"), S(FVP, "maximumZoomScale = 5"), S(FVP, "let scale: CGFloat = 2.5"), S(FVP, "minMagnification = 1"), S(FVP, "maxMagnification = 5"),
         S(FVP, "setMagnification(2.5, centeredAt: recognizer.location(in: imageView))")],
        "the same: double tap on iOS, double click on the Mac")
    row("Text viewer", [C(CST, "static const double fontSize = 13;"), apple("bodyMediumStyle", 16)], "no text file viewer; code text 13 monospace, body 16",
        [S(FVT, "fontSize: ((monospaced || markdown ? Metrics.type(13) : Metrics.type(16)) * textScale).rounded()"),
         S(FVT, ".markdownTheme(MarkdownColours.assistant(textScale))"), xc("Rendered", "Просмотр"), xc("Raw", "Исходник")],
        "code and Markdown source type(13) monospaced, plain text type(16), rendered Markdown in the reply style; «Просмотр» / «Исходник» switch",
        "AK.AI's own viewer, in Conduit's code and body sizes.")
    row("Mac side panel", None, "— (phone and tablet sheets only)",
        [S(FVH, "static let minPanel: CGFloat = 320"), S(FVH, "static let minChat: CGFloat = 360"), S(FVH, "static let defaultPanel: Double = 440"),
         S(FVH, ".fill(Palette.background)"), S(FVH, ".frame(width: 9)"), S(FVH, ".sidePanel()"),
         S(ZON, "let shape = RoundedRectangle(cornerRadius: Zones.panelRadius, style: .continuous)", n=1, after="func sidePanel() -> some View {")],
        "a resizable panel beside the chat: 320 minimum, the chat keeps 360, 440 by default and remembered; a rounded paper sheet (radius 12, `sidebar` fill, paper shadow, 8 gap) "
        "with a 9 pt drag area over a 1 pt divider in `background`",
        DEVIATION + "AK.AI's Mac layout.")


def dictation():
    section("Dictation")
    mic = "Widget _buildInlineMicAction(bool voiceAvailable, {double? size}) {"
    row("Stop button entrance", [C(MCI, "if (_isRecording) ...[", n=1, after="key: const ValueKey('composer-expanded-buttons'),"),
                                 C(MCI, "duration: context.motionDuration(const Duration(milliseconds: 160)),", n=1, after=mic),
                                 C(MCI, "final scale = Tween<double>(begin: 0.94, end: 1).animate(")],
        "the stop button replaces the plus at once; the mic glyph's own switch fades from 94% over 160 ms",
        [S(REC, ".transition(.identity)", n=1), S(REC, ".transition(.identity)", n=2)],
        "the stop button replaces the plus at once, no transition either way")
    row("Stop label", [C(MCI, "message: AppLocalizations.of(context)!.stopRecording,"), C(EN, '"stopRecording": "Stop Recording",'), C(RU, '"stopRecording": "Остановить запись",')],
        "“Stop Recording” / «Остановить запись»", [S(REC, '.help(Text("Stop dictation"))'), xc("Stop dictation", "Остановить диктовку")],
        "“Stop dictation” / «Остановить диктовку»", DEVIATION + "Named after dictation.")
    row("Start label", [C(MCI, ": AppLocalizations.of(context)!.startDictation;"), C(EN, '"startDictation": "Start Dictation",'), C(RU, '"startDictation": "Начать диктовку",')],
        "“Start Dictation” / «Начать диктовку»", [S(REC, 'return "Dictate"'), xc("Dictate", "Диктовать")], "“Dictate” / «Диктовать»")
    row("Tap haptic", C(MCI, "ConduitHaptics.selectionClick();", n=1, after=mic), "selection click",
        [S(REC, "Haptics.shared.selection()", n=1), S(REC, "Haptics.shared.selection()", n=2)], "selection click, on the mic and on the stop button")
    row("Waiting states", None, "—",
        [S(REC, "case .starting, .transcribing:"), S(REC, ".controlSize(.small)")], "a small spinner in the mic slot while dictation starts or the server transcribes",
        "AK.AI's own.")
    row("Nothing heard", None, "—",
        S(SPR, "if case DictationError.nothingRecognised = error {"),
        "silence or no words: back to idle without any message, like ChatGPT's and Claude's dictation",
        "AK.AI's own.")
    row("Errors", None, "—",
        [S(REC, '.alert(speechRecognizer.failure?.title ?? "", isPresented:'), S(REC, 'Button(failure.openSettingsTitle) {'),
         xc("Microphone access is off", "Нет доступа к микрофону"), xc("Dictation is unavailable", "Диктовка недоступна"), xc("Could not transcribe", "Не удалось распознать речь")],
        "a system alert, never text over the composer; «Открыть Настройки» when the microphone or speech recognition is off",
        "AK.AI's own.")


def connections():
    section("Connections")
    header_ss = "class SettingsSectionHeader extends StatelessWidget {"
    empty = "class _DirectConnectionsEmptyState extends StatelessWidget {"
    mcp_section = "class _DirectMcpSection extends StatelessWidget {"
    glyph_c = "class SettingsRowGlyph extends StatelessWidget {"
    toolbar_button = "class ConduitAdaptiveAppBarTextButton extends StatelessWidget {"
    cupertino_padding = ("var basePadding =", "? const EdgeInsets.fromLTRB(")
    grouped = C(EXT, "final (darker, lighter) = page.computeLuminance() <= card.computeLuminance()")
    page = [S(PAL, "static let groupedBackground = dynamic(0xEEF2F7, 0x111826)"), S(GRP, ".background(Palette.groupedBackground.ignoresSafeArea())")]
    card = [S(CLK, "static let card = Palette.groupedRow"), S(PAL, "static let groupedRow = dynamic(0xFFFFFF, 0x1B2434)")]
    row("Page background · light", [reg("card", "FFF4F4F4"), C(EXT, "Color get groupedBackground => _groupedColors.$1;"), grouped],
        "groupedBackground: the darker of page and card, card 0xFFF4F4F4", page, "`groupedBackground` 0xEEF2F7", DEVIATION + "Ilya: cool light and navy dark palette, finished on every screen.")
    row("Page background · dark", [reg("background", "FF000000", True), C(EXT, "Color get groupedBackground => _groupedColors.$1;"), grouped],
        "groupedBackground: background 0xFF000000", page, "`groupedBackground` 0x111826", DEVIATION + "Ilya: cool light and navy dark palette, finished on every screen.")
    row("Card fill · light", [reg("background", "FFFFFFFF"), C(EXT, "Color get groupedSurface => _groupedColors.$2;"), grouped],
        "groupedSurface: the lighter, background 0xFFFFFFFF", card, "`groupedRow` 0xFFFFFF")
    row("Card fill · dark", [reg("card", "FF141414", True), C(EXT, "Color get groupedSurface => _groupedColors.$2;"), grouped],
        "groupedSurface: card 0xFF141414", card, "`groupedRow` 0x1B2434", DEVIATION + "Ilya: cool light and navy dark palette, finished on every screen.")
    row("Section radius", [C(GS, "const double kIOS26InsetGroupedRadius = 26;"), C(GS, "const double kLegacyInsetGroupedRadius = AppBorderRadius.md;"),
                           C(GS, "RoundedSuperellipseBorder insetGroupedShape() => RoundedSuperellipseBorder(")],
        "26 continuous on iOS 26, 12 before", [S(CLK, "nativeIOS26 ? 26 : 12"), S(CLK, "RoundedRectangle(cornerRadius: radius, style: .continuous)")],
        "26 on iOS 26, 12 before and on the Mac, continuous")
    row("Section gap", C(SPV, "const _sectionGap = SizedBox(height: Spacing.lg);"), "Spacing.lg 24",
        [S(CLK, "static let sectionGap: CGFloat = 24"), S(CVW, "VStack(alignment: .leading, spacing: ConnectionsLook.sectionGap) {")], "24")
    row("Page width and insets", [C(PS, "maxWidth: 640,"), C(PS, "Spacing.sm,", n=1, after=cupertino_padding), C(PS, "Spacing.lg,", n=1, after=cupertino_padding)],
        "at most 640 wide; 16 at the sides, 8 top, 24 bottom",
        [S(CLK, "static let maxWidth: CGFloat = 640"), S(CLK, "static let pageInset: CGFloat = 16"), S(CLK, "static let pageTop: CGFloat = 8"), S(CLK, "static let pageBottom: CGFloat = 24")],
        "640; 16, 8, 24")
    row("Section header", [C(SPS, "? AppTypography.bodySmallStyle", n=1, after=header_ss), C(SPS, "fontWeight: native ? FontWeight.w400 : FontWeight.w600,"),
                           C(SPS, "color: context.conduitTheme.textSecondary,", n=1, after=header_ss),
                           C(SPS, "padding: const EdgeInsets.symmetric(horizontal: Spacing.xs),", n=1, after=header_ss), apple("bodySmallStyle", 13)],
        "bodySmall 13 w400 textSecondary, 4 in from the card edge",
        [S(CLK, ".appFont(size: ConnectionsLook.smallSize)", n=1), S(CLK, ".foregroundStyle(Palette.secondaryText)", n=1), S(CLK, "static let headerInset: CGFloat = 4")],
        "type(13) `secondaryText`, 4 in")
    row("Header to card", C(DC, "const SizedBox(height: Spacing.sm),", n=1, after=mcp_section), "8",
        [S(CLK, "static let headerGap: CGFloat = 8"), S(CLK, ".padding(.bottom, ConnectionsLook.headerGap)")], "8")
    row("Footer", [C(GS, "const SizedBox(height: Spacing.xs),", n=1, after="if (hasFooter) ...["), C(GS, "color: theme.textTertiary,", n=1, after="if (hasFooter) ...[")],
        "4 below the card, bodySmall 13 textTertiary", [S(CLK, "static let footerGap: CGFloat = 4"), S(CLK, ".foregroundStyle(Palette.tertiaryText)")],
        "4, type(13) `tertiaryText`")
    row("Row height", [C(UR, "? TouchTarget.comfortable", n=1), C(EXT, "static const double comfortable = 48.0;")], "at least 48",
        S(CLK, "static let rowHeight = Metrics.type(48)"), "at least type(48)")
    row("Row padding", [C(UR, "horizontal: Spacing.md,", n=1, after="this.padding = const EdgeInsets.symmetric("),
                        C(UR, "vertical: Spacing.sm,", n=1, after="this.padding = const EdgeInsets.symmetric(")],
        "16 × 8", [S(CLK, "static let rowInset: CGFloat = 16"), S(CLK, "static let rowVertical: CGFloat = 8")], "16 × 8")
    row("Leading glyph", [C(UR, "width: context.usesCupertinoChrome ? 40 : null,"), C(UR, "? Spacing.sm + Spacing.xs", n=1),
                          C(SR, "size: IconSize.medium,", n=1, after=glyph_c), C(SR, ": theme.iconSecondary;", n=1, after=glyph_c)],
        "Settings rows: a 20 icon in iconSecondary, centred in a 40 column, 12 before the title",
        [S(CLK, "static let glyphBox = Metrics.type(40)"), S(CLK, "static let glyphGap: CGFloat = 12"), S(CLK, "static let glyph = Metrics.type(20)"),
         S(CLK, "var color: Color = Palette.secondaryText")],
        "type(20) in `secondaryText`, centred in a type(40) column, 12 before the title", "Conduit's MCP server rows have no glyph.")
    row("Row title and subtitle", [C(UR, "style: AppTypography.bodyMediumStyle.copyWith(", n=1), apple("bodyMediumStyle", 16), C(UR, "const SizedBox(height: Spacing.xxs),", n=1),
                                   C(UR, "style: AppTypography.bodySmallStyle", n=1)],
        "bodyMedium 16 w400; subtitle 2 below, bodySmall 13 textSecondary",
        [S(CLK, "static let titleSize = Metrics.type(16)"), S(CROW, "VStack(alignment: .leading, spacing: 2) {"), S(CLK, "static let smallSize = Metrics.type(13)")],
        "type(16) `text`; subtitle 2 below, type(13) `secondaryText`")
    row("Gap before trailing", C(UR, "const SizedBox(width: Spacing.sm),", n=1, after="if (widget.trailing != null) ...["), "8",
        S(CLK, "static let trailingGap: CGFloat = 8"), "8")
    row("Separator", [C(GS, "? (isDark ? const Color(0x80545458) : const Color(0x1F3C3C43))"), C(GS, ": (isDark ? const Color(0x99545458) : const Color(0x4A3C3C43));"),
                      C(GS, "final thickness = modern ? 1.0 : 1 / MediaQuery.devicePixelRatioOf(context);"), C(GS, "end: endIndent ?? (modern ? Spacing.md : 0),")],
        "iOS 26: 1 pt, 0x3C3C43 12% / 0x545458 50%, 16 in at both ends; before: a hairline at 29% / 60%, 16 in at the start",
        [S(CLK, "static let separator = Palette.border"),
         S(CLK, ".frame(height: ConnectionsLook.nativeIOS26 ? 1 : 1 / max(displayScale, 1))"), S(CLK, ".padding(.trailing, ConnectionsLook.nativeIOS26 ? ConnectionsLook.rowInset : 0)")],
        "`border` 0xD9E0EA / 0x2C3749, 1 pt on iOS 26, a hairline before and on the Mac, inset as in Conduit",
        DEVIATION + "Ilya's cool light and navy dark palette: separators take `border` instead of system grey. 0x1F = 12%, 0x80 = 50%, 0x4A = 29%, 0x99 = 60%.")
    row("Row menu", [C(SR, "icon: Icons.more_vert,"), C(SFS, "Icons.more_vert: 'ellipsis',"), C(SR, "iconColor: context.conduitTheme.iconSecondary,"),
                     C(SR, "size: 40,", n=1, after="Widget? _actionsMenu(BuildContext context) {")],
        "more_vert (SF ellipsis on iOS) in a 40 button, iconSecondary",
        [S(CROW, 'Image(systemName: "ellipsis")'), S(CROW, ".appFont(size: Metrics.type(17), weight: .medium)"),
         S(CROW, ".scaledFrame(width: ConnectionsLook.menuBox, height: ConnectionsLook.menuBox)")],
        "ellipsis type(17) medium in a type(40) box, `secondaryText`")
    row("Pending mark", C(SR, "dimension: 18,", n=1, after="Widget? _pendingMark()"), "an 18 spinner while the row's action runs",
        S(CLK, ".scaledFrame(width: Metrics.type(18), height: Metrics.type(18))"), "a type(18) spinner")
    row("Row subtitle", [C(DC, "'${servers[index].enabled ? l10n.enabledLabel : l10n.disabledLabel}\\n${_publicEndpoint(servers[index])}',"), C(DC, "subtitleMaxLines: 2,", n=1, after=mcp_section),
                         C(DC, "showChevron: true,", n=1, after=mcp_section)],
        "two lines, Enabled / Disabled over the endpoint; a chevron, tap to edit",
        [S(CROW, 'return "\\(status) · \\(host)"'), S(CROW, ".scaledFrame(width: Metrics.type(7), height: Metrics.type(7))"), S(CROW, "HStack(alignment: .center, spacing: 6) {")],
        "one line: a type(7) status dot (`success`, `warning`, `danger`, `tertiaryText`), 6, “status · host”; a menu instead of the chevron",
        DEVIATION + "The status dot and one-line subtitle are AK.AI's.")
    row("Empty state", [C(DC, "? CupertinoIcons.add_circled", n=1), C(DC, "color: context.conduitTheme.buttonPrimary,", n=1, after=empty),
                        C(DC, "size: IconSize.medium,", n=1, after=empty), C(RU, '"directMcpEmptyTitle": "MCP-серверов пока нет"')],
        "a row: title, help, add_circled 20 in buttonPrimary; «MCP-серверов пока нет»",
        [S(CVW, 'ConnectionsTexts(title: Text("No servers yet"), subtitle: Text("Add a remote MCP server by its https address."))'), S(CVW, 'Image(systemName: "plus.circle")'),
         S(CVW, ".foregroundStyle(Palette.primary)", n=1, after='Image(systemName: "plus.circle")'), xc("No servers yet", "Серверов пока нет")],
        "a row with the server glyph: title, help, plus.circle type(20) in `primary`; «Серверов пока нет»")
    row("Add in the header", [C(DC, "ConduitAdaptiveAppBarTextButton(", n=1), C(TB, "minSize: const Size(0, TouchTarget.minimum),", n=1, after=toolbar_button),
                              C(TB, ": theme.buttonPrimary,", n=1, after=toolbar_button), C(RU, '"addDirectConnection": "Добавить подключение",')],
        "a glass text button (iOS 26), 44 tall, label in buttonPrimary: «Добавить подключение»",
        [S(CVW, 'Text("Add")'), S(CVW, ".appFont(size: Metrics.type(17))", n=1, after='Text("Add")'), S(CVW, ".foregroundStyle(Palette.primary)", n=1, after='Text("Add")'),
         S(CVW, ".scaledFrame(height: Metrics.control)", n=1, after='Text("Add")'), S(CVW, ".modifier(GlassCapsule())", n=1, after='Text("Add")'), xc("Add", "Добавить")],
        "“Add” / «Добавить», type(17) `primary`, 44 tall, 14 side padding, interactive glass capsule on iOS 26",
        DEVIATION + "Shorter label: the screen is already about connections.")
    row("Error card", [C(DC, "return InsetGroupedSection(", n=1, after="class _OpenWebUiDirectConnectionsError extends StatelessWidget {"),
                       C(DC, "Icon(Icons.sync_problem_outlined, color: theme.error),"), C(DC, "style: theme.bodySmall?.copyWith(color: theme.textSecondary),")],
        "inset section (padding 16): error glyph 24 in error, 8, message bodySmall 13 textSecondary",
        [S(CLK, 'Image(systemName: tone == .failure ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")'), S(CLK, "HStack(alignment: .top, spacing: 8) {"),
         S(CLK, ".appFont(size: Metrics.type(15))"), S(CLK, ".padding(16)")],
        "card, padding 16: glyph type(20) in `danger` (`success` for notices), 8, message type(15) `text`, detail type(13) `secondaryText`",
        DEVIATION + "A 15 pt message in `text` with the detail under it, where Conduit has one 13 pt line.")
    row("Log in button", None, "—",
        [S(CROW, 'ConnectionsCapsule(title: Text("Log in"))'), S(CLK, ".appFont(size: Metrics.type(14), weight: .semibold)"), S(CLK, ".fill(prominent ? Palette.primary : Palette.control)"),
         S(CLK, ".padding(.horizontal, 12)"), S(CLK, ".padding(.vertical, 6)"), S(CROW, ".buttonStyle(PressStyle())"), S(COMP, "var scale: CGFloat = 0.96"),
         S(COMP, ".opacity(configuration.isPressed ? 0.8 : 1)", n=1, after="struct PressStyle: ButtonStyle {"), xc("Log in", "Войти")],
        "capsule: type(14) semibold `onPrimary` on `primary`, 12 × 6, presses to 0.96 at 80% opacity; «Войти»", "AK.AI's own.")
    row("Titles", [C(EN, '"directConnectionsTitle": "Direct Connections",'), C(RU, '"directConnectionsTitle": "Прямые подключения",')],
        "“Direct Connections” / «Прямые подключения»",
        [S(CVW, '.navigationTitle("Connections")'), xc("Connections", "Подключения"), S(CVW, 'title: Text("From your Claude account"),'),
         xc("From your Claude account", "Из аккаунта Claude"), S(CVW, 'title: Text("Your servers"),'), xc("Your servers", "Свои серверы")],
        "“Connections” / «Подключения»; sections «Из аккаунта Claude», «Свои серверы»", DEVIATION + "AK.AI's own sections.")


def streaming_fade():
    section("Streaming fade")
    row("Chat replies", [C(AMW, "enableStreamingTextFade: false,"), C(AMW, "duration: const Duration(milliseconds: 260),", n=1, after="_streamingContentFadeController = AnimationController("),
                         C(AMW, "_displayedContent.trim().isEmpty;")],
        "tokens show the frame they arrive; the reply fades in once, 260 ms easeOutCubic, when its first text arrives",
        [S(SRV, "static let fade = 0.32"), S(SFD, "label.textRenderer(RevealRenderer(fade: fade, now: context.date.timeIntervalSinceReferenceDate))"),
         S(SFD, "if #available(iOS 18.0, macOS 15.0, *) {", n=1, after="private struct StreamingFadeModifier: ViewModifier {"),
         S(SFD, "guard code.utf8.count <= 4096 else { return false }"), S(SFD, "if lines > 60 {")],
        "every word fades in over 0.32 s, drawn per glyph by a text renderer; iOS 18 and macOS 15 only; code over 4 KB or 60 lines appears without the fade",
        DEVIATION + "Andrei asked for answers to fade in word by word; Conduit turns its per-token fade off in the chat.")
    row("Fade curve", [C(CMW, "duration: const Duration(milliseconds: 320),"), C(CMW, "curve: Curves.easeOutCubic,", n=1, after="_streamingTextFadeController = AnimationController(")],
        "the markdown widget's suffix fade (off in the chat): 320 ms easeOutCubic over the whole new suffix",
        [S(SRV, "static let fade = 0.32"), S(SRV, "return progress * progress * (3 - 2 * progress)")], "0.32 s smoothstep, word by word",
        "Same length; AK.AI eases with smoothstep and staggers the words.")
    row("Pacing", None, "—",
        [S(SRV, "static let maxLag = 0.45"), S(SRV, "let span = max(0, min(min(max(gap, 0.06), 0.35), now + Self.maxLag - start))")],
        "a chunk's words start spread over the smoothed gap between chunks (0.06 … 0.35 s), never more than 0.45 s after arrival", "AK.AI's own.")
    row("Reduce Motion", C(AMW, "if (_disableAnimations || !_uiTreatsAsStreaming) {"), "no fade",
        [S(SFD, "@Environment(\\.accessibilityReduceMotion) private var reduceMotion"), S(SFD, "guard !reduceMotion else { return nil }")], "no fade")


def background_work():
    section("Background work")
    t3 = "From T3 Code (pingdotgg/t3code, main 4cc0a41): "
    line_fn = "struct BackgroundWorkLine: View {"
    list_fn = "struct BackgroundWorkList: View {"
    chat_row = "private func row(_ conversation: Conversation, group: String, guide last: Bool? = nil) -> some View {"
    row("Background line", None, "— (Conduit has no background work)",
        [S(IOS, "BackgroundWorkLine(tasks: conversationStore.background, onStop: conversationStore.stopBackground)"), S(MAC, "BackgroundWorkLine(tasks: conversationStore.background, onStop: conversationStore.stopBackground)"),
         S(BWV, 'Image(systemName: "terminal")', n=1, after=line_fn), S(BWV, ".appFont(size: Metrics.type(13), weight: .medium)", n=1, after=line_fn),
         S(BWV, ".foregroundStyle(Palette.secondaryText)", n=1, after=line_fn), S(BWV, "HStack(spacing: 6) {", n=1, after=line_fn), S(STORE, "var background: [HubBackgroundTask] {")],
        "above the composer while the chat's `background` is not empty, left-aligned: terminal type(13), the title type(13) medium `secondaryText` on one line, 6 apart",
        t3 + "the iPhone app's `ThreadStatusLine` (apps/mobile/src/features/threads/thread-context-divider.tsx:68-117) closes the feed with SF Symbol `terminal` 13, the title text-xs medium muted, 6 apart; AK.AI keeps its caption size 13.")
    row("Background line title", None, "—",
        [S(BWV, 'return String(localized: "Running \\(tasks.count) commands")'), S(BWV, 'String(localized: "Running a command")'), xc("Running · %@", "В фоне · %@"), xc("Running a command", "Команда в фоне")],
        "one command: “Running · <description>” / «В фоне · <описание>», without a description “Running a command” / «Команда в фоне»; several: “Running 2 commands” / «В фоне: 2 команды»",
        t3 + "`Running · <command>`, `Running a command`, `Running 2 commands` (packages/client-runtime/src/state/threadExecution.ts:840-909). **Deviation.** Russian says «В фоне», Andrei's word for it.")
    row("Stop", None, "—",
        [S(BWV, "Button(action: { onStop(nil) }) {"), S(BWV, ".appFont(size: Metrics.type(13), weight: .medium)", n=2, after=line_fn), S(BWV, ".foregroundStyle(Palette.text)", n=1, after=line_fn),
         S(BWV, '.accessibilityLabel(Text("Stop background work"))', n=1, after=line_fn), S(STORE, "func stopBackground(_ task: HubBackgroundTask? = nil) {")],
        "after a “·”: “Stop” / «Остановить» type(13) medium `text`, spoken “Stop background work”; stops every command of the chat at once with `POST /api/sessions/{id}/background/stop`, no confirmation",
        t3 + "` · ` then `Stop` (font-t3-medium text-xs foreground), accessibility label “Stop background work” (ThreadDetailScreen.tsx:796-819). Claude Code stops a task with `x` in `/tasks`, also without a confirmation.")
    row("Background work sheet", None, "—",
        [S(BWV, ".sheet(isPresented: $showsDetails) {"), S(BWV, ".popover(isPresented: $showsDetails, arrowEdge: .top) {"), S(BWV, '.navigationTitle("Background work")'),
         S(BWV, ".padding(.vertical, 14)", n=1, after=list_fn), S(BWV, "HStack(spacing: 12) {", n=1, after=list_fn), S(BWV, ".frame(height: 0.5)", n=1, after=list_fn)],
        "tapping the title opens “Background work” / «Фоновая работа» (a sheet on the iPhone, a popover on the Mac): per command terminal, the description type(15) medium, “Command · 4:12” type(13) `secondaryText` with a live timer, and its own Stop; 12 apart, 14 above and below, a hairline under each; it closes when the last command stops",
        t3 + "`ThreadBackgroundWorkSheet.tsx`: title `Background work`, rows with a symbol, the label (text-sm medium) and the kind (text-xs muted), gap 12, py 14, border-b; empty `Nothing running in the background.`. **Deviation.** Each row has its own Stop (the server stops one command by `task_id`), the sheet closes instead of showing the empty text, and the timer comes from T3's web banner and Claude's desktop task chips.")
    row("Chat with background work", None, "— (no such state)",
        [S(CHL, "let status: ChatStatus = state == .working ? .working : (state == .background ? .background : (unread ? .ready : .idle))"),
         S(CHL, "case .working, .background:", n=1, after="struct ChatStatusMark: View {"),
         S(CHL, '.help(status == .background ? Text("Running in the background") : Text("Claude is working"))'),
         S(CHL, "case .idle, .working, .background:", n=1, after=chat_row), S(STORE, "return conversation.background.isEmpty ? .idle : .background"), xc("Running in the background", "Работает в фоне")],
        "the pulsing AK.AI mark left of the name, as while Claude answers, with the time on the right, while the chat has background commands and no run; on the project screen and on a collapsed group's header too; tooltip and the row's value “Running in the background” / «Работает в фоне»",
        t3 + "the sidebar shows a grey `Waiting` dot while background work holds a thread (apps/web/src/components/Sidebar.logic.ts:1023-1139). **Deviation.** Ilya's spec (Task 2): background work is shown with the same pulsing mark as an answer in progress, so one look means «Claude is busy»; the tooltip and VoiceOver still tell them apart.")
    row("Unread chat, spoken", None, "—",
        [S(CHL, '.accessibilityValue(state == .idle && unread ? Text("Unread") : activityLabel(state))'), xc("Unread", "Не прочитано")],
        "the row's value “Unread” / «Не прочитано» while it shows the unread dot", "AK.AI's own: VoiceOver and the probes read the dot.")
    row("Answer after waking up", None, "—",
        [S(CMV, 'QueuedCaption(text: "Background work finished", identifier: "message-wake", systemImage: "terminal")'), S(STORE, "wake: row.wake ? true : nil"), xc("Background work finished", "Фоновая работа завершена"),
         S(MLV, "canRegenerate: !message.isWake && message.id == lastAssistantID && conversationState != .loading,")],
        "a separate Claude message, live or from history (`wake: true`), with the queued caption's look above it: terminal type(12), “Background work finished” / «Фоновая работа завершена»; no Regenerate",
        "From Claude Code: a finished background command puts a ● line `Background command \"<description>\" completed (exit code 0)` into the transcript before Claude's new turn (CHANGELOG 2.1.0). The history row has no description or exit code, so the caption names neither. T3 Code shows the new message as an ordinary turn.")


def resolve(loc, files, errors):
    lines = files.get(loc)
    if lines is None:
        errors.append(f"{loc.side}: {loc.path}: file not found")
        return None
    start, end = 0, len(lines)

    def hits(pattern, lo, hi):
        regex = re.compile(pattern if isinstance(pattern, Rx) else re.escape(pattern))
        return [i for i in range(lo, hi) if regex.search(lines[i])]

    for k, anchor in enumerate(loc.after):
        found = hits(anchor, start, end)
        if k == 0 and len(found) != 1:
            errors.append(f"{loc.side}: {loc.path}: anchor {anchor!r} matched {len(found)} times, expected 1")
            return None
        if not found:
            errors.append(f"{loc.side}: {loc.path}: anchor {anchor!r} not found after line {start}")
            return None
        start = found[0] + 1
    if loc.before is not None:
        found = hits(loc.before, start, end)
        if not found:
            errors.append(f"{loc.side}: {loc.path}: end anchor {loc.before!r} not found after line {start}")
            return None
        end = found[0]
    found = hits(loc.pattern, start, end)
    scope = f" (lines {start + 1}–{end})" if loc.after or loc.before else ""
    if loc.n is None:
        if len(found) != 1:
            errors.append(f"{loc.side}: {loc.path}{scope}: {loc.pattern!r} matched {len(found)} times, expected 1")
            return None
        index = found[0]
    else:
        if len(found) < loc.n:
            errors.append(f"{loc.side}: {loc.path}{scope}: {loc.pattern!r} matched {len(found)} times, wanted occurrence {loc.n}")
            return None
        index = found[loc.n - 1]
    return index + 1, lines[index].strip()


class Files:
    def __init__(self, conduit, rev):
        self.roots = {"conduit": conduit, "akai": ROOT}
        self.rev = rev
        self.cache = {}

    def read(self, side, path):
        path, _, rev = path.partition("@")
        rev = rev or (self.rev if side == "akai" else "")
        if rev:
            result = subprocess.run(["git", "-C", str(self.roots[side]), "show", f"{rev}:{path}"], capture_output=True, text=True)
            return result.stdout if result.returncode == 0 else None
        file = self.roots[side] / path
        return file.read_text(encoding="utf-8") if file.is_file() else None

    def get(self, loc):
        key = (loc.side, loc.path)
        if key not in self.cache:
            text = self.read(*key)
            self.cache[key] = None if text is None else text.splitlines()
        return self.cache[key]


def as_list(value):
    if value is None:
        return []
    return list(value) if isinstance(value, (list, tuple)) else [value]


def cell(text):
    return str(text).replace("|", "\\|").replace("\n", " ")


def refs(resolved):
    if not resolved:
        return "—"
    return "<br>".join(f"`{path}:{line}`" for path, line, _ in resolved)


def conduit_commit(conduit):
    result = subprocess.run(["git", "-C", str(conduit), "rev-parse", "--short=8", "HEAD"], capture_output=True, text=True)
    return result.stdout.strip() if result.returncode == 0 else "unknown"


INTRO = """# AK.AI ↔ Conduit design mapping

Generated by `docs/tools/design_mapping.py`; do not edit by hand. Regenerate after changing any mapped Swift file:

```
python3 docs/tools/design_mapping.py --conduit ~/projects/conduit-fork
```

Every row finds its lines by pattern, and the script exits non-zero, listing every pattern that matches no line or more than one, so the line numbers are those of the sources it ran on. `--check` verifies that this file is current; `--rev <commit>` reads the AK.AI sources from a commit instead of the working tree; `--show` prints every matched line. Conduit paths are relative to the Conduit repository (commit `{commit}`), AK.AI paths to this repository; a Conduit path ending in `@<revision>` is code Conduit has since removed, read with `git show <revision>:<path>`. {rows} rows.

Values are light / dark where they differ. “a% / b%” is textPrimary (0xFF000000 light, 0xFFECECEC dark) at that alpha. Sizes are points.

**Mac rule.** Conduit is a phone/tablet app, and AK.AI's Mac app uses Conduit's tablet layout. Font and control sizes go through `Metrics.type(x) = x / 1.15`, because the Mac default text scale is 1.15, so the Mac renders x points at the default scale. Paddings and radii are raw points on both platforms.

In Note, **Deviation** marks a deliberate difference and **Differs** a difference that is not one of them.
"""


def render(resolved_rows, commit):
    out = [INTRO.format(commit=commit, rows=len(resolved_rows))]
    sections = []
    for entry in resolved_rows:
        if entry[0] not in sections:
            sections.append(entry[0])
    for name in sections:
        out.append(f"\n## {name}\n")
        out.append("| Element | Conduit | Conduit value | AK.AI | AK.AI value | Note |")
        out.append("|---|---|---|---|---|---|")
        for entry_section, element, conduit, conduit_value, akai, akai_value, note in resolved_rows:
            if entry_section != name:
                continue
            out.append("| " + " | ".join([
                cell(element), refs(conduit), cell(conduit_value), refs(akai), cell(akai_value), cell(note),
            ]) + " |")
    return "\n".join(out) + "\n"


def build():
    mac_rule()
    palette()
    metrics()
    chrome()
    composer()
    primary_disc()
    model_pill()
    top_bar()
    user_bubble()
    assistant()
    reasoning()
    markdown()
    code_block()
    empty_state()
    message_list()
    sidebar()
    sidebar_projects()
    recency()
    phone_drawer()
    prompt_cards()
    message_files()
    file_viewer()
    dictation()
    connections()
    streaming_fade()
    background_work()
    mac()


def main():
    parser = argparse.ArgumentParser(description="Generate docs/design-mapping.md")
    parser.add_argument("--conduit", required=True, type=Path, help="Conduit checkout")
    parser.add_argument("--rev", help="read AK.AI sources from this git revision instead of the working tree")
    parser.add_argument("--check", action="store_true", help="fail if docs/design-mapping.md is not current")
    parser.add_argument("--show", action="store_true", help="print every matched line")
    args = parser.parse_args()
    conduit = args.conduit.expanduser().resolve()
    build()
    files = Files(conduit, args.rev)
    errors = []
    resolved_rows = []
    for name, element, conduit_locs, conduit_value, akai_locs, akai_value, note in ROWS:
        sides = []
        for locs in (conduit_locs, akai_locs):
            resolved = []
            for loc in as_list(locs):
                hit = resolve(loc, files, errors)
                if hit:
                    resolved.append((loc.path, *hit))
            sides.append(resolved)
        resolved_rows.append((name, element, sides[0], conduit_value, sides[1], akai_value, note))
        if args.show:
            print(f"[{name}] {element}")
            for label, resolved, value in (("C", sides[0], conduit_value), ("A", sides[1], akai_value)):
                print(f"  {label} {value}")
                for path, line, text in resolved:
                    print(f"      {path}:{line}: {text}")
    if errors:
        print(f"{len(errors)} unresolved pattern(s):", file=sys.stderr)
        for error in errors:
            print(f"  {error}", file=sys.stderr)
        return 1
    text = render(resolved_rows, conduit_commit(conduit))
    if args.check:
        current = OUT.read_text(encoding="utf-8") if OUT.is_file() else ""
        if current != text:
            print(f"{OUT.relative_to(ROOT)} is out of date", file=sys.stderr)
            return 1
        print(f"{OUT.relative_to(ROOT)} is current ({len(resolved_rows)} rows)")
        return 0
    OUT.write_text(text, encoding="utf-8")
    print(f"wrote {OUT.relative_to(ROOT)}: {len(resolved_rows)} rows")
    return 0


if __name__ == "__main__":
    sys.exit(main())
