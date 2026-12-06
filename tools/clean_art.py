"""Clean Forever art for Ten Minute Goblin (Media/Clean).

    python tools/clean_art.py                  # write the PNGs
    python tools/clean_art.py --preview X.png  # also draw a mock goblin window

Ported from BindCards' tools/clean_art.py: the same pieces, pixel for pixel,
so the suite's Clean Forever windows look alike (only the pieces this addon
draws). Every image is a power-of-two 9-slice: fixed corners of `margin`
texels, stretchable edges and centre. Vertical gradients live only between the
top and bottom margins, so stretching never bends them. Sizes, margins and
outsets must match ART in CleanSkin.lua (tests/test_cleanskin.lua checks them).
"Neutral" pieces are grey ramps tinted by vertex colour in game.
"""
import os
import sys
from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageFont

SS = 8  # supersampling
HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "Media", "Clean")


def rgb(hex_):
    return tuple(int(hex_[i:i + 2], 16) for i in (0, 2, 4))


# Tokens (docs/CLEAN-SKIN.md)
WINDOW_TOP, WINDOW_BOTTOM = rgb("261910"), rgb("17100A")
WELL_TOP, WELL_BOTTOM = rgb("0F0A06"), rgb("150E09")
BUTTON_TOP, BUTTON_BOTTOM = rgb("6B4A1C"), rgb("3F2A10")
GOLD = rgb("F2CC6B")
TOP_LIGHT = (255, 225, 160)

# name -> (size, margin, outset); mirrored by ART in CleanSkin.lua
SPEC = {
    "window": (64, 12, 0), "panel": (64, 8, 0), "well": (64, 8, 0),
    "button": (64, 6, 0), "button_down": (64, 6, 0), "tab_selected": (64, 10, 0),
    "rim8": (64, 12, 0), "rim6": (64, 8, 0), "rim5": (64, 6, 0),
    "glow": (64, 22, 14), "shadow": (128, 48, 24),
}


def shape(size, inset, radius, dy=0.0):
    """Anti-aliasing source: a rounded rectangle mask at SS resolution."""
    mask = Image.new("L", (size * SS, size * SS), 0)
    a, b = inset * SS, (size - inset) * SS - 1
    ImageDraw.Draw(mask).rounded_rectangle(
        (a, a + dy * SS, b, b + dy * SS), radius=max(0, radius) * SS, fill=255)
    return mask


def ramp(size, margin, top, bottom):
    """Vertical gradient: flat inside the margins, linear between them."""
    image = Image.new("RGB", (size * SS, size * SS))
    draw = ImageDraw.Draw(image)
    first, last = margin * SS, (size - margin) * SS
    for y in range(size * SS):
        t = min(1.0, max(0.0, (y - first) / float(last - first)))
        draw.line((0, y, size * SS, y),
                  fill=tuple(int(round(top[i] + (bottom[i] - top[i]) * t)) for i in range(3)))
    return image


def flat(size, color):
    return Image.new("RGB", (size * SS, size * SS), color)


def scale(mask, factor):
    return mask.point(lambda v: int(v * factor))


def blur(mask, radius):
    return mask.filter(ImageFilter.GaussianBlur(radius * SS))


