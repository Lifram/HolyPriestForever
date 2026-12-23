"""Bring this add-on folder up to date with the version on GitHub.

Usage:  python -I download_update.py
The daily GitHub job builds and checks the quest data, so nothing is built here. It only ever
moves the folder forward: with work of your own in the way it changes nothing and says so.
"""
from pathlib import Path
import os
import subprocess
import sys

ADDON = Path(__file__).resolve().parent.parent
TIMEOUT = 15  # seconds, so being offline never delays the game


def git(folder, *arguments):
    """(worked, what it printed) without a window or a password question."""
    result = subprocess.run(["git", *arguments], cwd=folder, capture_output=True, text=True, encoding="utf-8",
                            errors="replace", timeout=TIMEOUT, creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0),
                            env={**os.environ, "GIT_TERMINAL_PROMPT": "0", "GCM_INTERACTIVE": "never"})
    return result.returncode == 0, (result.stdout + result.stderr).strip()


def quest_data(folder):
    first = (Path(folder) / "QuestPickupData.lua").read_text(encoding="utf-8").split("\n", 1)[0]
    return first.partition("from ")[2].partition(" by ")[0] or "unknown quest data"


def update(folder=ADDON):
    """Returns 0 when the folder has everything from GitHub, 1 when it was left as it is."""
    _, branch = git(folder, "rev-parse", "--abbrev-ref", "HEAD")
    if branch != "main":
        print(f"The folder is on '{branch}', not on main. Nothing changed.")
        return 1
    worked, said = git(folder, "fetch", "--quiet", "origin", "main")
    if not worked:
        print(f"GitHub could not be reached. Nothing changed.\n{said}")
        return 1
    # How many commits only this folder has, and only GitHub has.
    ours, theirs = map(int, git(folder, "rev-list", "--left-right", "--count", "HEAD...FETCH_HEAD")[1].split())
    if not theirs:
        print(f"Already up to date: {quest_data(folder)}.")
        return 0
    if ours:
        print(f"GitHub has {theirs} new commit(s), but {ours} here are not on GitHub yet. "
              "Nothing changed: combine them first.")
        return 1
    worked, said = git(folder, "merge", "--ff-only", "--quiet", "FETCH_HEAD")
    if not worked:
        print(f"Unsaved work in this folder is in the way. Nothing changed.\n{said}")
        return 1
    print(f"Updated: {quest_data(folder)}. In game, type /reload; if the add-on got new files, restart the game.")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(update())
    except Exception as error:  # report plainly instead of a traceback in the console window
        print(f"Update failed, nothing changed: {error}")
        sys.exit(1)
