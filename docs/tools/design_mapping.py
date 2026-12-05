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
RST = "lib/features/navigation/utils/recency_stamp_label.dart"
RS = "packages/conduit_core/lib/utils/recency_sections.dart"
SL = "packages/conduit_core/lib/features/navigation/sidebar_layout.dart"
DSN = "packages/conduit_core/lib/features/navigation/providers/drawer_section_notifiers.dart"
CLD = "packages/conduit_markdown/lib/src/code_language.dart"
EN = "lib/l10n/app_en.arb"
RU = "lib/l10n/app_ru.arb"

APP = "Akai/Application/AkaiApp.swift"
PAL = "Akai/UI/Shared/Theme/Palette.swift"
SCALE = "Akai/UI/Shared/Components/TextScale.swift"
COMP = "Akai/UI/Shared/Chat/Components/ComposerView.swift"
MSV = "Akai/UI/Shared/Chat/Components/ModelSelectorView.swift"
CMV = "Akai/UI/Shared/Chat/Components/ChatMessages/ChatMessageView.swift"
MDK = "Akai/UI/Shared/Chat/Components/ChatMessages/MarkdownColours.swift"
CBV = "Akai/UI/Shared/Chat/Components/ChatMessages/CodeBlockView.swift"
CL = "Akai/UI/Shared/Chat/Components/ChatMessages/CodeLanguage.swift"
ECV = "Akai/UI/Shared/Chat/Components/EmptyConversaitonView.swift"
MLV = "Akai/UI/Shared/Chat/Components/MessageListVIew.swift"
REC = "Akai/UI/Shared/Chat/Components/Recorder/RecordingView.swift"
IOS = "Akai/UI/iOS/ChatView_iOS.swift"
MAC = "Akai/UI/macOS/Chat/ChatView_macOS.swift"
MIN = "Akai/UI/macOS/Chat/Components/InputFields_macOS.swift"
SBV = "Akai/UI/Shared/Sidebar/SidebarView.swift"
CHL = "Akai/UI/Shared/Sidebar/Components/ConversationHistoryListView.swift"
XC = "Akai/Localizable.xcstrings"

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


def palette_pair(element, light, dark, conduit_light, conduit_dark, swift, swift_light, swift_dark, note="", extra=()):
    row(f"{element} · light", [light, *extra], conduit_light, S(PAL, swift), swift_light, note)
    row(f"{element} · dark", [dark, *extra], conduit_dark, S(PAL, swift), swift_dark, note)


def mac_rule():
    section("Mac rule")
    row("Default text scale", None, "— (phone/tablet only)",
        S(SCALE, "isMac ? 1.15 : 1.0"), "1.15 on Mac, 1.0 on iOS",
        "AK.AI's Mac app uses Conduit's tablet layout.")
    row("`Metrics.type(x)`", None, "—",
        S(PAL, "size / CGFloat(TextScale.platformDefault)"), "x / 1.15 on Mac, x on iOS",
        "Fonts and control sizes; the Mac renders x pt at the default scale. Paddings and radii are raw points on both.")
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
                 "static let background = dynamic(0xFFFFFF, 0x000000)", "0xFFFFFF", "0x000000",
                 extra=(C(EXT, "Color get surfaceBackground => surfaces.background;"),))
    palette_pair("`container` ← `surfaceContainer`",
                 reg("card", "FFF4F4F4"), reg("card", "FF141414", True),
                 "lerp(background, card 0xFFF4F4F4, 0.5) = 0xFFFAFAFA", "lerp(background, card 0xFF141414, 0.5) = 0xFF0A0A0A",
                 "static let container = dynamic(0xFAFAFA, 0x0A0A0A)", "0xFAFAFA", "0x0A0A0A",
                 extra=(C(EXT, "container: Color.lerp(variant.background, variant.card, 0.5)!,"),))
    palette_pair("`containerHighest` ← `surfaceContainerHighest`",
                 reg("card", "FFF4F4F4"), reg("card", "FF141414", True), "card 0xFFF4F4F4", "card 0xFF141414",
                 "static let containerHighest = dynamic(0xF4F4F4, 0x141414)", "0xF4F4F4", "0x141414",
                 extra=(C(EXT, "containerHighest: variant.card,"),))
    palette_pair("`sidebar` ← `surfaceBackground`",
                 reg("background", "FFFFFFFF"), reg("background", "FF000000", True), "0xFFFFFFFF", "0xFF000000",
                 "static let sidebar = background", "= `background`", "= `background`",
                 "Conduit's sidebar draws `surfaceBackground`, not the palette's `sidebarBackground` (0xFFF4F4F4 light).",
                 extra=(C(SP, "final surface = theme.surfaceBackground;"),))
    palette_pair("`userBubble` ← `chatBubbleUser`",
                 gen("neutralTone20", "FFF4F4F4"), gen("neutralTone40", "FF1A1A1A", True),
                 "neutralTone20 0xFFF4F4F4", "neutralTone40 0xFF1A1A1A",
                 "static let userBubble = dynamic(0xF4F4F4, 0x1A1A1A)", "0xF4F4F4", "0x1A1A1A",
                 extra=(C(EXT, "isDark ? tokens.neutralTone40 : tokens.neutralTone20;", n=1, after="Color get chatBubbleUser =>"),))
    palette_pair("`control` ← palette `accent`",
                 reg("accent", "FFECECEC"), reg("accent", "FF232323", True), "0xFFECECEC", "0xFF232323",
                 "static let control = dynamic(0xECECEC, 0x232323)", "0xECECEC", "0x232323")
    palette_pair("`border` ← `border` / `cardBorder`",
                 reg("border", "FFE5E5E5"), reg("border", "FF1E1E1E", True), "0xFFE5E5E5", "0xFF1E1E1E",
                 "static let border = dynamic(0xE5E5E5, 0x1E1E1E)", "0xE5E5E5", "0x1E1E1E",
                 extra=(C(EXT, "Color get cardBorder => surfaces.border;"),))
    palette_pair("`divider` ← `dividerColor`",
                 gen("neutralTone20", "FFF4F4F4"), gen("neutralTone40", "FF1A1A1A", True),
                 "neutralTone20 0xFFF4F4F4", "neutralTone40 0xFF1A1A1A",
                 "static let divider = dynamic(0xF4F4F4, 0x1A1A1A)", "0xF4F4F4", "0x1A1A1A",
                 extra=(C(EXT, "isDark ? tokens.neutralTone40 : tokens.neutralTone20;", n=1, after="Color get dividerColor =>"),))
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
        [S(PAL, "if shadow && colorScheme == .light {"), S(PAL, "func chromeSurface(_ shape: some Shape, shadow: Bool = false) -> some View {"), S(COMP, ".chromeSurface(ComposerShape(), shadow: true)")],
        "light only, where `shadow: true`: the composer shell",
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
        S(PAL, "stops: zip(alphas, [0, 0.3, 0.65, 1])"), "0, 0.3, 0.65, 1")
    row("`ChromeFade` ignores touches", C(FADE, "return IgnorePointer("), "IgnorePointer",
        S(PAL, ".allowsHitTesting(false)", n=1, after="struct ChromeFade: View {"), "no hit testing")
    row("Top fade height", C(FADE, "const double kConduitChromeFadeHeight = 30.0;"), "30 below the bar",
        S(IOS, ".padding(.bottom, -30)"), "30 below the header")
    row("Bottom fade height", C(CP, "fadeHeight: Spacing.md,"), "Spacing.md 16",
        [S(IOS, ".padding(.top, -16)"), S(MAC, ".padding(.top, -16)")], "16 above the composer stack")
    row("Spacer above the composer", C(CP, "const SizedBox(height: Spacing.xl),"), "Spacing.xl 32",
        [S(IOS, ".padding(.top, 32)"), S(MAC, ".padding(.top, 32)")], "32")


