"""Generate Folio launcher PNGs in the two-colour tonal palette."""
from PIL import Image, ImageDraw
import os

SAGE = (0x2F, 0x6B, 0x55, 255)
SAGE_TINT = (0xDC, 0xEB, 0xE4, 255)
CREAM = (0xFB, 0xF6, 0xEC, 255)

BASE = os.path.join("android", "app", "src", "main", "res")
SIZES = {
    "mipmap-mdpi": 48,
    "mipmap-hdpi": 72,
    "mipmap-xhdpi": 96,
    "mipmap-xxhdpi": 144,
    "mipmap-xxxhdpi": 192,
}


def draw_icon(size, round_icon):
    scale = size / 108.0
    image = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    draw = ImageDraw.Draw(image)

    radius = size // 2 if round_icon else int(size * 0.22)
    draw.rounded_rectangle((0, 0, size - 1, size - 1), radius=radius, fill=SAGE)

    def s(value):
        return value * scale

    # Back card uses the sage tint step so the stack reads clearly.
    draw.rounded_rectangle(
        (s(40), s(36), s(84), s(75)), radius=s(6), fill=SAGE_TINT
    )
    # Front cream index card.
    draw.rounded_rectangle(
        (s(24), s(29), s(70), s(68)), radius=s(6), fill=CREAM
    )
    # Thin sage rule lines on the card.
    for y, width in ((42, 36), (51, 28), (60, 19)):
        draw.rounded_rectangle(
            (s(29), s(y), s(29 + width), s(y + 3)),
            radius=s(1.5),
            fill=SAGE,
        )

    return image


for folder, size in SIZES.items():
    target = os.path.join(BASE, folder)
    os.makedirs(target, exist_ok=True)
    draw_icon(size, False).save(os.path.join(target, "ic_launcher.png"))
    draw_icon(size, True).save(os.path.join(target, "ic_launcher_round.png"))
    print(f"{folder}: {size}px")
