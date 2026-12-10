"""Build a standard 52-card atlas in the game's suit-major order."""
from pathlib import Path
import base64
import io
import re
import sys

from PIL import Image, ImageDraw, ImageFont

CELL = (156, 218)
PAPER = "#fffcf3"
SUITS = "♠♥♦♣"
FONT = "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf"
INDEX = ImageFont.truetype(FONT, 28)
PIP = ImageFont.truetype(FONT, 38)
ACE = ImageFont.truetype(FONT, 85)
SMALL = ImageFont.truetype(FONT, 23)
RANKS = "A 2 3 4 5 6 7 8 9 10 J Q K".split()


def pips(rank):
    if rank <= 3:
        return [(78, y) for y in ((109,) if rank == 1 else
                                 (47, 171) if rank == 2 else (47, 109, 171))]
    rows = (47, 171) if rank <= 5 else (47, 109, 171) if rank <= 8 else (47, 88, 130, 171)
    centers = {5: (109,), 7: (78,), 8: (78, 140), 9: (109,), 10: (67, 151)}
    return [(x, y) for y in rows for x in (51, 105)] + [(78, y) for y in centers.get(rank, ())]


def court(rank, suit, ink):
    # Original reversible court art. Navy, scarlet and gold evoke printed court engravings.
    w, h = 94, 154
    half = Image.new("RGB", (w, h // 2), "#fff2d3")
    d = ImageDraw.Draw(half)
    navy, red, gold, line, skin = "#173761", "#a52a32", "#db9d35", "#251c2e", "#f5cf9e"
    style = (navy, red, "#2e6e60", "#594378")[suit]
    d.polygon([(0, 77), (12, 48), (36, 37), (57, 40), (84, 51), (94, 77)],
              fill=style, outline=line, width=2)
    d.polygon([(22, 77), (35, 46), (57, 50), (77, 77)], fill=red, outline=line, width=2)
    d.polygon([(26, 77), (41, 50), (48, 54), (38, 77)], fill=gold)
    d.polygon([(56, 53), (63, 49), (83, 77), (72, 77)], fill=gold)
    for x in range(12, 90, 13):
        d.polygon([(x, 68), (x+4, 72), (x, 76), (x-4, 72)], fill=gold)
    d.polygon([(33, 23), (58, 17), (65, 35), (60, 50), (46, 54), (35, 43)],
              fill=skin, outline=line, width=2)
    d.polygon([(31, 19), (58, 12), (66, 26), (61, 38), (54, 29), (36, 38)], fill=line)
    d.line((42, 34, 50, 32), fill=line, width=2)
    d.line((55, 32, 60, 32), fill=line, width=2)
    d.line((53, 34, 54, 40, 50, 40), fill="#9b554c", width=2)
    d.line((47, 45, 56, 45), fill="#873c42", width=2)
    if rank == "J":
        d.polygon([(26, 25), (31, 14), (48, 10), (60, 17), (67, 25)], fill=style, outline=line, width=2)
        d.polygon([(32, 18), (21, 8), (37, 11), (46, 15)], fill=gold, outline=line)
        d.line((76, 8, 77, 65), fill=line, width=4)
        d.polygon([(76, 5), (83, 18), (75, 31), (69, 18)], fill=gold, outline=line)
    else:
        d.polygon([(28, 12), (35, 17), (41, 7), (49, 15), (57, 6), (64, 15),
                   (70, 10), (67, 24), (30, 24)], fill=gold, outline=line, width=2)
        for x in (38, 49, 60):
            d.ellipse((x-2, 17, x+2, 21), fill=red)
        if rank == "Q":
            d.line((15, 64, 22, 23), fill="#476045", width=3)
            for x, y in ((18, 18), (25, 18), (17, 24), (25, 24)):
                d.ellipse((x-4, y-4, x+4, y+4), fill=red, outline=line)
        else:
            d.polygon([(41, 44), (47, 48), (58, 43), (57, 52), (48, 56)], fill=line)
            d.polygon([(81, 3), (85, 15), (78, 56), (72, 55), (78, 14)], fill="#dde5ea", outline=line)
            d.line((69, 50, 85, 53), fill=gold, width=4)
    d.text((13, 14), SUITS[suit], fill=ink, font=SMALL, anchor="mm")
    tile = Image.new("RGB", (w, h))
    tile.paste(half, (0, 0))
    tile.paste(half.transpose(Image.Transpose.ROTATE_180), (0, h // 2))
    ImageDraw.Draw(tile).rectangle((0, 0, w-1, h-1), outline=line, width=2)
    return tile


def card(rank, suit):
    image = Image.new("RGB", CELL, PAPER)
    ink = "#ad1834" if suit in (1, 2) else "#121520"
    corner = Image.new("RGB", (33, 60), PAPER)
    mark = ImageDraw.Draw(corner)
    mark.text((16, 17), rank, font=INDEX if rank != "10" else ImageFont.truetype(FONT, 24),
              fill=ink, anchor="mm", stroke_width=1)
    mark.text((16, 43), SUITS[suit], font=SMALL, fill=ink, anchor="mm")
    image.paste(corner, (3, 3))
    image.paste(corner.transpose(Image.Transpose.ROTATE_180), (120, 155))
    if rank in "JQK":
        image.paste(court(rank, suit, ink), (31, 32))
    else:
        value = 1 if rank == "A" else int(rank)
        layout = pips(value)
        assert len(layout) == value and len(set(layout)) == value
        font = ACE if value == 1 else PIP
        stamp = Image.new("RGBA", (92, 98))
        ImageDraw.Draw(stamp).text((46, 49), SUITS[suit], font=font, fill=ink, anchor="mm")
        for x, y in layout:
            glyph = stamp.transpose(Image.Transpose.ROTATE_180) if y > CELL[1] / 2 else stamp
            image.paste(glyph, (x-46, y-49), glyph)
    ImageDraw.Draw(image).rounded_rectangle((1, 1, 154, 216), radius=6, outline="#a8a5a4", width=2)
    return image


def build(path, preview):
    source = path.read_text()
    packed = re.compile(r'PackedByteArray\("([^"]+)"\)')
    previous = Image.open(io.BytesIO(base64.b64decode(packed.search(source)[1])))
    w, h = CELL
    image = Image.new("RGB", (13*w, 5*h), PAPER)
    for s in range(4):
        for i, rank in enumerate(RANKS):
            image.paste(card(rank, s), (i*w, s*h))
    # Preserve the fifth atlas row, including its existing fallback back.
    image.paste(previous.crop((0, round(previous.height*4/5), previous.width, previous.height))
                .resize((w*13, h), Image.Resampling.LANCZOS), (0, h*4))
    buffer = io.BytesIO()
    image.save(buffer, format="JPEG", quality=92, subsampling=0, optimize=True)
    blob = base64.b64encode(buffer.getvalue()).decode()
    path.write_text(packed.sub(lambda _: f'PackedByteArray("{blob}")', source, count=1))
    image.crop((0, 0, 13*w, 4*h)).save(preview)


if __name__ == "__main__":
    build(Path(__file__).resolve().parents[1] / "assets/texture_data/card_atlas.tres", Path(sys.argv[1]))
