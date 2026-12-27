#!/usr/bin/env python3
"""Makes the lists for the app and the installers point here.

Usage: lists.py <folder with PingoGram.ipa, altstore.json and scarlet.json of a build> <tag>
"""
import json
import pathlib
import sys

SITE = "https://pingogram.github.io/"


def main():
    folder, tag = pathlib.Path(sys.argv[1]), sys.argv[2]
    file, icon = f"https://github.com/pingogram/pingogram.github.io/releases/download/{tag}/PingoGram.ipa", SITE + "img/penguin.png"
    store = json.loads((folder / "altstore.json").read_text())
    store.update(iconURL=icon, website=SITE)
    (app,) = store["apps"]
    (version,) = app["versions"]
    if tag != f"build-{version['buildVersion']}" or version["size"] != (folder / "PingoGram.ipa").stat().st_size:
        sys.exit("The list and the file are from different builds")
    app["iconURL"], version["downloadURL"] = icon, file
    scarlet = json.loads((folder / "scarlet.json").read_text())
    scarlet["META"]["repoIcon"] = icon
    for item in scarlet["PingoGram"]:
        item.update(down=file, icon=icon)
    for name, content in (("altstore.json", store), ("scarlet.json", scarlet)):
        (folder / name).write_text(json.dumps(content, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
