#!/usr/bin/env python3
"""The picture behind the window of PingoGram.dmg: a field of snow, and the tracks of a penguin to "Applications".

    art.py <pingo-winter-light.jpg> <folder with Inter> <where to>

The places of the two icons are in dmg.py.
"""
import math
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter, ImageFont

photo, fonts, to = map(Path, sys.argv[1:])
WIDTH, HEIGHT = 640, 460
BIG = 2  # The second picture is for Retina.
INK = (28, 45, 66)

scale = WIDTH * BIG / 786
picture = Image.open(photo).convert("RGB")
picture = picture.resize((WIDTH * BIG, round(picture.height * scale)), Image.LANCZOS)
top = round(1022 * scale)
picture = picture.crop((0, top, WIDTH * BIG, top + HEIGHT * BIG))


def foot(size, turn):
    """One track: three toes and a heel, pressed into the snow."""
    k = 8
    mask = Image.new("L", (size * k, size * k))
    draw = ImageDraw.Draw(mask)
    c = size * k / 2
    for angle, long in ((-34, 0.40), (0, 0.46), (34, 0.40)):
        a = math.radians(angle)
        x, y = c + math.sin(a) * long * size * k, c + 0.2 * size * k - math.cos(a) * long * size * k * 1.35
        draw.line((c, c + 0.2 * size * k, x, y), fill=255, width=round(0.13 * size * k))
        r = 0.065 * size * k
        draw.ellipse((x - r, y - r, x + r, y + r), fill=255)
    r = 0.13 * size * k
    draw.ellipse((c - r, c + 0.2 * size * k - r, c + r, c + 0.2 * size * k + r), fill=255)
    return mask.rotate(-turn, Image.BICUBIC).resize((size, size), Image.LANCZOS)


def press(at, turn):
    size = 15 * BIG
    mask = foot(size, turn)
    x, y = round(at[0] * BIG - size / 2), round(at[1] * BIG - size / 2)
    # The far edge catches the light, the near one is in shadow.
    for shift, colour, much in ((BIG, (255, 255, 255), 0.9), (0, (120, 146, 178), 0.85)):
        picture.paste(Image.new("RGB", mask.size, colour), (x, y + shift), mask.point(lambda v: round(v * much)))


steps = 7
for i in range(steps):
    x = 250 + i * 140 / (steps - 1)
    side = 6 if i % 2 else -6
    press((x, 210 + side + 5 * math.sin(i / (steps - 1) * math.pi)), 90 + (5 if i % 2 else -5))

draw = ImageDraw.Draw(picture)


def words(y, text, size, face):
    font = ImageFont.truetype(str(fonts / face), size * BIG)
    draw.text((WIDTH * BIG / 2, y * BIG), text, font=font, fill=INK, anchor="ms")


words(338, "Перетащите PingoGram в папку «Программы»", 17, "Inter-SemiBold.otf")
words(388, "Если Mac не откроет PingoGram в первый раз, зайдите в «Системные настройки»,", 12, "Inter-Regular.otf")
words(406, "раздел «Конфиденциальность и безопасность», и нажмите «Всё равно открыть».", 12, "Inter-Regular.otf")

to.mkdir(parents=True, exist_ok=True)
picture.save(to / "back@2x.png", optimize=True)
picture.resize((WIDTH, HEIGHT), Image.LANCZOS).save(to / "back.png", optimize=True)
