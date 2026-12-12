"""改名时更新旧开发版已有的 Dock 条目。保留其他应用和条目顺序。"""
from pathlib import Path
import plistlib
import subprocess
import sys
from urllib.parse import unquote, urlsplit


def migrate(tiles, previous, target):
    changed = False
    for tile in tiles:
        data = tile.get("tile-data", {})
        if data.get("bundle-identifier") != "io.github.chenmozhe008.shandian":
            continue
        location = urlsplit(data.get("file-data", {}).get("_CFURLString", ""))
        if location.scheme != "file" or Path(unquote(location.path)) != previous:
            continue
        data.pop("book", None)
        data.update({"bundle-identifier": "io.github.git-qiaozq.idm", "file-label": target.stem})
        data["file-data"]["_CFURLString"] = target.as_uri() + "/"
        changed = True
    return changed


if __name__ == "__main__":
    dock = plistlib.loads(subprocess.check_output(["defaults", "export", "com.apple.dock", "-"]))
    apps = dock.get("persistent-apps", [])
    if migrate(apps, Path(sys.argv[1]), Path(sys.argv[2])):
        subprocess.run(["defaults", "write", "com.apple.dock", "persistent-apps",
                        plistlib.dumps(apps, sort_keys=False).decode()], check=True)
        subprocess.run(["killall", "-HUP", "Dock"], check=False)
