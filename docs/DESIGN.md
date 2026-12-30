# Design system

Main impression: a well-made physical portable player from about 1980-2004 with a large rotating wheel.
Secondary flavour only: a handheld-console dot screen (pixel type, 4-tone art, stepped motion).
If a screenshot reads as "retro game" before "music player", it is wrong.

## Object

- The app IS the device. Portrait: screen on top (about 52% of height), wheel below. Wide (width > height \* 1.15):
  screen left, wheel right, like a landscape handheld. Must work from 260x400 to 1600x1000 with no overflow.
- On the desktop it starts within a quarter of the screen. Below 360x640 everything shrinks
- Light comes from top-left. Shell: a two-stop gradient, one light edge, one shadow edge. No glass, no blur, no glow.
- Screen is recessed: dark bezel, inner shadow at the top, very faint 3px dot grid (max 5% opacity).
- Wheel: brushed-metal ring with fine radial lines and a visible index notch that rotates with the finger.
  Centre button is the accent. Ring carries four printed controls: top MENU, left previous, right next, bottom play/pause.

## Logo

The click wheel in the colors of Tuxedo, in the middle of a black square with round corners: a thin light edge, a dark metal wheel with 60
ticks and a white notch, and play and pause on its silver button. No letters. The same everywhere; Android cuts the square to the shape its
launcher uses. Up to 40 px it has no ticks and larger parts, and at 16 px the sign is set dot by dot. The menu bar of a Mac and Android's
notification show only the ring with the sign, in one color. Drawn by `app/assets/icon/make_icon.py`, which puts every size where it belongs;
the notification's is `ic_notification.xml`. No artwork of anybody else.

## Skins (shell / shell shadow / wheel / accent / screen bg / screen ink)

- Field Blue: #3D5A94 / #2A4172 / #C9CDD3 / #F0672A / #D9DECB / #1E2A25
- Putty: #CFC8B8 / #A9A18F / #EFECE4 / #C23B2E / #D6DCC8 / #23291F
- Tomato: #C8412F / #962C1F / #E6DED0 / #F2B632 / #E3DDC8 / #2B1E1A
- Night: #2A2D33 / #1B1D22 / #4A4E57 / #E8794A / #20261F / #C5D3AE (light ink on dark screen)
- Tuxedo (default): #1A1B1E / #0C0D0F / #34373C / #C9CED5 / #14171A / #D9DEE3
- Sailor: #1F5DB8 / #153F82 / #F2F4F7 / #FFFFFF / #123056 / #F1F6FC
- Pearl: #E4E5E7 / #BFC1C5 / #F7F8F9 / #646972 / #E9EAEC / #25282D
- Espresso: #3B2A21 / #271B15 / #5A4435 / #D9BFA3 / #1F1612 / #EBDCCB
- Pine: #1F3B2F / #13271F / #35574A / #B5D6C2 / #10201A / #DCEBE1
- Bumblebee: #F0B91E / #BC8C0C / #1D1D1F / #F0B91E / #1B1A16 / #F7E3A1
- Flamingo: #E56F8C / #B54A68 / #FFF3F1 / #FFFFFF / #4A1529 / #FFF0F2
- Dusk: #34315A / #232141 / #4C4880 / #B79CFF / #1E1C36 / #DEDAF7
- Slate: #2F3A47 / #202934 / #475665 / #5CC8C0 / #1C2530 / #D3DEE8
  The screen uses exactly four tones derived by mixing bg and ink at 0, 33, 66 and 100%. The accent may appear on
  screen ONLY for the playing marker and record/tape state. Text is always 100% ink, or 66%+ if contrast is >= 4.5:1.

## Type

- Pixel face for menu rows, headings, clock, numbers: Pixelify Sans (bundled, OFL). Rows 20-22, now-playing title 24-26.
- Reading face for artist lines, notes, help and errors: Atkinson Hyperlegible (bundled, OFL). Never below 14.
- Printed face for keys, knob names and MENU: Righteous (bundled, OFL), its letters set 7% of the size apart so that they do not run
  together.
- A small arrow before the artist, below the first letter of the title, marks a song that is on the device. When the artist's name is
  too long, the name moves and the arrow stays.
- Titles in other scripts must fall back to system fonts, never boxes.
- Sentence case. Only the wheel's MENU print is capitals.

## Screen layout

