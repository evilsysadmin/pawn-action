"""Require a reviewed player-note decision on player-visible PRs."""
import json
import os
from pathlib import Path
import re
import subprocess
import sys

JOURNAL = "games/pawn-slug-godot/web/player-release-journal.json"
ROOT = "games/pawn-slug-godot/"


def decision(paths, old, new, body):
    visible = any(path.startswith(ROOT) and path != JOURNAL and not path.endswith("/AGENTS.md")
                  for path in paths)
    if not visible:
        return "not-player-facing"
    added = JOURNAL in paths and bool({r["id"] for r in new} - {r["id"] for r in old})
    declarations = [line for line in body.splitlines() if line.startswith("Player notes:")]
    if added:
        return "conflicting-decision" if any(line.startswith("Player notes: none") for line in declarations) else "new-note"
    if len(declarations) == 1 and re.fullmatch(r"Player notes: none - \S.{10,}", declarations[0]):
        return "explicitly-no-player-change"
    return "missing-decision"


def main():
    event = json.loads(Path(os.environ["GITHUB_EVENT_PATH"]).read_text())
    base = event["pull_request"]["base"]["sha"]
    if not re.fullmatch(r"[a-f0-9]{40}", base):
        raise ValueError()
    def git(*args):
        return subprocess.check_output(["git", *args], text=True)
    if git("rev-parse", "HEAD^1").strip() != base:
        raise ValueError()
    paths = git("diff", "--name-only", "--no-renames", "-z", base, "HEAD").split("\0")
    new = json.loads(Path(JOURNAL).read_text())
    old = json.loads(git("show", base+":"+JOURNAL)) if git("ls-tree", base, "--", JOURNAL).strip() else []
    if not new or (not old and JOURNAL not in paths):
        raise ValueError()
    result = decision(paths, old, new, event["pull_request"].get("body") or "")
    if result in ("new-note", "not-player-facing", "explicitly-no-player-change"):
        print("PLAYER_NOTES_DECISION", result)
        return 0
    return 1


if __name__ == "__main__":
    try:
        if main() == 0:
            sys.exit(0)
    except (ValueError, KeyError, OSError, subprocess.SubprocessError):
        pass
    print("::error::Add a new player journal ID or a reviewed Player notes: none - <reason> PR declaration.")
    sys.exit(1)