def paint(base, color, mask):
    """Composite a solid colour through a mask onto an RGB image."""
    base.paste(flat(base.size[0] // SS, color), (0, 0), mask)


def finish(rgb_image, alpha):
    image = rgb_image.convert("RGBA")
    image.putalpha(alpha)
    return image.resize((image.size[0] // SS, image.size[1] // SS), Image.BOX)


def inner_shadow(size, inset, radius, dy, sigma, strength):
    """Soft shadow cast by the rim onto the inside (CSS inset shadow)."""
    inside = shape(size, inset, radius)
    hole = ImageChops.invert(shape(size, inset, radius, dy))
    return scale(ImageChops.multiply(blur(hole, sigma), inside), strength)


def top_light(size, inset, radius):
    """One-pixel crescent that follows the top edge."""
    return ImageChops.subtract(shape(size, inset, radius), shape(size, inset, radius, 1))


def gray(v):
    c = int(round(v * 255))
    return (c, c, c)


def surface(name, radius, top, bottom, edge=True, light=None, shadow=None, glow=None):
    """A filled piece: optional 1 px black outer edge, gradient, light, shadows."""
    size, margin, _ = SPEC[name]
    inset = 1 if edge else 0
    fill = shape(size, inset, radius - inset)
    # Colour under the anti-aliased rim: black edge, or the fill itself (no fringe).
    image = flat(size, (0, 0, 0)) if edge else ramp(size, margin, top, bottom)
    image.paste(ramp(size, margin, top, bottom), (0, 0), fill)
    if glow:      # warm glow from the rim inwards
        color, sigma, strength = glow
        paint(image, color, inner_shadow(size, inset, radius - inset, 0, sigma, strength))
    if shadow:    # dark inner shadow from the top
        dy, sigma, strength = shadow
        paint(image, (0, 0, 0), inner_shadow(size, inset, radius - inset, dy, sigma, strength))
    if light:
        color, strength = light
        paint(image, color, scale(top_light(size, inset + 1, radius - inset - 1), strength))
    return finish(image, shape(size, 0, radius))


def rim(name, radius, inset):
    size = SPEC[name][0]
    ring = ImageChops.subtract(shape(size, inset, radius - inset),
                               shape(size, inset + 1, radius - inset - 1))
    return finish(flat(size, (255, 255, 255)), ring)


def glow():
    size, _, outset = SPEC["glow"]
    body = shape(size, outset, 6)
    halo = blur(body, 5.0)
    ring = blur(ImageChops.subtract(shape(size, outset - 2, 8), shape(size, outset + 1, 5)), 0.6)
    return finish(flat(size, (255, 255, 255)), ImageChops.lighter(halo, scale(ring, 0.9)))


def drop_shadow():
    size, _, outset = SPEC["shadow"]
    return finish(flat(size, (0, 0, 0)), scale(blur(shape(size, outset, 8, 5), 7.0), 0.75))


def close():
    size = 32
    mask = Image.new("L", (size * SS, size * SS), 0)
    draw = ImageDraw.Draw(mask)
    a, b, w = 9.5 * SS, 22.5 * SS, int(2.6 * SS)
    for line in ((a, a, b, b), (b, a, a, b)):
        draw.line(line, fill=255, width=w)
        for x, y in (line[:2], line[2:]):
            draw.ellipse((x - w / 2, y - w / 2, x + w / 2, y + w / 2), fill=255)
    return finish(flat(size, (255, 255, 255)), mask)



def build():
    art = {
        # Window: token gradient, black outer edge, warm light under the rim.
        "window": surface("window", 8, WINDOW_TOP, WINDOW_BOTTOM, light=(TOP_LIGHT, 0.10)),
        # Neutral panel/card: tinted in game (the content card, the briefing).
        "panel": surface("panel", 6, gray(0.88), gray(0.80), light=((255, 255, 255), 1.0)),
        # Inset well (Money's chart).
        "well": surface("well", 5, WELL_TOP, WELL_BOTTOM, edge=False, shadow=(1.5, 2.2, 0.80)),
        # Neutral raised control (buttons, rows, side tabs): 0.88 -> 0.52 is the
        # token button gradient around its middle colour (tint scaled by 1 / 0.70).
        "button": surface("button", 5, gray(0.88), gray(0.52), edge=False,
                          light=((255, 255, 255), 0.45)),
        "button_down": surface("button_down", 5, gray(0.50), gray(0.60), edge=False,
                               shadow=(1.5, 1.6, 0.55)),
        # Bronze: a picked tab or segment, and the main press (never bright gold).
        "tab_selected": surface("tab_selected", 5, BUTTON_TOP, BUTTON_BOTTOM, edge=False,
                                glow=(GOLD, 3.0, 0.30), light=(TOP_LIGHT, 0.25)),
        "rim8": rim("rim8", 8, 1), "rim6": rim("rim6", 6, 1), "rim5": rim("rim5", 5, 0),
        "glow": glow(), "shadow": drop_shadow(), "close": close(),
    }
    os.makedirs(OUT, exist_ok=True)
    for name, image in art.items():
        image.save(os.path.join(OUT, name + ".png"), optimize=True)
    return art


# Preview ---------------------------------------------------------------------
# Composites the pieces the way CleanSkin.lua does (same slices, insets, tints)
# on a mock of the goblin's window (UI.lua's geometry: 700 x 470 content).
def tinted(image, color):
    r, g, b = [min(1.0, c) for c in color[:3]]
    a = color[3] if len(color) > 3 else 1.0
    bands = image.split()
    return Image.merge("RGBA", (bands[0].point(lambda v: int(v * r)), bands[1].point(lambda v: int(v * g)),
                                bands[2].point(lambda v: int(v * b)), bands[3].point(lambda v: int(v * a))))


def nine(canvas, art, name, x, y, w, h, color=(1, 1, 1, 1), hollow=False, blend=None):
    size, margin, outset = SPEC[name]
    image = tinted(art[name], color)
    x, y, w, h = int(round(x - outset)), int(round(y - outset)), int(round(w + 2 * outset)), int(round(h + 2 * outset))
    m = int(min(margin, w // 2, h // 2))
    xs = ((0, m, 0, margin), (m, w - 2 * m, margin, size - margin), (w - m, m, size - margin, size))
    ys = ((0, m, 0, margin), (m, h - 2 * m, margin, size - margin), (h - m, m, size - margin, size))
    for row, (dy, dh, v0, v1) in enumerate(ys):
        for col, (dx, dw, u0, u1) in enumerate(xs):
            if dw <= 0 or dh <= 0 or (hollow and row == 1 and col == 1):
                continue
            piece = image.crop((u0, v0, u1, v1)).resize((dw, dh), Image.BILINEAR)
            if blend == "ADD":
                box = (x + dx, y + dy, x + dx + dw, y + dy + dh)
                under = canvas.crop(box)
                lit = ImageChops.add(under.convert("RGB"), Image.composite(piece.convert("RGB"),
                                     Image.new("RGB", piece.size), piece.split()[3]))
                canvas.paste(lit.convert("RGBA"), box[:2])
            else:
                canvas.alpha_composite(piece, (x + dx, y + dy))


def hexc(hex_, alpha=1.0):
    return tuple(c / 255.0 for c in rgb(hex_)) + (alpha,)


def lift(color, k, shade=1.0):
    top = max(color[0], color[1], color[2], 0.001)
    k = min(k, 1 / top) * shade
    return (color[0] * k, color[1] * k, color[2] * k, color[3] if len(color) > 3 else 1.0)


FONTS = (r"C:\games\World of Warcraft\_retail_\fonts\FRIZQT__.ttf", "georgia.ttf", "arial.ttf")


def preview(art, path):
    scale_up = 2
    W, H = 840, 590
    canvas = Image.new("RGBA", (W, H), rgb("0B0806") + (255,))
    draw = ImageDraw.Draw(canvas)
    cache = {}

    def font(size):
        if size not in cache:
            cache[size] = ImageFont.load_default()
            for name in FONTS:
                try:
                    cache[size] = ImageFont.truetype(name, size)
                    break
                except OSError:
                    pass
        return cache[size]

    def text(x, y, value, color, size=12, anchor="la"):
        draw.text((x, y), value, fill=rgb(color), font=font(size), anchor=anchor)

    # tokens (CleanSkin.lua C, INKS)
    gold, line, border, strong = hexc("F2CC6B"), hexc("4A3620"), hexc("5A4326"), hexc("7A5C2E")
    raised, panel, row_c, well_rim = hexc("2A1D11"), hexc("1C130C"), hexc("1E140D"), hexc("3A2A18")
    hover_rim = (0.780, 0.620, 0.300, 1)
    ink = {"gold": "F0E2C4", "yellow": "F2CC6B", "grey": "B8A584", "dim": "9C8A6B", "white": "FFF3D6",
           "goldInk": "FFE7A6", "green": "73E680", "red": "FF7366", "title": "FFF3D6"}

    def hover(x, y, w, h, rim_color=hover_rim, add=(0.09, 0.06, 0.03)):
        if add:
            nine(canvas, art, "button", x, y, w, h, add + (1,), blend="ADD")
        nine(canvas, art, "rim5", x, y, w, h, rim_color, hollow=True)

    def button(x, y, w, h, label, state="normal", size=12, primary=False, align="center"):
        if primary:
            shade = {"pressed": 0.80, "disabled": 0.55}.get(state, 1.0)
            if state == "hover":
                nine(canvas, art, "glow", x, y, w, h, hexc("F2CC6B", 0.35), hollow=True)
            nine(canvas, art, "tab_selected", x, y, w, h, (shade, shade, shade, 1))
            nine(canvas, art, "rim5", x, y, w, h, hexc("F2CC6B", 0.5 if state == "disabled" else 1), hollow=True)
            if state == "hover":
                hover(x, y, w, h, gold, (0.16, 0.11, 0.05))
            color = ink["dim"] if state == "disabled" else ink["goldInk"]
        elif state == "selected":
            nine(canvas, art, "glow", x, y, w, h, hexc("F2CC6B", 0.6), hollow=True)
            nine(canvas, art, "tab_selected", x, y, w, h)
            nine(canvas, art, "rim5", x, y, w, h, gold, hollow=True)
            color = ink["goldInk"]
        else:
            nine(canvas, art, "button_down" if state == "pressed" else "button", x, y, w, h,
                 lift(raised, 1 / 0.70, 0.6 if state == "disabled" else 1))
            rim_c = gold if state == "pressed" else border
            nine(canvas, art, "rim5", x, y, w, h, rim_c[:3] + (0.5 if state == "disabled" else 1,), hollow=True)
            if state == "hover":
                hover(x, y, w, h, add=(0.16, 0.11, 0.05))
            color = ink["dim"] if state == "disabled" else ink["gold"]
        if align == "left":
            text(x + 14, y + h // 2, label, color, size, "lm")
        else:
            text(x + w // 2, y + h // 2, label, color, size, "mm")

    def icon(x, y, a, b, s=26):
        a, b = rgb(a), rgb(b)
        img = Image.new("RGB", (s, s))
        img.putdata([tuple(int(a[k] + (b[k] - a[k]) * (px + py) / (2.0 * s)) for k in range(3))
                     for py in range(s) for px in range(s)])
        canvas.paste(img, (int(x), int(y)))

    def glyph(kind, x, y, s=26, alpha=0.75):
        """Stand-ins for the ReadyCheck / page-arrow / lock textures."""
        layer = Image.new("RGBA", (s * 4, s * 4), (0, 0, 0, 0))
        d = ImageDraw.Draw(layer)
        k = 4
        if kind == "done":
            d.line([(7 * k, 14 * k), (11 * k, 19 * k), (20 * k, 7 * k)], fill=(90, 220, 90, 255), width=3 * k, joint="curve")
        elif kind == "pass":
            d.line([(8 * k, 8 * k), (18 * k, 18 * k)], fill=(225, 60, 50, 255), width=3 * k)
            d.line([(18 * k, 8 * k), (8 * k, 18 * k)], fill=(225, 60, 50, 255), width=3 * k)
        elif kind == "later":
            d.polygon([(9 * k, 7 * k), (18 * k, 13 * k), (9 * k, 19 * k)], fill=(235, 200, 90, 255))
        elif kind == "keep":
            d.rounded_rectangle((8 * k, 12 * k, 18 * k, 20 * k), radius=k, fill=(200, 170, 110, 255))
            d.arc((10 * k, 6 * k, 16 * k, 15 * k), 180, 360, fill=(200, 170, 110, 255), width=2 * k)
        layer = layer.resize((s, s), Image.LANCZOS)
        layer.putalpha(layer.split()[3].point(lambda v: int(v * alpha)))
        canvas.alpha_composite(layer, (int(x), int(y)))

    # The window (S.Chrome): frame 748 x 528, plate inside WINDOW_INSET.
    wx, wy, ww, wh = 34, 28, 748, 528
    px, py, pw, ph = wx + 12, wy + 8, ww - 12 - 8, wh - 8 - 0
    nine(canvas, art, "shadow", px, py, pw, ph)
    nine(canvas, art, "window", px, py, pw, ph)
    nine(canvas, art, "rim8", px, py, pw, ph, strong, hollow=True)
    text(wx + 8 + 30 + (ww - 8 - 4 - 30 - 24) // 2, wy + 27, "Ten Minute Goblin", ink["title"], 16, "mm")
    # Clean close: 20 px at the plate's top right, the cross alone at rest.
    cross = tinted(art["close"], hexc("D9C7A3")).resize((13, 13), Image.LANCZOS)
    canvas.alpha_composite(cross, (px + pw - 6 - 20 + 4, wy + 17 + 4))
    text(wx + 26 + 6, wy + wh - 5, "v0.17.0", ink["dim"], 10, "ls")

    # Side tabs (S.SideTab, scale 0.82): plate inside TAB_INSET, left 2 px past the plate.
    sc = 0.82
    tx, tw, th = wx + ww - 6, 43 * sc, 50 * sc
    tabs = (("FFE9A0", "C9841C"), ("C9A27A", "5C3A1E"), ("7FA6D6", "2B3F6E"), ("A0A0A8", "4A4A52"),
            ("C08850", "5A3010"), ("F0D070", "8A6A20"))
    for i, pair in enumerate(tabs):
        ty = wy + 52 + i * (th + 2 * sc)
        x0, y0, w0, h0 = tx, ty + 3 * sc, tw - 8 * sc, th - 6 * sc
        if i == 0:
            nine(canvas, art, "glow", x0, y0, w0, h0, hexc("F2CC6B", 0.6), hollow=True)
            nine(canvas, art, "tab_selected", x0, y0, w0, h0)
            nine(canvas, art, "rim5", x0, y0, w0, h0, gold, hollow=True)
        else:
            nine(canvas, art, "button", x0, y0, w0, h0, lift(raised, 1 / 0.70))
            nine(canvas, art, "rim5", x0, y0, w0, h0, border, hollow=True)
            if i == 2:
                hover(x0, y0, w0, h0, add=(0.16, 0.11, 0.05))
        s = int(26 * sc)
        icon(x0 + (w0 - s) / 2, y0 + (h0 - s) / 2, *pair, s=s)

    # The content card (UI.lua Build): 700 x 470 at (26, 44).
    cx, cy, cw, ch = wx + 26, wy + 44, 700, 470
    nine(canvas, art, "panel", cx, cy, cw, ch - 2, lift(panel, 1 / 0.84))
    nine(canvas, art, "rim6", cx, cy, cw, ch - 2, line, hollow=True)
    # Header: the heading, its rule, the mode segments, the note line.
    text(cx + 14, cy + 8, "Today", ink["yellow"], 11)
    for i in range(cw - 20):
        a = int(255 * 0.45 * (1 - i / float(cw - 20)))
        canvas.alpha_composite(Image.new("RGBA", (1, 1), (255, 209, 0, a)), (cx + 10 + i, cy + 24))
    for i, label in enumerate(("Adventure", "Detours", "Goblin")):
        button(cx + 700 - 322 + i * 104, cy + 2, 104, 24, label, "selected" if i == 2 else "normal")
    text(cx + 14, cy + 27, "Calls 3h \u00b7 Prices 1h \u00b7 Scan 12m", ink["dim"], 10)
    # Next (primary) where Today's panel row sits.
    button(cx + 10, cy + 40, 680, 34, "Next: Post Mithril Bar \u00d720 \u00b7 31s", primary=True, size=14, align="left")
    # The rows: 8 under the panel, 36 px, every 38.
    rows = (
        dict(section=True, name="Do now", b="3", bl=""),
        dict(icon=("D8D8E0", "606070"), name="Post Mithril Bar \u00d720", sub="Fast \u00b7 31s each \u00b7 8h", word="Post",
             wcol="73E680", a="6g 20s", al="Total", b="+1g 40s", bl="Gain", calls=True, risk="73E680"),
        dict(icon=("C9A27A", "5C3A1E"), name="Buy 10 Iron Bar \u2264 9s", sub="Sell ~14s by Fri", word="Flip",
             wcol="F2CC6B", a="90s", al="Cost", b="+40s", bl="Gain", calls=True, hover=True, risk="F2CC6B"),
        dict(icon=("7FA6D6", "2B3F6E"), name="Craft Mithril Spurs \u00d73", sub="Make \u00b7 buy below 9s", word="Make",
             wcol="73E680", a="1g 10s", al="Cost", b="+45s", bl="Gain", calls=True),
        dict(section=True, name="Sell 6", b="+2g 10s", bl="", chevron=True),
        dict(icon=("E8772E", "6B1D0C"), name="Heavy Leather \u00d740", sub="Undercut \u00b7 Repost", word="Repost",
             wcol="B8A584", a="2s 50c", al="Each", b="+1g", bl="Gain", keep=True),
        dict(icon=("FFF1A8", "E09A2B"), name="Thorium Ore \u00d720", sub="Sold \u00b7 4h ago", a="", b="+3g 12s", bl="Sold",
             done=True, pin=True),
        dict(section=True, name="+5g 40s today", b="62%", bl="Working", chevron=True),
    )
    for i, r in enumerate(rows):
        rx, ry, rw, rh = cx + 10, cy + 40 + (i + 1) * 38, 680, 36
        layer = canvas
        if r.get("done"):
            # a done row: alpha 0.6 (drawn on a copy, blended back)
            canvas_backup = canvas.copy()
        nine(canvas, art, "button", rx, ry, rw, rh, lift(row_c, 1 / 0.70))
        nine(canvas, art, "rim5", rx, ry, rw, rh, line, hollow=True)
        if r.get("hover"):
            hover(rx, ry, rw, rh)
        left = 12
        if r.get("icon"):
            icon(rx + 8, ry + 5, *r["icon"])
            left = 42
        name_color = ink["yellow"] if r.get("section") else (ink["dim"] if r.get("done") else ink["gold"])
        if r.get("sub"):
            text(rx + left, ry + 5, r["name"], name_color, 14)
            text(rx + left, ry + 21, r["sub"], ink["dim"], 10)
        else:
            text(rx + left, ry + 11, r["name"], name_color, 14)
        if r.get("risk"):
            draw.ellipse((rx + 33, ry + 9, rx + 40, ry + 16), fill=rgb(r["risk"]))
        if r.get("word"):
            text(rx + 338 + 35, ry + rh // 2, r["word"], r["wcol"], 12, "mm")
        right = 12
        if r.get("calls"):
            for j, kind in enumerate(("done", "later", "pass")):
                bx = rx + rw - 8 - 26 - j * 30
                if r.get("hover") and kind == "done":
                    nine(canvas, art, "button", bx, ry + 5, 26, 26, lift(raised, 1 / 0.70))
                    nine(canvas, art, "rim5", bx, ry + 5, 26, 26, hover_rim, hollow=True)
                glyph(kind, bx, ry + 5)
            right = 8 + 3 * 26 + 8 + 10
        elif r.get("keep"):
            glyph("keep", rx + rw - 8 - 26, ry + 5)
            right = 8 + 26 + 10
        elif r.get("pin"):
            button(rx + rw - 8 - 46, ry + 5, 46, 26, "Pin", size=11)
            glyph("done", rx + rw - 8 - 46 - 4 - 18, ry + 9, 18, 1.0)
            right = 8 + 46 + 4 + 18 + 10
        elif r.get("chevron") and not r.get("b"):
            glyph("later", rx + rw - 12 - 14, ry + 11, 14, 0.6)
        if r.get("a"):
            text(rx + rw - right - 112, ry + rh // 2 - 4, r["a"], ink["white"], 12, "rm")
            text(rx + rw - right - 112, ry + rh // 2 + 9, r["al"], ink["dim"], 9, "rm")
        if r.get("b"):
            col = "73E680" if r["b"].startswith("+") else ink["white"]
            text(rx + rw - right, ry + rh // 2 - 4 if r.get("bl") else ry + rh // 2, r["b"], col, 12, "rm")
            if r.get("bl"):
                text(rx + rw - right, ry + rh // 2 + 9, r["bl"], ink["dim"], 9, "rm")
        if r.get("done"):
            canvas = Image.blend(canvas_backup, canvas, 0.6)
            draw = ImageDraw.Draw(canvas)
    # The slider: a thin track and its thumb (UI.lua's own, unchanged).
    track_top = cy + 40 + 38 + 2
    for yy in range(track_top, track_top + 8 * 38 - 4):
        canvas.alpha_composite(Image.new("RGBA", (3, 1), (173, 128, 66, 51)), (cx + cw - 6, yy))
    nine(canvas, art, "button", cx + cw - 8, track_top, 7, 40, lift(hover_rim, 1 / 0.88, 0.85))
    # The bottom line and the Show all button.
    text(cx + 14, cy + ch - 12, "+5g 40s today \u00b7 3 calls open", ink["dim"], 10, "ld")
    button(cx + (cw - 120) // 2, cy + ch - 8 - 22, 120, 22, "Show all", "hover", size=11)

    os.makedirs(os.path.dirname(os.path.abspath(path)), exist_ok=True)
    canvas = canvas.convert("RGB")
    canvas.save(path)
    root, ext = os.path.splitext(path)
    canvas.resize((W * scale_up, H * scale_up), Image.BICUBIC).save(root + "@2x" + ext)


if __name__ == "__main__":
    pieces = build()
    print("wrote %d images to %s" % (len(pieces), os.path.normpath(OUT)))
    if "--preview" in sys.argv:
        target = sys.argv[sys.argv.index("--preview") + 1]
        preview(pieces, target)
        print("preview " + target)
