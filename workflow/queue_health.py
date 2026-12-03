"""Classify blocked tasks for queue admission and offer a bounded build repair."""
import json
import os
from pathlib import Path
import sqlite3
import subprocess
import sys

REPAIR = "Automatic build repair: "
IDLE = {"backlog", "blocked", "signoff", "done", "cancelled"}


def counts(tasks):
    """Only human decisions count toward the waiting limit. Fail closed on missing events."""
    waiting = sum(t["stage"] == "signoff" for t in tasks)
    blocked = [t for t in tasks if t["stage"] == "blocked"]
    if blocked:
        home = Path(os.environ.get("ENSO_HOME", Path.home() / ".enso"))
        with sqlite3.connect((home / "enso.db").as_uri() + "?mode=ro", uri=True) as con:
            for task in blocked:
                row = con.execute(
                    "SELECT payload FROM _enso_task_events WHERE task_id=? AND kind='moved' "
                    "AND to_stage='blocked' ORDER BY id DESC LIMIT 1", (task["id"],)
                ).fetchone()
                waiting += not row or json.loads(row[0] or "{}").get("block") != "failure"
    return sum(t["stage"] not in IDLE for t in tasks), waiting


def enso(*args):
    env = os.environ.copy()
    env.pop("ENSO_RUN_ID", None)
    cmd = [env["ENSO_BIN"], *args, "--workspace", env["ENSO_WORKSPACE"], "--json"]
    return json.loads(subprocess.check_output(cmd, env=env, text=True))


def repair():
    tasks = enso("task", "list", "--project", os.environ["ENSO_PROJECT"])
    active, _ = counts(tasks)
    # Leave room for new committed work when several slots are available.
    if active >= max(1, int(os.environ["WORKFLOW_WIP_LIMIT"]) - 1):
        return
    for task in tasks:
        if task["stage"] != "blocked" or task.get("claim_run_id"):
            continue
        ref = task["ref"]
        detail = enso("task", "show", ref)
        handoff = detail.get("handoff") or {}
        if detail["stage"] != "blocked" or handoff.get("actor") != "enso":
            continue
        reason = handoff.get("message", "")
        latest = next(iter(detail.get("workflow") or []), {})
        if (reason.startswith("Stage return limit exhausted") and latest.get("move") == "return"
                and latest.get("to_stage") == "build" and handoff.get("from_stage") in {"qa", "review"}):
            feedback = latest.get("message")
        elif reason.startswith("Required check ") and handoff.get("from_stage") == "build":
            feedback = "Inspect the failed check in enso workflow show, fix the cause, and rerun it."
        else:
            continue
        if not feedback:
            continue
        # Check the full task history: task show includes only a recent window of events.
        home = Path(os.environ.get("ENSO_HOME", Path.home() / ".enso"))
        with sqlite3.connect((home / "enso.db").as_uri() + "?mode=ro", uri=True) as con:
            used = con.execute(
                "SELECT 1 FROM _enso_task_events WHERE task_id=? AND kind='moved' "
                "AND message LIKE ? LIMIT 1", (task["id"], REPAIR + "%")
            ).fetchone()
        if used:
            continue
        try:
            enso("workflow", "retry", ref, "--message", "One automatic attempt to fix the reported defect.")
            enso("task", "resume", ref, "--message", REPAIR + feedback[:3000])
        except subprocess.CalledProcessError:
            # Enso rejects a concurrent claim, changed stage, or unsettled hook.
            print(f"Repair deferred for {ref}; checking the next task.", file=sys.stderr)
            continue
        return  # one technical repair per tick


if __name__ == "__main__":
    if sys.argv[1:] == ["counts"]:
        print(*counts(json.load(sys.stdin)))
    elif sys.argv[1:] == ["repair"]:
        repair()
    else:
        sys.exit("expected counts or repair")