- Status strip: screen title left; playing glyph and time right. Rows are full width, 44px or taller; selected row inverts
  (ink background, bg text), and sub-menus show a chevron.
- Now playing: dot-art cover without black bars, a wide one for a video, the place in the queue beside it, title (marquee if long), artist, progress as a stepped bar with elapsed / remaining.
- Mixtape: a drawn cassette with its name on a label in one of twelve colors, the two reels sized by how much of the side has played.
- A playing tape is seen in the deck: a dark well behind glass, a lamp that is lit while it runs. It goes in from above in steps,
  is lifted out and turned for the other side, and its reels run backwards while it rewinds. Each move takes 1.5 to 2.5 s.
- Back: an arrow in the title strip and the last row of every list. Only the user goes back; a choice never closes its page.

## Motion

- Screen changes slide in 6 discrete steps over 160 ms. Selection moves instantly. The wheel follows the finger 1:1.
- Reels turn while playing. Honour reduced motion: no slide, marquee or reels.

## Input

- Wheel: 24 detents per turn. Faster spinning accelerates lists of more than 30 rows. Every detent buzzes on Android, straight
  from the phone's vibrator, at most once in 40 ms. Wheel and buttons have a strength each, 40% and 60% at first, set by feel: turn, and
  the new strength is felt at once.
- Sound: small hard things touching. Presses are ceramic tiles, the wheel a nail along a tile's edge, the volume knob a metal
  ratchet, the scroll knob a rounder detent; stereo keys sound going down and coming up. Three takes of each, none longer than
  0.11 s, all synthesised. The wheel has takes of its own for a phone's small speaker, louder and clearer.
- Two small round keys of the shell's own plastic sit in the corners beside the wheel: options (three dots) left, back right.
- Selecting a song opens its menu, with Play first. It never interrupts what plays.
- MENU = back; long-press MENU = home. Centre = select. On Now playing, wheel = volume; centre toggles to seek.
- Keyboard: arrows up/down = wheel, Enter = select, Esc/Backspace = back, Space = play/pause, Left/Right = previous/next, + and - = volume,
  / = search, F11 (also Control-Command-F on a Mac) = pocket size or full screen.
- Mouse wheel over the device = wheel. Rows are directly tappable. Text entry uses the real keyboard.
- All controls have semantics labels and 44px targets; the wheel exposes increase/decrease.

## The stereo (Windows and Mac, full screen)

Small it is the pocket player, filling the screen it is a digital radio / hi-fi receiver. Same app, same library, same
page, same song: switching never stops the music and never loses the place. It always starts small.

- One physical object fills the whole screen: a wide receiver front in the skin's shell colour, brushed trim in the
  wheel colour, light from the top left, screws, engraved labels, fabric or slotted speaker grilles at the sides.
  No glass, no glow, no neon, no wheel, and not a scaled-up iPod. The pixel type stays on the displays only.
- Main display, the largest part: the browsing pages (home, search, mixtapes, settings) in the four screen tones.
- Station display, above it in a frame of its own: title and artist large, times, shuffle, repeat, sleep, and a radio tuning scale whose needle is the
  place in the song. Always light print on dark glass, so that it is the first thing one sees. The needle can be dragged to seek.
- Picture (YouTube, cover or cassette): ALWAYS top right, at the top of the right-hand screen, about a fifth to a quarter of the width and never
  more. Clearly larger than on the pocket player, never the centre of attention. The cover, unless the user
  asks for YouTube's video; that is then at least 200x200 real pixels with nothing over it.
- Up next: the queue stays in view below the picture, on the same screen.
- With a tape in the deck, Now playing shows the deck in one half of the main display and its controls in the other. The picture
  then shows the song's cover.
- Controls that turn and press: a large volume knob, a scroll knob that moves through the list (press to select, hold
  for options), transport keys, shuffle, repeat, like, sleep, back, and a row of preset keys for the home entries.
- Nothing decorative may pretend to measure something: no level meters, because YouTube gives no sound levels.
- Every feature of the pocket player can be reached, by mouse and by the same keys. F11 switches, and so do the
  middle one of the three small buttons on the pocket player and the one on the stereo.
- Print on the front (keys, knobs, name) is the reading face. The accent is for lamps, the needle, the play key and
  the playing marker.
- Works from 1024x576 to 3840x2160 and on ultrawide and portrait screens, without overflow and with text of 100-150%.
  In a window smaller than about 700x640 the pocket player stays.
