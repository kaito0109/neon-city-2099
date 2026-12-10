"""Generate the NEON PEARL chip UV atlas and reversible playing-card back."""
from pathlib import Path
import sys

from PIL import Image, ImageDraw, ImageFont

CHIPS = (
    (25, "#15563f", "#e7aab6"), (100, "#252428", "#e5a5b4"),
    (500, "#462a67", "#c6a1e4"), (1000, "#ae144d", "#f1ddc6"),
    (5000, "#843822", "#f1c783"), (10000, "#1e3559", "#eea45b"),
)
SERIF = "/usr/share/fonts/truetype/dejavu/DejaVuSerif-Bold.ttf"


def face(amount, base, insert):
    image = Image.new("RGB", (160, 160), base)
    draw = ImageDraw.Draw(image)
    for angle in (45, 135, 225, 315):
        draw.pieslice((1, 1, 158, 158), angle - 10, angle + 10, fill=insert)
    draw.ellipse((15, 15, 145, 145), fill=base, outline="#151215", width=2)
    draw.ellipse((23, 23, 137, 137), fill="#f6e9dc", outline="#971d42", width=2)
    draw.ellipse((27, 27, 133, 133), outline="#d9acaf", width=1)
    for direction in (-1, 1):
        for i in range(3):
            draw.polygon([(80, 66), (80 + direction * (13 + 6*i), 47 + 4*i),
                          (80 + direction * (20 + 5*i), 48 + 6*i),
                          (80 + direction * 9, 67)], fill="#871d3e")
    draw.ellipse((74, 49, 86, 61), fill="#c4869e", outline="#68223c")
    draw.ellipse((76, 50, 80, 54), fill="#fff3e5")
    draw.text((80, 77), "NEON PEARL", font=ImageFont.truetype(SERIF, 11),
              fill="#75203b", anchor="mm")
    draw.text((80, 101), str(amount), font=ImageFont.truetype(SERIF, 25 if amount < 10000 else 21),
              fill="#66152e", anchor="mm")
    return image


def chip_atlas(path):
    atlas = Image.new("RGB", (1024, 1024), "#1c1922")
    for index, (amount, base, insert) in enumerate(CHIPS):
        x, y = 512 * (index % 2), 320 * (index // 2)
        label = face(amount, base, insert)
        atlas.paste(label, (x + 12, y + 12))
        atlas.paste(label, (x + 188, y + 12))
        draw = ImageDraw.Draw(atlas)
        draw.rectangle((x + 12, y + 192, x + 491, y + 239), fill=base)
        # The strip spans a full turn and repeats every quarter turn.
        for part in range(4):
            middle = x + 12 + 60 + part * 120
            draw.rectangle((middle - 13, y + 192, middle + 13, y + 239), fill=insert)
        draw.text((x + 12, y + 260), f"{amount}   FACE / REVERSE / EDGE",
                  font=ImageFont.truetype(SERIF, 14), fill="#f6e9dc")
    atlas.save(path)


def card_back(path):
    image = Image.new("RGB", (378, 528), "#651d42")
    draw = ImageDraw.Draw(image)
    # Half-turn symmetry with a full-bleed crossed diamond lattice.
    for row in range(-1, 24):
        y = 12 + row * 24
        for col in range(-1, 17):
            x = 9 + col * 24
            draw.polygon([(x, y-12), (x+12, y), (x, y+12), (x-12, y)],
                         fill="#742551", outline="#dab5b8")
            draw.polygon([(x, y-7), (x+7, y), (x, y+7), (x-7, y)],
                         fill="#451630", outline="#a65d7e")
            draw.ellipse((x-1, y-1, x+1, y+1), fill="#f9e6cf")
    image.save(path, quality=96, subsampling=0)


if __name__ == "__main__":
    output = Path(sys.argv[1])
    output.mkdir(parents=True, exist_ok=True)
    chip_atlas(output / "neon_pearl_chip_uv.png")
    card_back(output / "neon_pearl_card_back.jpg")
