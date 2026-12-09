"""One pixel grid for the QrOpen wordmark and folder mark."""
from pathlib import Path
import re

INK = "#201d1d"
CREAM = "#fdfcfc"

# A white pixel folder with a dark outline and two transfer arrows.
# @ is the outline, + is the face, # is arrow ink, and . is transparent.
FOLDER = (
    "................",
    "................",
    "..@@@@..........",
    ".@++++@.........",
    ".@+++++@@@@@@@@.",
    ".@+++++++#++++@.",
    ".@++++++++#+++@.",
    ".@++########++@.",
    ".@++++++++#+++@.",
    ".@++++#++#++++@.",
    ".@+++#++++++++@.",
    ".@++########++@.",
    ".@+++#++++++++@.",
    ".@++++#+++++++@.",
    ".@@@@@@@@@@@@@@.",
    "................",
)


def pixels(rows, symbols="1"):
    for y, row in enumerate(rows):
        for x, bit in enumerate(row):
            if bit in symbols:
                yield x, y


def svg_path(rows, symbols="1"):
    return "".join(f"M{x} {y}h1v1h-1z" for x, y in pixels(rows, symbols))


def svg(rows, label, css):
    path = svg_path(rows)
    return (f'<svg class="{css}" viewBox="0 0 {len(rows[0])} {len(rows)}" '
            f'{label} shape-rendering="crispEdges"><path fill="currentColor" d="{path}"/></svg>')


def folder_svg():
    face = svg_path(FOLDER, "+")
    ink = svg_path(FOLDER, "@#")
    return ('<svg class="pixel-logo" viewBox="0 0 16 16" aria-hidden="true" '
            'shape-rendering="crispEdges">'
            f'<path fill="{CREAM}" d="{face}"/>'
            f'<path fill="{INK}" d="{ink}"/></svg>')


def browser_brand():
    text = Path(__file__).with_name("desktop.tcl").read_text(encoding="utf-8")
    grid = re.search(r"^set qropenWordmark \{\n(.*?)^\}", text, re.M | re.S)
    glyphs = re.findall(r"\{([01]{5}(?: [01]{5}){4})\}", grid.group(1))
    if len(glyphs) != 7:
        raise ValueError("QR-OPEN wordmark must contain seven 5x5 glyphs")
    rows = ["0".join(glyph.split()[y] for glyph in glyphs) for y in range(5)]
    return (folder_svg()
            + svg(rows, 'role="img" aria-label="QR-OPEN"', "pixel-wordmark"))


def write_icons():
    from PIL import Image, ImageDraw

    root = Path(__file__).resolve().parent.parent / "images"

    def icon(outline=INK):
        canvas = Image.new("RGBA", (16, 16))
        draw = ImageDraw.Draw(canvas)
        for symbols, color in (("@", outline), ("#", INK), ("+", CREAM)):
            for xy in pixels(FOLDER, symbols):
                draw.point(xy, fill=color)
        return canvas

    app = icon()
    for name, image in (("file-folder.png", app),
                        ("file-folder-white.png", icon("#9a9898"))):
        image.resize((512, 512), Image.Resampling.NEAREST).save(root / name)
    app.resize((512, 512), Image.Resampling.NEAREST).save(root / "qropen-pixel-app.png")
    sizes = [16, 24, 32, 48, 64, 128, 256]
    app.resize((256, 256), Image.Resampling.NEAREST).save(
        root / "file-folder.ico", sizes=[(i, i) for i in sizes],
        append_images=[app.resize((i, i), Image.Resampling.NEAREST) for i in sizes[:-1]],
    )


if __name__ == "__main__":
    write_icons()