def composer():
    section("Composer")
    compact = "key: const ValueKey('compact-composer-content'),"
    expanded = "key: const ValueKey('composer-expanded-input'),"
    mic = "Widget _buildInlineMicAction(bool voiceAvailable, {double? size}) {"
    composer_line = rx(r"^\s*composer$")
    row("Shell surface", C(MCI, "if (conduitSupportsNativeGlass() && _isRouteVisible) {"), "glass, or the fallback shell",
        S(COMP, ".chromeSurface(ComposerShape(), shadow: true)"), "`chromeSurface(ComposerShape(), shadow: true)`")
    row("Inner horizontal inset", C(MCI, "static const double _composerHorizontalInset = Spacing.sm;"), "Spacing.sm 8",
        S(COMP, ".padding(.horizontal, 8)"), "8")
    row("Control size", C(MCI, "static const double _composerControlSize = TouchTarget.minimum;"), "44",
        S(COMP, "(Metrics.control * scale).rounded()"), "`Metrics.control` × scale = 44")
    row("Gap between controls", C(MCI, "const SizedBox(width: Spacing.xs),", n=2, after=compact), "Spacing.xs 4",
        S(COMP, "var spacing: CGFloat = 4"), "4")
    row("Text size", [C(MCI, "AppTypography.chatMessageStyle.copyWith(", n=1, after="TextStyle _composerInputTextStyle(bool isRecording) =>"), apple("bodyLargeStyle", 17)],
        "chatMessageStyle 17, w400", [S(IOS, ".appFont(size: Metrics.composerSize)"), S(MIN, ".appFont(size: Metrics.composerSize)")], "`Metrics.composerSize` = type(17)")
    row("Unfocused text alpha", C(MCI, "textLabel.withValues(alpha: 0.88),"), "0.88, 1 when focused",
        [S(IOS, ".foregroundStyle(Palette.text.opacity(isFocusedInput ? 1 : 0.88))"), S(MIN, ".foregroundStyle(Palette.text.opacity(isFocusedInput ? 1 : 0.88))")],
        "0.88, 1 when focused", "Conduit also goes to 1 while the field has text or is recording.")
    row("Placeholder text", [C(MCI, "AppLocalizations.of(context)!.messageHintText;"), C(EN, '"messageHintText": "Ask Conduit",'), C(RU, '"messageHintText": "Спросите Conduit",')],
        "messageHintText “Ask Conduit” / «Спросите Conduit»", [S(COMP, 'Text("Ask AK.AI")'), xc("Ask AK.AI", "Спросите AK.AI")], "“Ask AK.AI” / «Спросите AK.AI»",
        "Same wording with the product name.")
    row("Placeholder colour", [C(MCI, "final Color placeholderColor = context.conduitTheme.textSecondary"), C(MCI, ".withValues(alpha: 0.5);")],
        "textSecondary 50%", S(COMP, ".foregroundStyle(Palette.secondaryText.opacity(0.5))"), "`secondaryText` 50%")
    row("Compact/expanded switch", [C(MCI, "final isMultiline = lineCount > 1;"), C(MCI, "!_isMultiline &&")], "expanded when the text needs more than one line",
        [S(COMP, "expandable && height(of: subviews[1], width: compactFieldWidth(width, mic: subviews.count == 4)) > control * 0.7"), S(IOS, "expandable: !message.isEmpty,"), S(MIN, "expandable: !message.isEmpty,")],
        "expanded when the field is taller than 0.7 × 44 (one 17 pt line is about 22, two about 44); never while empty",
        "Both measure at the compact field width.")
    row("Compact row: text start", [C(MCI, "contentPadding: const EdgeInsets.symmetric(", n=1, after=compact), C(MCI, "vertical: Spacing.xs,", n=1, after=compact)],
        "44 + 4, no horizontal text padding: 48 from the inset",
        S(COMP, "at: CGPoint(x: bounds.minX + control + spacing, y: bounds.midY - fieldHeight / 2),"), "44 + 4 = 48 from the inset")
    row("Compact row: mic and send", [C(MCI, "alignment: AlignmentDirectional.centerEnd,", n=1, after=mic), C(MCI, "static const double _composerTrailingAccessoryInset ="),
                                      C(MCI, "showMic: !_isRecording && !_hasText && voiceAvailable && !isGenerating,")],
        "mic glyph right-aligned in its 44 box with a 6 pt end inset, no gap before the send disc; mic hidden while there is text, while dictating and during a reply",
        [S(COMP, "subviews[2].place(at: CGPoint(x: bounds.maxX - control * 2, y: rowY), proposal: square)"), S(COMP, "send.place(at: CGPoint(x: bounds.maxX - control, y: rowY), proposal: square)"),
         S(COMP, ".frame(maxWidth: .infinity, alignment: trailingInset == nil ? .center : .trailing)"), S(REC, 'ComposerIcon(systemImage: "mic", trailingInset: 6)'),
         S(IOS, "showsMic: message.isEmpty && !isRecording,"), S(MIN, "showsMic: message.isEmpty && !isRecording,"), S(COMP, "if showsMic && conversationStore.conversationState != .loading {")],
        "mic glyph right-aligned in its 44 box with a 6 pt end inset, no gap before the send disc; mic hidden while there is text, while dictating and during a reply")
    row("Expanded layout", [C(MCI, "padding: const EdgeInsets.fromLTRB(", n=1, after=expanded), C(MCI, "horizontal: Spacing.sm,", n=1, after=expanded),
                            C(MCI, "vertical: Spacing.xs,", n=1, after=expanded)],
        "field padding 8 on all sides, text padding 8 h / 4 v: text 12 from the top, 16 from the shell edge, 12 above the control row",
        [S(COMP, "at: CGPoint(x: bounds.minX + 8, y: bounds.minY + 12),"), S(COMP, "return CGSize(width: width, height: 12 + height(of: subviews[1], width: width - 16) + 12 + control)")],
        "field 8 inside the 8 inset (16 from the edge), 12 from the top, 12 above the control row")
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
        S(COMP, ".animation(.interactiveSpring(response: 0.2, dampingFraction: 1), value: pressed)"), "response 0.2, damping 1")
    row("Press dim", [C(CPB, "static const double pressedDim = 0.2;"), C(CPB, "final page = Theme.of(context).scaffoldBackgroundColor;")], "fill blends 20% toward the page; glyph unchanged",
        S(COMP, ".overlay(Circle().fill(Palette.background.opacity(pressed ? 0.2 : 0)))"), "`background` at 20% over the fill, under the glyph")
    row("Send glyph", C(MCI, "iosSymbol: hasUploadsInProgress ? null : 'arrow.up',"), "arrow.up",
        S(COMP, 'PrimaryDisc(systemImage: "arrow.up", enabled: canSend)'), "arrow.up")
    row("Stop glyph", C(MCI, "iosSymbol: 'stop.fill',"), "stop.fill", S(COMP, 'PrimaryDisc(systemImage: "stop.fill", enabled: true)'), "stop.fill")
    row("Voice glyph", C(MCI, "iosSymbol: 'waveform',"), "waveform", S(COMP, 'PrimaryDisc(systemImage: "waveform", enabled: true)'), "waveform")


