#!/usr/bin/env python3
"""The pictures of the installer, made of the ones the program has.

    setup_art.py <folder of the pictures> <icon.ico> <where to>
"""
import shutil
import sys
from pathlib import Path

from PIL import Image, ImageDraw

art, icon, to = map(Path, sys.argv[1:])
to.mkdir(parents=True, exist_ok=True)

# The strip at the left of the first and the last page: 164x314 at 100 %, here for 250 %.
width, height = 410, 785
photo = Image.open(art / "pingo-winter-light.jpg").convert("RGB")
high = round(photo.height * width / photo.width)
photo = photo.resize((width, high), Image.LANCZOS)
top = round((high - height) * 0.45)
side = photo.crop((0, top, width, top + height))

# The mark, with rounded corners as on the first screen.
mark = 180
logo = Image.open(art / "pingo-logo.png").convert("RGB").resize((mark, mark), Image.LANCZOS)
corners = Image.new("L", (mark * 4, mark * 4))
ImageDraw.Draw(corners).rounded_rectangle((0, 0, mark * 4 - 1, mark * 4 - 1), mark, fill=255)
side.paste(logo, ((width - mark) // 2, 96), corners.resize((mark, mark), Image.LANCZOS))
side.save(to / "side.bmp")

logo.resize((138, 138), Image.LANCZOS).save(to / "small.bmp")
shutil.copyfile(icon, to / "icon.ico")
