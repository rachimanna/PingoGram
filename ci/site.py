#!/usr/bin/env python3
"""Makes the site ready to be served: puts the newest build into it, with lists that point to the site itself.

Usage: site.py <site-folder> <folder with PingoGram.ipa, altstore.json and scarlet.json of the release> <output-folder>
"""
import json
import pathlib
import shutil
import sys

SITE = "https://rachimanna.github.io/PingoGram/"


def main():
    site, release, output = (pathlib.Path(a) for a in sys.argv[1:4])
    shutil.copytree(site, output)
    shutil.copyfile(release / "PingoGram.ipa", output / "PingoGram.ipa")
    store = json.loads((release / "altstore.json").read_text())
    store.update(iconURL=SITE + "img/penguin.png", website=SITE)
    for app in store["apps"]:
        app["iconURL"] = store["iconURL"]
        for version in app["versions"][:1]:
            if version["size"] != (output / "PingoGram.ipa").stat().st_size:
                sys.exit("The list and the file are from different builds")
            version["downloadURL"] = SITE + "PingoGram.ipa"
        app["versions"] = app["versions"][:1]
    (output / "altstore.json").write_text(json.dumps(store, ensure_ascii=False, indent=2))
    scarlet = json.loads((release / "scarlet.json").read_text())
    scarlet["META"]["repoIcon"] = store["iconURL"]
    for app in scarlet["PingoGram"]:
        app.update(down=SITE + "PingoGram.ipa", icon=store["iconURL"])
    (output / "scarlet.json").write_text(json.dumps(scarlet, ensure_ascii=False, indent=2))
    print("build", store["apps"][0]["versions"][0]["buildVersion"])


if __name__ == "__main__":
    main()