def model_pill():
    section("Model pill")
    untitled = "const horizontalInset = 13.0;"
    row("Branch", C(CP, "showsTitle: _headerShowsTitle,"), "chat page always uses the titled selector",
        S(MSV, "struct ModelPill: View {"), "one layout", "AK.AI's values below follow Conduit's titled branch, without the title.")
    row("Side insets", [C(TB, "const double _kConduitTitledPillInset = 14;"), C(TB, untitled)], "titled 14 (untitled 13)",
        S(MSV, ".padding(.horizontal, 14)"), "14")
    row("Width", [C(TB, "width.clamp(math.min(96.0, widget.maxWidth), widget.maxWidth);"), C(TB, "const double kConduitAdaptiveToolbarMaxModelSelectorWidth = 320;")],
        "96 … 320", S(MSV, ".frame(minWidth: 96, maxWidth: 320)"), "96 … 320")
    row("Height", C(TB, "double baseExtent = TouchTarget.minimum,"), "44", S(MSV, ".scaledFrame(height: Metrics.control)"), "type(44)")
    row("Label", [C(TB, "fontSize: 17,", n=1, after="const TextStyle _kConduitNativeModelTitleStyle = TextStyle("),
                  C(TB, "fontWeight: FontWeight.w400,", n=1, after="const TextStyle _kConduitNativeModelTitleStyle = TextStyle(")],
        "17 w400 textPrimary", [S(MSV, ".appFont(size: Metrics.type(17))"), S(MSV, ".foregroundStyle(Palette.text)", n=1)], "type(17) regular `text`")
    row("Chevron size", C(TB, "const double kConduitModelSelectorChevronExtent = 13;"), "chevron_down 13",
        [S(MSV, 'Image(systemName: "chevron.down")', n=2), S(MSV, ".appFont(size: Metrics.type(13), weight: .semibold)")], "chevron.down type(13) semibold")
    row("Chevron colour", [C(TB, "color: style.color ?? theme.textPrimary,"), C(TB, "color: context.conduitTheme.iconSecondary,", n=1, after=untitled)],
        "titled: label colour textPrimary (untitled: iconSecondary)", S(MSV, ".foregroundStyle(Palette.text)", n=2), "`text`, the label colour")
    row("Label–chevron gap", [C(TB, "double chevronGapAt(double size) => size < 12 ? 3.0 : 6.0;"), C(TB, "const SizedBox(width: Spacing.xs),", n=1, after=untitled)],
        "titled 6 at 13 pt (untitled 4)", S(MSV, "HStack(spacing: 6) {"), "6")
    row("Glass capsule", C(TB, "final borderRadius = BorderRadius.circular(height / 2);", n=1, after="Widget buildConduitAdaptiveToolbarPillSurface({"),
        "glass, radius height / 2", S(MSV, "content.chromeSurface(Capsule())"), "`chromeSurface(Capsule())`")
    row("Chat title in the pill (iOS)", [C(TB, "const double _kConduitTitledPillTitleSize = 15;"), C(TB, "const double _kConduitTitledPillSubtitleSize = 12;")],
        "scrolled: title 15 w600 (−0.23 tracking, down to 13) over the model at 12 in textSecondary with a 9 chevron 3 apart; spring stiffness 600, critically damped",
        [S(MSV, ".appFont(size: Metrics.type(15), weight: .semibold)"), S(MSV, ".tracking(-0.23)"), S(MSV, ".minimumScaleFactor(13.0 / 15.0)"), S(MSV, ".appFont(size: Metrics.type(12))"),
         S(MSV, ".appFont(size: Metrics.type(9), weight: .semibold)"), S(MSV, "HStack(spacing: 3) {"), S(MSV, ".animation(.interpolatingSpring(stiffness: 600, damping: 49), value: title)"),
         S(IOS, "ModelPill(accountStore: accountStore, title: headerShowsTitle ? conversationStore.selectedConversation?.name : nil)")],
        "the same sizes and spring (damping 49 = 2√600); title and model line cross-fade instead of Conduit's morph",
        DEVIATION + "Cross-fade with a slight scale instead of the model line morphing into the subtitle.")
    row("Pill title trigger", [C(CP, "if (currentlyShowing) return scrolledFromTop > 8.0;"), C(CP, "if (!contentOverflowsViewport) return false;"), C(CP, "return scrolledFromTop > 20.0;", n=1, after="if (!contentOverflowsViewport) return false;")],
        "shows past 20 pt of scroll when the content overflows; hides back at 8 pt",
        [S(MLV, "return showing ? scrolled > 8 : overflows && scrolled > 20"), S(MLV, "if #available(iOS 18, macOS 15, *), enabled {")],
        "the same thresholds; iOS 18+ (`onScrollGeometryChange`), none on iOS 17")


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
        S(CMV, ".background(Palette.userBubble, in: RoundedRectangle(cornerRadius: 20, style: .continuous))"), "20 continuous")
    row("Fill", C(UMB, "color: theme.chatBubbleUser,"), "chatBubbleUser",
        S(CMV, ".background(Palette.userBubble, in: RoundedRectangle(cornerRadius: 20, style: .continuous))"), "`userBubble`")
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
        S(MLV, ".padding(.bottom, message.isUser ? 24 : 16)"), "24")
    row("Text", [C(UMB, "style: AppTypography.chatMessageStyle.copyWith("), C(UMB, "color: theme.chatBubbleUserText,"), apple("bodyLargeStyle", 17)],
        "chatMessageStyle 17, chatBubbleUserText", [S(MDK, "FontSize((Metrics.userMessageSize * scale).rounded())"), S(MDK, "ForegroundColor(Palette.text)", n=1, after="static func user(")],
        "`userMessageSize` 17, `text`")
    row("Attachments to bubble", C(UMB, "if (hasText) const SizedBox(height: Spacing.xs),"), "Spacing.xs 4 (also above a bubble without attachments)",
        [S(CMV, "VStack(alignment: .trailing, spacing: 4) {"), S(CMV, ".padding(.top, attachments.isEmpty ? 4 : 0)")], "4, also above a bubble without attachments")
    row("Edit and copy on hover (Mac)", C(UMB, "cupertinoIcon: CupertinoIcons.pencil,"), "Edit sits in the bubble's context menu",
        [S(CMV, 'actionButton("pencil", size: 17, help: "Edit") {'), S(CMV, ".padding(.trailing, -14)")],
        "hover row under the bubble: pencil 17 and copy, pulled 14 into the trailing edge", "AK.AI's own Mac affordance; Conduit has no action row under user messages.")


