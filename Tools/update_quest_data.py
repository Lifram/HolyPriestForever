"""Check GitHub for a newer QuestieDB release and, if there is one, rebuild the add-on's quest data.

Usage:  python -I update_quest_data.py [--force]
Only data is read from the download; none of its code is run. The previous data
files are kept in Tools/backups/<old version>/ so an update can be undone.
The daily GitHub job runs this. On your own PC use download_update.py, which takes the
finished data from GitHub: building it here as well makes the two copies clash.
"""
from pathlib import Path
import json
import shutil
import sys
import tempfile
import urllib.request
import zipfile

TOOLS = Path(__file__).resolve().parent
ADDON = TOOLS.parent
sys.path.insert(0, str(TOOLS))
import export_quest_data  # noqa: E402

RELEASES = "https://api.github.com/repos/Questie/QuestieDB/releases/latest"
DATA_FILES = ("QuestPickupData.lua", "DungeonQuestData.lua", "QuestEnemyData.lua")


TIMEOUT = 60  # seconds


def fetch(url, accept="application/octet-stream"):
    request = urllib.request.Request(url, headers={"User-Agent": "quest-data-updater", "Accept": accept})
    with urllib.request.urlopen(request, timeout=TIMEOUT) as response:
        return response.read()


def version_key(version):
    return tuple(int(part) if part.isdigit() else 0 for part in (version or "0").lstrip("v").split("."))


def main(force=False):
    installed, _ = export_quest_data.installed_data(ADDON)
    print(f"Installed quest data: QuestieDB {installed or 'unknown'}")
    release = json.loads(fetch(RELEASES, "application/vnd.github+json"))
    latest = release["tag_name"].lstrip("v")
    print(f"Latest QuestieDB release: {latest} ({release.get('published_at', '')[:10]})")
    if not force and installed and version_key(latest) <= version_key(installed):
        export_quest_data.mark_checked(ADDON)
        print("Already up to date.")
        return 0

    asset = next((a for a in release.get("assets", []) if a["name"].endswith("-Forever.zip")), None)
    if not asset or not asset["browser_download_url"].startswith("https://github.com/Questie/QuestieDB/"):
        print("This release has no Forever download. Nothing changed.")
        return 1

    with tempfile.TemporaryDirectory() as temp:
        temp = Path(temp)
        print(f"Downloading {asset['name']} ({asset['size'] // 1024} KB)...")
        archive = temp / asset["name"]
        archive.write_bytes(fetch(asset["browser_download_url"]))
        with zipfile.ZipFile(archive) as zf:
            if any(name.startswith(("/", "\\")) or ".." in Path(name).parts for name in zf.namelist()):
                print("The download contains unsafe file paths. Nothing changed.")
                return 1
            zf.extractall(temp / "release")
        source = next((p.parent for p in (temp / "release").rglob("QuestieDB_Forever.toc")), None)
        if not source:
            print("The download has no Forever data. Nothing changed.")
            return 1

        # Build into a scratch folder first, so a failed export never leaves half-written files.
        staging = temp / "staging"
        staging.mkdir()
        for name in DATA_FILES:
            if (ADDON / name).exists():
                shutil.copy2(ADDON / name, staging / name)
        result = export_quest_data.main(source, staging)

        backup = TOOLS / "backups" / (installed or "unknown")
        backup.mkdir(parents=True, exist_ok=True)
        for name in DATA_FILES:
            if (ADDON / name).exists():
                shutil.copy2(ADDON / name, backup / name)
            shutil.copy2(staging / name, ADDON / name)
        licence = source / "LICENSE.md"
        if licence.exists():
            shutil.copy2(licence, ADDON / "QuestieDB-LICENSE.txt")

    print(f"\nUpdated quest data to QuestieDB {result['version']}: "
          f"{result['added']} new quests, {result['removed']} removed.")
    print(f"Previous files saved in {backup}")
    print("In game, type /reload (or log in) to load the new data.")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main(force="--force" in sys.argv))
    except Exception as error:  # report plainly instead of a traceback in the console window
        print(f"Update failed: {error}\nNothing was changed unless the messages above say otherwise.")
        sys.exit(1)
