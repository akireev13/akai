# Voice mode reference

AK.AI's voice screen follows the full-screen voice mode of the ChatGPT iOS app (Settings → Voice → Separate mode, the blue orb screen). This page records what the real app shows and how AK.AI maps it. Anything not seen in a source is marked **unconfirmed**.

## Sources

| # | Source | What it shows |
|---|---|---|
| 1 | [How to Talk to ChatGPT Voice on iPhone (tutorial), YouTube](https://www.youtube.com/watch?v=LvFdY99RTHU), 0:30–0:54 | Screen recording of separate mode, light, a 2025–26 build: start, connecting, the orb, the button row, end. Main source for sizes and positions. |
| 2 | [Tom's Guide: Advanced Voice with Vision](https://tomsguide.com/ai/chatgpt/chatgpt-advanced-voice-with-vision-just-launched-heres-how-to-try-it), [still](https://cdn.mos.cms.futurecdn.net/8dXBZZrbwEkK4AxfRuq5Rd.jpg) | OpenAI's December 2024 livestream: light, camera on, the full button row with the camera toggle active, top-right icons. |
| 3 | [BGR: separate mode](https://bgr.com/2036902/openai-fixes-chatgpt-voice-separate-mode), [photo](https://www.bgr.com/img/gallery/openai-finally-fixes-one-of-chatgpt-voices-most-frustrating-issues/intro-1764149488.jpg), [voice picker](https://www.bgr.com/img/gallery/openai-finally-fixes-one-of-chatgpt-voices-most-frustrating-issues/an-optional-upgrade-1764149491.jpg) | Separate mode in dark (photo at an angle): blue orb on black, dark-grey button, top-right icons. The voice picker orb in dark. |
| 4 | [Engadget: how to talk to ChatGPT on your phone](https://www.engadget.com/ai/how-to-talk-to-chatgpt-on-your-phone-193633643.html) | The older standard voice, light: black disc, four black capsules while speaking, “Tap to interrupt”, mic and X buttons with a hint between them. |
| 5 | [Tom's Guide: voice inside the chat](https://www.tomsguide.com/au/ai/chatgpt-now-lets-you-enable-voice-mode-directly-inside-your-chat-without-switching-heres-how), [photo](https://cdn.mos.cms.futurecdn.net/yowUXLFMYxzcXMwmZGDPiU.jpg) | The July 2024 advanced voice alpha, dark: grey-white disc, bare mic glyph, red end button. |
| 6 | [Nerdschalk: screen share](https://nerdschalk.com/how-to-share-screen-with-chatgpt-advanced-voice-mode/), [art](https://cdn.nerdschalk.com/wp-content/uploads/2024/12/screen-share-chatgpt-avm-featured.png-1024x576.png); [9to5Mac](https://9to5mac.com/2024/12/12/chatgpt-advanced-voice-mode-adding-video-and-screen-sharing-input-plus-a-santa-mode/), [still](https://9to5mac.com/wp-content/uploads/sites/6/2024/12/SantaVoice_Still.png) | Large, sharp renders of the orb, used for colours. |
| 7 | [ChatGPT on the App Store](https://apps.apple.com/us/app/chatgpt/id6448311069), screenshot “Talk it out” | Voice inside the chat (2025–26): small orb over the composer, the muted mic, the end button. |
| 8 | [OpenAI Help: ChatGPT Voice](https://help.openai.com/en/articles/9617425), [TechCrunch, 2025-11-25](https://techcrunch.com/2025/11/25/chatgpts-voice-mode-is-no-longer-a-separate-interface/) | The mic control mutes and unmutes, the exit control ends; separate mode stays as a setting; video and screen share need the camera button and the more-options menu. |

## What the real app shows

Sizes are points on a 393 pt wide iPhone, measured from source 1 and checked against 2 and 4.

### Layout

- **Background:** white in light, black in dark (3, 6). No title, no timer, no model name; nothing but the orb, the top-right icons and the button row (1, 2).
- **Orb:** a circle ≈ 44 % of the screen width (≈ 172 pt), centred horizontally, its centre ≈ 46 % of the screen height from the top edge, a little above the middle (1). The same size and place in dark (3).
- **Top bar:** no background; plain glyphs at the trailing edge, dark grey: captions (a CC glyph), share, and voice settings (sliders) (1, 2). An older dark build shows a speaker glyph and sliders (3).
- **Captions:** the CC glyph toggles them; it is off in every frame seen, so where the text goes when it is on is **unconfirmed**.

### Button row

- Four equal circles, left to right: **camera**, **mic**, **more** (…), **end** (X) (1, 2).
- Diameter ≈ 53–58 pt; centres ≈ 90 pt apart; the outer centres ≈ 60 pt from the screen edges; centres ≈ 78 pt above the bottom edge of the screen (1, 2).
- Fill: very light grey on white (≈ #F2F2F2) in light (1, 2); dark grey on black in dark (3; the exact value is **unconfirmed**, ≈ #2A2A2A in the photo).
- Glyphs: filled video camera, filled mic, ellipsis, xmark; ≈ 20 pt; black in light, white in dark (1, 2, 3).
- A toggle that is on (the camera while video runs) turns into a black disc with a white glyph (2).
- The end button is grey like the others in current builds (1, 2); the 2024 alpha drew it red (5).
- While connecting only the mic (dimmed) and X show at first, then all four with camera, mic and more dimmed, then all enabled (1).

### Orb look

- A sky in a circle: pale cyan top (≈ #DCF7FF), a band of soft warm-white clouds (≈ #EAF9F6–#F2FBF4) around the middle, light blue at the horizon (≈ #ACE5F9), azure below (≈ #45B4FF–#53BFFF) deepening to ≈ #1F8CFE at the bottom (6). The boundary between cloud and blue is soft and wavy (1, 3, 6).
- The same colours on white and on black (1, 3).

### States

| State | Real app | Source |
|---|---|---|
| Connecting | A small dark dot (≈ 45 pt, black on white) at the orb's centre; it turns grey and a little larger (≈ 53 pt), then the blue orb grows out of it. About a second per step. | 1 |
| Listening, user silent | The orb, clouds drifting slowly inside. | 1 |
| Listening, user speaking | **Unconfirmed** which frames are which: across 0:37–0:53 the blue part of the orb grows and shrinks by about a sixth and its saturation swings between pale and rich. | 1 |
| Thinking | No visible thinking state: advanced voice answers speech with speech. Standard voice's thinking look is **unconfirmed**. | 1, 8 |
| Speaking | Clouds keep moving; see the size and saturation swings above. Standard voice showed four black capsules and “Tap to interrupt” in small grey text above the buttons; the mic and X there sit at the edges with a grey hint between them. | 1, 4 |
| Muted | In the chat version the mic button shows a slashed mic. In separate mode: **unconfirmed**. | 7 |
| Ended | Back to the chat, which shows “Voice chat ended”. | 1 |

## AK.AI

`Akai/UI/Shared/Voice/Voice.swift` (screen), `VoiceOrb.swift` (orb), `VoiceDemo.swift` (screenshot states).

- **Screen:** `Palette.background`; no title, timer or model name. The orb is 44 % of the stage width, at most 62 % of its height and 240 pt, at least 64 pt; its centre sits at 46 % of the stage height (the area between the top bar and the button row). On an iPhone that puts it at ≈ 172 pt and ≈ 46 % of the screen, as in the app; in a 700 × 440 Mac window it is ≈ 185 pt.
- **Top bar:** one trailing `ToolbarGlyph`, captions (`captions.bubble` / `captions.bubble.fill`), no background, as in the app. Captions are off by default (`@AppStorage("voiceCaptions")`). When on, the orb moves up (its top at 16 % of the stage height left over by the orb, its size at most 42 % of the stage height) and the transcript (while listening and thinking) or the spoken reply (while speaking) shows under it, type(17), centred, scrolling and held at the end. Where the app puts captions is unconfirmed, so this placement is AK.AI's.
- **Button row:** the standard-voice layout, because AK.AI has two of the four buttons: mic at the leading edge, end at the trailing edge, a hint between them. Circles type(56) (`Palette.dynamic(0xF3F3F3, 0x262626)`), glyphs type(20) semibold in `text`, centres 60 pt from the edges, the row at most 480 wide and centred (Mac), 16 above the safe area on iPhone (≈ 78 pt from the screen edge to the centres, as in the app) and 24 on Mac. Muted: `mic.slash.fill` on a `primary` disc with an `onPrimary` glyph, the app's look for a toggle that is on (the muted look itself is unconfirmed). End: `xmark`, grey, Escape on the Mac. The mic is dimmed and disabled while connecting, as in the app.
- **Hint:** type(13) `secondaryText`, up to two lines: «Подключение…» while connecting, «Микрофон выключен» while muted, «Нажмите, чтобы прервать» while thinking and speaking (tap anywhere interrupts, as standard voice said), «Нажмите, чтобы повторить» after a failure. Nothing while listening or transcribing, as in the app.
- **Orb:** drawn in SwiftUI: a sky gradient, a blurred wavy sea (`VoiceOrbWave`) whose horizon rises, falls and tilts slowly as in the app, blurred deep-blue and light patches, and white cloud puffs (a band along the horizon, small tops above it, thin wisps in the sky and dipping into the blue) that drift both ways and bob, clipped to a circle and rendered with `drawingGroup()`; colours from the table above. One `TimelineView` drives it; `VoiceOrbClock` eases speed, level, gain and breathing per frame, so state changes never jump. Same look on iOS 17 / macOS 14 and later.
- **States:**

| Phase | AK.AI |
|---|---|
| Connecting | A `primary` dot (black / light grey) 26 % of the orb, pulsing (scale 0.9–1.02, 1.4 s); on connect the dot grows and fades while the orb grows out of it (spring 0.6 s). |
| Listening, silent | Full size, saturation 0.9, clouds drifting at speed 1. |
| Listening, speaking | As silent; the orb grows with the mic level up to +10 % and the sea rises up to 10 % of the orb, both smoothed. |
| Thinking / transcribing | 88 % size, saturation 0.75, drift at 0.55, breathing ± 4.5 % every 1.6 s. AK.AI's own: the app has no thinking state. |
| Speaking | Saturation 1.05, drift at 1.8, grows with the playback level (`outputLevel`) up to +16 %, sea rising with it. |
| Muted | Saturation 0.45, drift at 0.35, no level reaction; the mic button as above. |
| Failed | Grey (saturation 0), 88 %, still; error banner under the top bar; tap to retry. |

- **Reduce Motion:** drift at 15 % of the speed and 15 fps, level reaction at 30 %, no breathing, no dot pulse.
- **VoiceOver:** the orb is one element labelled with the phase («Слушаю…», «Думаю…», «Говорю…», «Распознаю…», «Подключение…», «Микрофон выключен»); buttons keep their labels («Выключить микрофон» / «Включить микрофон», «Завершить», «Субтитры», the last marked selected when on).

### Left out

| App element | Why |
|---|---|
| Camera button (live video) | AK.AI has no video input. |
| More (…) button: screen share and other options | No screen share; nothing else to put there. |
| Share (top bar) | Nothing to share from a live voice session. |
| Voice settings (sliders, top bar) | No voice or settings sheet reachable from this screen. |
| Stop button (AK.AI's old screen) | Not in the app; tapping anywhere interrupts, and speaking over the reply barges in. |
| Close button at the top (AK.AI's old screen) | Not in the app; the X in the button row ends voice mode. |
| Model name and timer (AK.AI's old screen) | Not in the app. |