def assistant():
    section("Assistant message")
    copy_anchor = "static const Duration _copiedConfirmationDuration = Duration("
    row("No bubble, space below", C(AMW, "margin: const EdgeInsets.only(bottom: 16),"), "no fill, bottom 16",
        S(MLV, ".padding(.bottom, message.isUser ? 24 : 16)"), "no fill, bottom 16")
    row("Text", [C(MDS, "final chatBody = AppTypography.chatMessageStyle;"), C(MDS, "color: theme.textPrimary,", n=1, after="final bodyStyle = chatBody.copyWith(")],
        "chatMessageStyle 17, textPrimary", [S(MDK, "FontSize((Metrics.messageSize * scale).rounded())", n=1, after="static func assistant("), S(MDK, "ForegroundColor(Palette.text)", n=1, after="static func assistant(")],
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
         S(STORE, "pendingReasoningSeconds += max(0, Int(Date.now.timeIntervalSince(started).rounded()))"), xc("Thought for %@", "Думал %@"), xc("Thoughts", "Мысли"), xc("Thinking…", "Думаю…")],
        "“Thinking…”, “Thought for {duration}”, “Thoughts” / «Думаю…», «Думал {duration}», «Мысли»; duration timed on the device from the first reasoning chunk to the first answer chunk, localized units (“5 секунд”)",
        "Conduit's server times the block and formats the duration in English only; reasoning in history has no timing here, so it reads “Thoughts” like Conduit's untimed blocks. «Думаю…» uses the ellipsis character.")
    row("Thinking row height", C(STF, "const double kStreamingTurnFooterRowHeight = 44;"), "44",
        S(CMV, ".scaledFrame(height: Metrics.control)"), "type(44)")
    row("Thinking mark", C(STF, "size: 28,"), "streaming orbit 28, textSecondary 75%",
        [S(CMV, 'Image("akai-mark")'), S(CMV, ".scaledFrame(width: Metrics.type(28), height: Metrics.type(28))")], "AK.AI mark type(28), pulsing 30–75%",
        DEVIATION + "Conduit's streaming orbit is replaced by the AK.AI mark.")
    row("Thinking label", [C(TSL, "widget.style ?? textTheme.bodyLarge ?? AppTypography.chatMessageStyle;"), C(TSL, "final restColor = theme.textSecondary;")],
        "bodyLarge 17, textSecondary",
        [S(CMV, ".appFont(size: Metrics.type(17))", n=1, after="struct ThinkingRow: View {"), S(CMV, ".foregroundStyle(Palette.secondaryText)", n=1, after="struct ThinkingRow: View {")],
        "type(17), `secondaryText`")
    row("Mark–label gap", C(STF, "start: Spacing.xs,"), "Spacing.xs 4", S(CMV, "HStack(spacing: 4) {", n=1, after="struct ThinkingRow: View {"), "4")


