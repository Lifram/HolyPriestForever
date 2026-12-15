"""Update the quest data if a newer QuestieDB exists, then bring up Battle.net to press Play.

Runs without a window (pythonw). Messages go to Tools/update.log. Any failure,
including being offline, is logged and the game still starts.
"""
from datetime import datetime
from pathlib import Path
import subprocess
import sys

TOOLS = Path(__file__).resolve().parent
LOG = TOOLS / "update.log"
BATTLE_NET = Path(r"C:\Program Files (x86)\Battle.net\Battle.net.exe")
sys.path.insert(0, str(TOOLS))


def game_running():
    result = subprocess.run(["tasklist", "/FI", "IMAGENAME eq Wow.exe", "/NH"],
                            capture_output=True, text=True, creationflags=subprocess.CREATE_NO_WINDOW)
    return "wow.exe" in result.stdout.lower()


def main():
    # Keep only recent history so the log never grows large.
    lines = LOG.read_text(encoding="utf-8").splitlines()[-200:] if LOG.exists() else []
    with LOG.open("w", encoding="utf-8") as log:
        log.write("\n".join(lines) + ("\n" if lines else ""))
        log.write(f"\n== {datetime.now():%Y-%m-%d %H:%M} ==\n")
        sys.stdout = sys.stderr = log
        try:
            import update_quest_data
            update_quest_data.TIMEOUT = 15
            update_quest_data.main()
        except Exception as error:
            print(f"Update skipped: {error}")
        finally:
            sys.stdout, sys.stderr = sys.__stdout__, sys.__stderr__
        if game_running():
            log.write("WoW is already running; not starting another copy.\n")
        else:
            # Starting Battle.net again brings its open window to the front, ready for Play.
            # (Forever has no known launch code, so it cannot press Play itself.)
            subprocess.Popen([str(BATTLE_NET)], cwd=str(BATTLE_NET.parent))


if __name__ == "__main__":
    main()
