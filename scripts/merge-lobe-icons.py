# /// script
# requires-python = ">=3.9"
# dependencies = ["fonttools"]
# ///
"""Merge the lobe-icons brand logos into your terminal font.

Only needed for terminals that ignore separately installed symbol fonts (e.g. Warp).
Writes new "<name>-Lobe.ttf" files to the current directory; the originals are not modified.

    uv run merge-lobe-icons.py lobe-icons.ttf MyFont-Regular.ttf MyFont-Bold.ttf ...
"""

import sys
from pathlib import Path

from fontTools.pens.boundsPen import BoundsPen
from fontTools.pens.transformPen import TransformPen
from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.ttLib import TTFont
from fontTools.ttLib.tables._c_m_a_p import CmapSubtable

LOGOS = range(0xF4000, 0xF4800)


def merge(lobe, path):
    font = TTFont(path)
    if "glyf" not in font or "fvar" in font:
        sys.exit(f"{path}: only static TrueType (.ttf) fonts are supported")

    before = dict(font.getBestCmap())
    cell = font["hmtx"][before[ord("M")]][0]
    middle = font["glyf"][before[ord("H")]].yMax / 2
    glyphs = lobe.getGlyphSet()
    order = list(font.getGlyphOrder())
    added = {}

    for codepoint, source in lobe.getBestCmap().items():
        bounds = BoundsPen(glyphs)
        glyphs[source].draw(bounds)
        if codepoint not in LOGOS or not bounds.bounds:
            continue
        x0, y0, x1, y1 = bounds.bounds
        # Same scale for every logo, unless one would spill out of its cell
        scale = min(cell / lobe["head"].unitsPerEm, cell / max(x1 - x0, y1 - y0))
        pen = TTGlyphPen(None)
        offset = (cell / 2 - scale * (x0 + x1) / 2, middle - scale * (y0 + y1) / 2)
        glyphs[source].draw(TransformPen(pen, (scale, 0, 0, scale, *offset)))
        glyph = pen.glyph()
        glyph.recalcBounds(font["glyf"])

        name = f"lobe_{codepoint:X}"
        font["glyf"].glyphs[name] = glyph
        font["hmtx"].metrics[name] = (cell, glyph.xMin)
        added[codepoint] = name
        if name not in order:
            order.append(name)

    font.setGlyphOrder(order)
    font["glyf"].setGlyphOrder(order)

    # Logos live above U+FFFF, which only format 12 tables can map
    tables = [t for t in font["cmap"].tables if t.format == 12]
    if not tables:
        table = CmapSubtable.newSubtable(12)
        table.platformID, table.platEncID, table.language = 3, 10, 0
        table.cmap = dict(before)
        font["cmap"].tables.append(table)
        tables = [table]
    for table in tables:
        table.cmap.update(added)

    # A distinct name lets the result be installed next to the original
    for record in font["name"].names:
        text = record.toUnicode()
        if record.nameID in (1, 3, 4, 16):
            record.string = f"{text} Lobe"
        elif record.nameID == 6:
            family, dash, style = text.partition("-")
            record.string = f"{family}Lobe{dash}{style}"

    out = Path(f"{Path(path).stem}-Lobe.ttf")
    font.save(out)

    after = TTFont(out).getBestCmap()
    if any(after.get(k) != v for k, v in {**before, **added}.items()):
        out.unlink()
        sys.exit(f"{path}: merge check failed, nothing written")
    family = font["name"].getDebugName(16) or font["name"].getDebugName(1)
    print(f'{out}: {len(added)} logos, select "{family}" in your terminal')


if __name__ == "__main__":
    if len(sys.argv) < 3:
        sys.exit(__doc__)
    lobe_font = TTFont(sys.argv[1])
    for font_path in sys.argv[2:]:
        # A rerun's glob also matches our own output
        if not Path(font_path).stem.endswith("-Lobe"):
            merge(lobe_font, font_path)