def markdown():
    section("Markdown")
    table_cell = ".tableCell { configuration in"
    row("Body size and leading", [C(MDS, "static const double readingLineHeight = 24;"), C(MDS, "height: readingLineHeight / bodyFontSize,")], "17 / 24",
        [S(MDK, "FontSize((Metrics.messageSize * scale).rounded())", n=1, after="static func assistant("), S(MDK, ".relativeLineSpacing(.em(0.22))")], "17, +0.22 em (SF 17 line ≈ 20.3 + 3.7 ≈ 24)")
    for level, size, style, text_style in (
        (1, 24, "displaySmallStyle", "textTheme.displaySmall,"),
        (2, 22, "headlineLargeStyle", "textTheme.headlineLarge,"),
        (3, 20, "headlineMediumStyle", "textTheme.headlineMedium,"),
        (4, 17, "headlineSmallStyle", "textTheme.headlineSmall,"),
        (5, 17, "titleLargeStyle", "textTheme.titleLarge,"),
        (6, 15, "titleMediumStyle", "textTheme.titleMedium,"),
    ):
        colour = "textSecondary" if level == 6 else "textPrimary"
        swift = f"heading(configuration, size: {size}, color: secondaryText)" if level == 6 else f"heading(configuration, size: {size})"
        akai_value = f"{size} semibold, `secondaryText`" if level == 6 else f"{size} semibold"
        conduit = [C(MDS, text_style), apple(style, size)]
        if level == 6:
            conduit.append(C(MDS, "color: theme.textSecondary,", n=1, after="h6: resolveHeadingStyle("))
        row(f"H{level}", conduit, f"{size} w600 {colour}", S(MDK, swift, n=1, after=f".heading{level} {{ configuration in"), akai_value,
            "Weight: `resolveHeadingStyle` sets w600." if level == 1 else ("h6 colour is textSecondary on both." if level == 6 else ""))
    row("Heading weight and leading", C(MDS, "return themedStyle?.copyWith(color: color, fontWeight: FontWeight.w600) ??"), "w600; line heights 1.25–1.33 from the type scale",
        [S(MDK, "FontWeight(.semibold)", n=1, after="private static func heading("), S(MDK, ".relativeLineSpacing(.em(0.125))")], "semibold; +0.125 em on every level",
        "Approximation: one extra leading for all heading levels.")
    row("Heading spacing", [C(MDS, "headingTopSpacing: Spacing.md - Spacing.xs,"), C(MDS, "headingBottomSpacing: Spacing.sm,")], "top 12, bottom 8",
        S(MDK, ".markdownMargin(top: 12, bottom: 8)"), "top 12, bottom 8")
    row("Paragraph spacing", C(MDS, "paragraphSpacing: Spacing.md,"), "16", S(MDK, ".markdownMargin(top: 0, bottom: 16)", n=1, after=".paragraph { configuration in"), "16")
    row("List item spacing", C(MDS, "listItemSpacing: Spacing.xs + Spacing.xxs,"), "6", S(MDK, ".markdownMargin(top: 6)"), "6")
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
    row("Blockquote spacing", C(MDS, "blockquoteSpacing: Spacing.md,"), "16", S(MDK, ".markdownMargin(top: 0, bottom: 16)", n=1, after=".blockquote { configuration in"), "16")
    row("Table text", [C(MDS, "static const double tableFontSize = 15;"), C(MDS, "static const double tableLineHeight = 20;")], "15 / 20",
        [S(MDK, "FontSize(.em(15.0 / 17))"), S(MDK, ".relativeLineSpacing(.em(0.15))")], "15, +0.15 em (≈ 20)")
    row("Table header", [C(MDS, "fontWeight: FontWeight.w600,", n=1, after="tableHeader: tableBase.copyWith("), C(MDS, "alpha: dark ? 0.08 : 0.04,")],
        "w600 on 4% / 8%", [S(MDK, "FontWeight(.semibold)", n=1, after=table_cell), S(MDK, "static let tableHeader = Palette.ink(0.04, 0.08)")], "semibold on 4% / 8%")
    row("Table radius", C(MDS, "tableRadius: AppBorderRadius.md,"), "12", S(MDK, ".clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))"), "12")
    row("Table rules", [C(MDS, "static const double tableRuleAlphaLight = 0.11;"), C(MDS, "static const double tableRuleAlphaDark = 0.2;")], "11% / 20%",
        [S(MDK, "static let tableRule = Palette.ink(0.11, 0.20)"), S(MDK, ".markdownTableBorderStyle(.init(color: tableRule))")], "11% / 20%")
    row("Table cell padding", [C(TBL, "horizontal: Spacing.md - Spacing.xs,"), C(TBL, "vertical: Spacing.sm + 1,")], "12 × 9",
        [S(MDK, ".padding(.horizontal, 12)"), S(MDK, ".padding(.vertical, 9)", n=1, after=table_cell)], "12 × 9")
    row("Table spacing", C(MDS, "tableSpacing: Spacing.md,"), "16", S(MDK, ".markdownMargin(top: 0, bottom: 16)", n=1, after=".table { configuration in"), "16")
    row("Thematic break", [C(BLK, "top: Spacing.xs,", n=1, after="Widget _renderHorizontalRule() {"), C(BLK, "bottom: style.paragraphSpacing + Spacing.xs,"),
                           C(BLK, "child: Container(height: BorderWidth.thin, color: style.dividerColor),")],
        "0.5 line in dividerColor; 20 above (previous block's 16 + 4) and 20 below",
        [S(MDK, ".overlay(divider)"), S(MDK, ".markdownMargin(top: 20, bottom: 20)")], "`Divider()` in `divider`; margins 20 / 20 (MarkdownUI collapses the top one with the paragraph's 16)")


def code_block():
    section("Code block")
    header = "padding: const EdgeInsetsDirectional.only(start: Spacing.md - Spacing.xs),"
    row("Fill", C(MDC, "final codeBackground = ink.withValues(alpha: isDark ? 0.09 : 0.04);"), "4% / 9%",
        [S(MDK, "static let secondaryBackground = Palette.codeBackground"), S(CBV, ".background(MarkdownColours.secondaryBackground)")], "`codeBackground` 4% / 9%")
    row("Border", [C(MDC, "final borderColor = ink.withValues(alpha: isDark ? 0.10 : 0.07);"), C(MDC, "border: Border.all(color: borderColor, width: BorderWidth.thin),")],
        "0.5 at 7% / 10%", [S(MDK, "static let border = Palette.ink(0.07, 0.10)"), S(CBV, ".stroke(MarkdownColours.border, lineWidth: 0.5)")], "0.5 at 7% / 10%")
    row("Radius", [C(MDS, "codeBlockRadius: AppBorderRadius.md,"), C(EXT, "static const double md = 12.0;")], "12",
        S(CBV, ".clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))"), "12 continuous")
    row("Spacing below", C(MDS, "codeBlockSpacing: Spacing.md,"), "16", S(CBV, ".markdownMargin(top: 0, bottom: 16)"), "16")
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
        [S(CBV, "FontSize(.em(13.0 / 17))"), S(CBV, ".relativeLineSpacing(.em(0.27))"), S(CBV, "FontFamilyVariant(.monospaced)")], "13, +0.27 em (≈ 19), monospaced")
    row("Code padding", [C(MDC, "static const double padding = Spacing.md - Spacing.xs;"), C(MDC, "static const double trailingPadding = Spacing.md;"),
                         C(MDC, "static const double verticalPadding = Spacing.sm + Spacing.xxs;")],
        "leading 12, trailing 16 (scrolling lines), vertical 10",
        [S(CBV, ".padding(.leading, 12)", n=2), S(CBV, ".padding(.trailing, 16)"), S(CBV, ".padding(.vertical, 10)")], "leading 12, trailing 16, vertical 10")


