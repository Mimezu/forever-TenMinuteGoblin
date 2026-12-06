# Clean Forever look

Look key `clean`, name "Clean Forever": the smooth, warm, dark look of BindCards'
Clean Forever theme (BindCards `docs/CLEAN-SKIN.md`), for the goblin's windows.
Legacy (Skin.lua's native NineSlice, leather, plates, side tabs) stays the default.

**Choice**: `/goblin look` switches between the two; `/goblin look clean` or
`/goblin look legacy` picks one. Saved as `settings.look = "clean"` (nil is
Legacy). The switch is live: no reload. New art files need a full game restart
the first time.

## Tokens (the same as BindCards)

| Token | Value | Use |
|---|---|---|
| window top / bottom | `#261910` → `#17100A` | window gradient |
| panel | `#1C130C` | the content card, the briefing, the sale card |
| row | `#1E140D` | list rows (a quiet raised strip) |
| raised | `#2A1D11` | buttons, side tabs, the close plate |
| well | `#0F0A06` → `#150E09`, rim `#3A2A18` | Money's chart |
| line | `#4A3620` | card and row rims |
| border | `#5A4326` | button rims |
| line strong | `#7A5C2E` | window rim, floating cards |
| hover rim | `#C79E4C` | under the mouse; the slider thumb |
| gold | `#F2CC6B` | selection, the main press's rim, glows |
| bronze | `#6B4A1C` → `#3F2A10` + gold rim | a picked tab or segment, the main press |
| title | `#FFF3D6` | window titles, numbers (`S.WHITE`) |
| text | `#F0E2C4` | names (`S.GOLD`) |
| gold ink | `#FFE7A6` | picked and main-press labels |
| section | `#F2CC6B` | headings, section rows (`S.YELLOW`) |
| muted | `#B8A584` | words (`S.GREY`) |
| dim | `#9C8A6B` | sub lines, labels, disabled (`S.DIM`) |

`S.GREEN` and `S.RED` keep their Legacy values (money up and down). Every ink
passes 4.5:1 on panel, row and raised (tests/test_cleanskin.lua).

## What each part looks like

- **Window** (S.Chrome, also the briefing): a rounded gradient plate inside
  `WINDOW_INSET` {12, 8, 8, 0}, a strong rim, a soft drop shadow, the title in
  title ink; the leather and the metal border hidden; its own close (a smooth
  cross; a raised plate and a gold cross under the mouse). The Legacy close is
  hidden outright, never only faded (BindCards 0.6.1: two crosses).
- **Side tabs**: raised rounded plates right of the window (2 px gap), the glyph
  unmasked at 26 px; the picked tab bronze with a gold rim and glow.
- **Content card**: a panel with a line rim (2 px short of the bottom: the
  version line sits under it). **Money's chart**: an inset well.
- **Rows**: quiet raised strips with a line rim; under the mouse a warm rim and a
  soft additive lift. **Small call buttons** (Done / Later / Pass / Keep): the
  glyph alone, a raised plate under the mouse.
- **Buttons**: raised with a border rim; pressed sunk with a gold rim; disabled
  faded. **Picked segment** (mode, period, Unproven): bronze, gold rim, glow.
- **Main presses** (`S.Primary`: Next, Post, Repost, Collect, Sell, Buy/Check,
  Scan, the briefing's Open, the merchant and mailbox buttons): bronze with a
  gold rim and gold ink, a gold glow under the mouse. Never a bright gold fill
  (BindCards 0.6.2: it read as a mobile game).
- **Slider thumb**: a soft gold capsule.
- **Sale card, profession line**: floating panels with a strong rim and a shadow.
- **Tracker**: its header is a button; its lines keep their Legacy look.

## Files

- `CleanSkin.lua`: the roles (window, card, well, row, icon, thumb, button,
  sidetab), the ink swap, `G.SetLook` / `G.Look`. Loaded right after Skin.lua.
- `Skin.lua`: its builders register what they make (`S.Chrome`, `S.NewButton`,
  `S.SideTab`, `S.Card`); `S.Role(frame, role, { textures = {...} })` for
  surfaces UI.lua, Sell.lua and Craft.lua make themselves; `S.Primary(button)`.
- `Media\Clean\*.png`: the art, made by `tools\clean_art.py` (PIL; byte for
  byte BindCards' pieces). `python tools\clean_art.py --preview X.png` also
  draws a mock of the window.

## Rules kept

- Every slice is pinned by two anchors to its frame's edges, never placed by
  size (BindCards 0.6.3: 1 px seams at odd UI scales).
- Decorations only: no geometry, strata, scripts or click targets change.
- Hover lives in the HIGHLIGHT draw layer (rows and buttons get
  `SetScript("OnEnter")` for tooltips, which would wipe a hook).
- Leaving Clean hides every piece and gives each Legacy texture its saved alpha,
  each hidden frame its shown state, each plate, label ink, title ink and side
  tab glyph back.