def empty_state():
    section("Empty state")
    row("Greeting size", C(CP, "static const double _emptyStateGreetingFontSize = 28;"), "28",
        S(ECV, ".appFont(size: Metrics.type(28), weight: .bold)"), "type(28)")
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
        [S(ECV, 'return first.isEmpty ? String(localized: "Hello") : String(localized: "Hello, \\(first)")'), xc("Hello, %@", "Привет, %@")],
        "“Hello, {first name}” / «Привет, {first name}»")


def message_list():
    section("Message list")
    row("Horizontal padding", [C(CP, "horizontalPadding: Spacing.inputPadding,"), C(EXT, "static const double inputPadding = 16.0;")], "Spacing.inputPadding 16",
        S(MLV, ".padding(.horizontal, 16)"), "16")
    row("Column width", None, "—", [S(MLV, ".frame(maxWidth: Metrics.column)"), S(MAC, ".frame(maxWidth: Metrics.column)", n=1)], "740",
        DEVIATION + "Message column max width 740 is AK.AI's own; the Mac composer shares it.")


def sidebar():
    section("Sidebar")
    header = rx(r"^\s*header$")
    searching = "if searching {"
    settings = "Button(action: onSettingsTap) {"
    row_fn = "private func row(_ conversation: Conversation) -> some View {"
    native_search = "if (nativeOnIOS26 && PlatformUiCapabilities.usesNativeIOS26) {"
    glass = "if #available(iOS 26, macOS 26, *) {"
    clear = 'Image(systemName: "xmark.circle.fill")'
    section_header = "struct SidebarSectionHeader: View {"
    pinned_header = 'SidebarSectionHeader(title: String(localized: "Pinned"), first: true, expanded: $showPinned)'
    recent_header = 'SidebarSectionHeader(title: String(localized: "Recent"), first: pinned.isEmpty, expanded: $showRecent)'
    row("Background", [C(SP, "final surface = theme.surfaceBackground;"), C(SP, "final backgroundColor = context.conduitTheme.surfaceBackground;")],
        "surfaceBackground", S(SBV, ".background(Palette.sidebar.ignoresSafeArea())"), "`sidebar` = `background`")
    row("Header side insets", C(TB, "left: safePadding.left + Spacing.inputPadding,"), "16", S(SBV, ".padding(.horizontal, 16)", n=1, after=header), "16")
    row("Header vertical inset", [C(TB, "const double kConduitCupertinoToolbarHeight = 44;"), C(TB, "top: safePadding.top,")], "none: a 44 row from the safe-area top",
        [S(SBV, ".padding(.horizontal, 16)", n=1, after=header), S(SBV, "ScrollView {", n=1, after=header)], "none: the type(44) header row, then the list")
    row("Header gaps", [C(SP, "const SizedBox(width: Spacing.sm),", n=1), C(SIS, "spacing: 8,")], "8",
        [S(SBV, "HStack(spacing: 8) {", n=1), S(SBV, "Spacer(minLength: 8)")], "8")
    row("Profile button", [C(SUP, "const double _sidebarProfileAvatarSize = 36;"), C(SUP, "dimension: TouchTarget.minimum,"), C(SUP, "style: CNButtonStyle.glass,")],
        "avatar 36 in a 44 glass circle",
        [S(SBV, ".scaledFrame(width: Metrics.type(36), height: Metrics.type(36))"), S(SBV, ".scaledFrame(width: Metrics.control, height: Metrics.control)", n=1, after=settings),
         S(SBV, ".chromeSurface(Circle())", n=1, after=settings)], "type(36) in type(44), `chromeSurface(Circle())`")
    row("Monogram gradient", [C(SMA, "begin: Alignment.topCenter,"), C(SMA, "end: Alignment.bottomCenter,")], "top → bottom, monogramTop → monogramBottom",
        S(SBV, ".background(Circle().fill(LinearGradient(colors: [Palette.monogramTop, Palette.monogramBottom], startPoint: .top, endPoint: .bottom)))"), "top → bottom")
    row("Monogram text", [C(SMA, "fontSize: rect.height * 0.4,"), C(SMA, "fontWeight: FontWeight.w600,"), C(SMA, "foreground: Color(0xFFFFFFFF),", n=1)],
        "0.4 × diameter, w600, white", [S(SBV, ".appFont(size: Metrics.type(36 * 0.4), weight: .semibold)"), S(SBV, ".foregroundStyle(.white)")], "0.4 × 36, semibold, white")
    row("Search and new chat buttons", [C(SIS, "key: const ValueKey<String>('sidebar-toolbar-actions'),"), C(SIS, "? ConduitToolbarActionCluster(")],
        "one glass capsule holding both (iOS 26)",
        [S(SBV, glass), S(SBV, ".chromeSurface(Capsule())", n=1, after=glass),
         S(SBV, ".chromeSurface(Circle())", n=1, after=(glass, "} else {")), S(SBV, ".chromeSurface(Circle())", n=2, after=(glass, "} else {"))],
        "one glass capsule holding both on iOS/macOS 26; two circles before")
    row("Search field", [C(CC, "return AdaptiveNativeSearchBar("), C(CC, "height: TouchTarget.minimum,", n=1, after=native_search)],
        "system search bar, 44 tall (iOS 26)", [S(SBV, ".scaledFrame(height: Metrics.control)"), S(SBV, ".chromeSurface(Capsule())", n=1, after=searching)], "type(44) glass capsule")
    row("Search icon and text", [C(CC, "prefixIcon: Icon(CupertinoIcons.search, color: hintColor, size: 16),"), C(CC, "style: AppTypography.standard.copyWith(color: textColor),", n=1),
                                 apple("bodyMediumStyle", 16)],
        "icon 16 in iconSecondary, text 16 (Flutter field)", [S(SBV, ".appFont(size: Metrics.type(16))", n=1, after=searching), S(SBV, ".appFont(size: Metrics.type(16))", n=2, after=searching)],
        "icon type(16) in `secondaryText`, text type(16)")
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
        [S(CHL, ".padding(.horizontal, 8)"), S(CHL, ".padding(.vertical, 1)")], "8 × 1")
    row("Row padding", [C(CT, "const double kSidebarRowHorizontalPadding = Spacing.md;"), C(CT, "vertical: Spacing.sm,", n=1, after="minHeight: kConversationTileMinHeight,")],
        "16 × 8 (content at 24)", [S(CHL, ".padding(.horizontal, 16)", n=1, after=row_fn), S(CHL, ".padding(.vertical, 8)", n=1, after=row_fn)], "16 × 8")
    row("Row min height", C(CT, "const double kConversationTileMinHeight = TouchTarget.minimum;"), "44", S(CHL, ".scaledFrame(minHeight: Metrics.control)"), "type(44)")
    row("Row radius", [C(CT, "borderRadius: BorderRadius.circular(AppBorderRadius.md),"), C(EXT, "static const double md = 12.0;")], "12",
        [S(CHL, "RoundedRectangle(cornerRadius: 12, style: .continuous)", n=1), S(CHL, "RoundedRectangle(cornerRadius: 12, style: .continuous)", n=2)], "12 continuous")
    row("Row selected", C(CT, ": (theme.isDark ? 0.13 : 0.08);"), "8% / 13%", S(CHL, ".fill(Palette.selection)"), "`selection` 8% / 13%")
    row("Row pressed", C(CT, "? (theme.isDark ? 0.19 : 0.13)"), "13% / 19%", S(CHL, ".fill(Palette.pressed)"), "`pressed` 13% / 19%")
    row("Row title", [C(CT, "AppTypography.sidebarTitleStyle.copyWith(height: 1.4);"), C(EXT, "static TextStyle get sidebarTitleStyle => bodyLargeStyle;"),
                      C(CT, "fontWeight: unread ? FontWeight.w600 : FontWeight.w400,"), C(CT, "color: theme.textPrimary,", n=1, after="final textStyle = sidebarRowTitleLineStyle().copyWith(")],
        "17 w400, w600 unread, textPrimary, line 1.4",
        [S(CHL, ".appFont(size: Metrics.type(17), weight: unread ? .semibold : .regular)"), S(CHL, ".foregroundStyle(Palette.text)", n=1, after="Text(conversation.name)")],
        "type(17) regular, semibold unread, `text`")
    row("Row date", [C(CT, "style: AppTypography.titleMediumStyle.copyWith(", n=1, after="semanticsLabel: stamp.spoken,"), apple("titleMediumStyle", 15),
                     C(CT, "color: context.conduitTheme.textSecondary,"), C(CT, "fontFeatures: const [FontFeature.tabularFigures()],")],
        "15 textSecondary, tabular figures",
        [S(CHL, ".appFont(size: Metrics.type(15))", n=1, after="Text(verbatim: RecencyStamp.text(conversation.updatedAt))"), S(CHL, ".monospacedDigit()")],
        "type(15) `secondaryText`, monospaced digits")
    row("Unread dot", [C(CT, "const double kSidebarUnreadDotDiameter = 8;"), C(CT, "color: theme.textPrimary,", n=1, after="key: const ValueKey<String>('conversation-unread-indicator'),"),
                       C(CT, "if (unread) ...[unreadDot, const SizedBox(width: Spacing.sm)],")],
        "8, textPrimary, 8 before the title", [S(CHL, ".frame(width: 8, height: 8)"), S(CHL, ".fill(Palette.text)"), S(CHL, "HStack(spacing: 8) {", n=1, after=row_fn)],
        "8, `text`, 8 before the title")
    row("Pin", [C(CT, "Platform.isIOS ? CupertinoIcons.pin_fill : Icons.push_pin_rounded,"), C(CT, "size: IconSize.sm - 2,"), C(CT, "color: theme.textSecondary,", n=1, after="if (pinned) {"),
                C(CD, "showPinnedIndicator: false,")],
        "pin_fill 14, textSecondary; left out on the rows of Pinned, whose header says it",
        [S(CHL, 'SidebarSectionHeader(title: String(localized: "Pinned"), first: true, expanded: $showPinned)')], "no pin on rows: every pinned chat sits under Pinned")
    row("Title to trailing items", C(CT, "const SizedBox(width: Spacing.sm),", n=1, after="if (pinned) {"), "8",
        [S(CHL, ".frame(maxWidth: .infinity, alignment: .leading)", n=1, after=row_fn), S(CHL, "HStack(spacing: 8) {", n=1, after=row_fn)], "8: the title fills the row, HStack spacing 8")
    row("Section header", [C(SSH, "AppTypography.titleMediumStyle.copyWith("), apple("titleMediumStyle", 15), C(SSH, "fontWeight: FontWeight.w600,")],
        "15 w600", S(CHL, ".appFont(size: Metrics.type(15), weight: .semibold)", n=1, after="Text(verbatim: title)"), "type(15) semibold")
    row("Section header colour", [C(SSH, "if (!theme.isDark) return theme.textSecondary;"), C(SSH, "Color.lerp(theme.textSecondary, page, _kDarkSectionHeaderQuieting)!,")],
        "0xFF6E6E73 / 0xFF818187, title and chevron", S(CHL, ".foregroundStyle(Palette.sectionHeader)"), "`sectionHeader` 0x6E6E73 / 0x818187, title and chevron")
    row("Section header spacing", [C(SSH, "const double kSidebarFirstSectionTopSpacing = Spacing.md;"), C(SSH, "const double kSidebarSectionTopSpacing = 20;"),
                                   C(SSH, "const double kSidebarSectionHeaderBottomSpacing = Spacing.xs;")],
        "top 16 first, 20 others; bottom 4", [S(CHL, ".padding(.top, first ? 16 : 20)"), S(CHL, ".padding(.bottom, 4)", n=1, after=section_header)], "top 16 first, 20 others; bottom 4")
    row("Section header inset", [C(SSH, "const double kSidebarSectionHeaderInset = Spacing.md;"), C(SSH, "MediaQuery.textScalerOf(context).scale(IconSize.listItem),"),
                                 C(SSH, "const SizedBox(width: Spacing.xxs),")],
        "16 on both sides, then a 20 chevron column (empty when the section can't collapse) and 2: title at 38",
        [S(CHL, ".padding(.horizontal, 16)", n=1, after=section_header), S(CHL, ".scaledFrame(width: Metrics.type(20))"), S(CHL, "HStack(spacing: 2) {")],
        "16 on both sides, then a type(20) chevron column and 2: title at 38")
    row("Chat list grouping", [C(CD, "title: AppLocalizations.of(context)!.pinned,"), C(CD, "title: AppLocalizations.of(context)!.recent,"), C(CD, "if (pinned.isEmpty) return const <Widget>[];")],
        "Pinned, Folders, Recent; each only when it has chats",
        [S(CHL, pinned_header), S(CHL, recent_header), S(CHL, "if !pinned.isEmpty {"), S(CHL, "if !recent.isEmpty {")], "Pinned, then Recent; each only when it has chats",
        "AK.AI has no folders.")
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
        [S(CHL, 'Image(systemName: "chevron.down")'), S(CHL, ".appFont(size: Metrics.type(15), weight: .semibold)", n=1, after=section_header)],
        "chevron.down type(15) semibold in `sectionHeader`", "Conduit paints the symbol's outline; AK.AI draws the symbol.")
    row("Chevron turn", [C(SSH, "turns: expanded ? 0 : closedTurns,"), C(SSH, ": -0.25;"), C(SSH, "duration: context.motionDuration(AnimationDuration.fast),"),
                         C(SSH, "curve: Curves.easeOutCubic,"), C(EXT, "static const Duration fast = Duration(milliseconds: 200);")],
        "down when open, −90° (toward the trailing edge) when closed, 200 ms easeOutCubic",
        [S(CHL, ".rotationEffect(.degrees(expanded ? 0 : -90))"), S(CHL, "withAnimation(.easeOut(duration: 0.2)) {", n=1, after=section_header)],
        "down when open, −90° when closed, 200 ms easeOut")
    row("Toggle haptic", C(SSH, "ConduitHaptics.selectionClick();"), "selection click",
        [S(CHL, "Haptics.shared.selection()", n=1, after=section_header), S(HAP, "UISelectionFeedbackGenerator().selectionChanged()")], "selection click")


def recency():
    section("Recency stamps")
    row("Stamp: today", [C(RS, "if (days <= 0) return RecencyStampKind.time;"), C(RST, "(use24HourTime ? DateFormat.Hm(verified) : DateFormat.jm(verified))")],
        "time, 12/24 h per system", S(CHL, "return date.formatted(date: .omitted, time: .shortened)"), "time, short")
    row("Stamp: yesterday", [C(RS, "if (days == 1) return RecencyStampKind.yesterday;"), C(RST, "return RecencyStamp(text: l10n.yesterday, spoken: l10n.yesterday);")],
        "l10n `yesterday`", [S(CHL, "if calendar.isDateInYesterday(date) {"), S(CHL, 'return String(localized: "Yesterday")')], "“Yesterday”")
    row("Stamp: 2–6 days", [C(RS, "if (days < 7) return RecencyStampKind.weekday;"), C(RST, "DateFormat('cccc', verified).format(zoned),")],
        "stand-alone weekday, first letter capitalised",
        [S(CHL, "if days(from: date, to: now) < 7 {"), S(CHL, "return date.formatted(.dateTime.weekday(.wide)).capitalizedFirst")], "wide weekday, first letter capitalised")
    row("Stamp: older", [C(RS, "return RecencyStampKind.date;"), C(RST, ").dateSymbols.DATEFORMATS[3];")], "locale short date (11/2/26, 02.11.26)",
        S(CHL, "return date.formatted(.dateTime.day().month(.defaultDigits).year(.twoDigits))"), "day, numeric month, two-digit year")
    row("Capitalisation", C(RST, "final text = capitalizeFirstLetter("), "first letter",
        S(CHL, "prefix(1).uppercased() + dropFirst()"), "first letter")


def mac():
    section("Mac")
    row("Sidebar width", [C(SL, "const double minimumSidebarTabletWidth = 320.0;"), C(SL, "const double defaultSidebarTabletWidth = 320.0;"), C(SL, "const double maximumSidebarTabletWidth = 480.0;")],
        "320 … 480, default 320", S(MAC, ".navigationSplitViewColumnWidth(min: 320, ideal: 320, max: 480)"), "320 … 480, ideal 320")
    row("Model pill in the toolbar", C(TB, "Widget buildConduitAdaptiveToolbarPillSurface({"), "glass pill",
        S(MAC, "ModelPill(accountStore: accountStore, chrome: false)"), "no chrome",
        DEVIATION + "The Mac toolbar uses native toolbar items, so no chrome around the model pill.")
    row("Chat title", [C(TB, "const double _kConduitTitledPillTitleSize = 15;"), C(TB, "fontWeight: FontWeight.w600,", n=1, after="TextStyle _titledPillTitleStyle(TextStyle base, double size) => base.copyWith(")],
        "15 w600, inside the pill, only when scrolled", S(MAC, ".appFont(size: Metrics.type(15), weight: .semibold)"), "type(15) semibold, toolbar centre, always",
        DEVIATION + "Mac title in the toolbar centre; Conduit shows the title only when scrolled.")
    row("Composer bottom gap", [C(CP, ": const EdgeInsets.only(bottom: Spacing.sm),")], "max(safe area, 8): 8 without a safe area",
        S(MAC, ".padding(.bottom, 8)", n=1, after=rx(r"^\s*composer$")), "8")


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
        if side == "akai" and self.rev:
            result = subprocess.run(["git", "-C", str(ROOT), "show", f"{self.rev}:{path}"], capture_output=True, text=True)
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

Every row finds its lines by pattern, and the script exits non-zero, listing every pattern that matches no line or more than one, so the line numbers are those of the sources it ran on. `--check` verifies that this file is current; `--rev <commit>` reads the AK.AI sources from a commit instead of the working tree; `--show` prints every matched line. Conduit paths are relative to the Conduit repository (commit `{commit}`), AK.AI paths to this repository. {rows} rows.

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
    recency()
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
