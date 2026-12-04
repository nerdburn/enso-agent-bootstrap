#!/usr/bin/env bash
# Stage command (merge): merge the task's pull request once CI has passed on the version
# that was reviewed (and, on the full route, approved). Prints the stage result as JSON.
#
# The repository's CI decides: every check run and commit status on the PR head must have
# finished, none failed, and at least one check run exists. Waits up to WORKFLOW_CI_WAIT
# seconds for CI that is still running. The PR head must still be the commit publish
# pushed; anything else (someone pushed to the branch) blocks for a person.
set -euo pipefail
# shellcheck source=/dev/null
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/common.sh"
cd "${ENSO_TASK_DIR:?merge needs the task worktree}"

pr="$(state "$ENSO_TASK" pr)"; approved="$(state "$ENSO_TASK" head)"
[ -n "$pr" ] || result block "No pull request is recorded for $ENSO_TASK; publish has not run."
view() { gh pr view "$pr" -R "$WORKFLOW_REPO" --json "$1" --jq "$2"; }
check_base() {
  local base
  base="$(view baseRefName .baseRefName)"
  [ "$base" = "$WORKFLOW_BASE" ] || result block "$pr targets $base. Task merges must go into $WORKFLOW_BASE; check the base and review the resulting diff."
}
check_base
pr_state="$(view state .state)"
if [ "$pr_state" = MERGED ]; then
  merged="$(view mergeCommit .mergeCommit.oid)"
  [[ "$merged" =~ ^[0-9a-f]{40}$ ]] || result block "GitHub has not reported the merge commit for $pr."
  if [ "$(view headRefOid .headRefOid)" != "$approved" ]; then
    # A person integrated a newer head outside Enso. Require their receipt for this
    # exact merge before marking the task done on the strength of the earlier review.
    if ! "$ENSO_BIN" task show "$ENSO_TASK" --workspace "$ENSO_WORKSPACE" --json | python3 -c '
import json, sys
refs = json.load(sys.stdin)["refs"]
sys.exit(0 if {"kind": "commit", "value": sys.argv[1]} in refs else 1)
' "$merged"; then
      result block "$pr merged with a changed head. Verify the integration and record merge commit $merged on the task."
    fi
  fi
  "$ENSO_BIN" task ref "$ENSO_TASK" commit "$merged" --workspace "$ENSO_WORKSPACE" >/dev/null
  result advance "Verified $pr already merged into $WORKFLOW_BASE as ${merged:0:8}." "Merge commit: $merged"
fi
[ "$pr_state" = OPEN ] || result block "$pr is not open ($pr_state)."

candidate="$(git rev-parse HEAD)"
[ "$candidate" = "$approved" ] \
  || result block "The worktree is at ${candidate:0:8} but ${approved:0:8} was published; publish again before merging."
# Work that must never merge (a preview or workshop branch): the PM brief says "Do not
# merge". The approval stands; a person decides what happens to the pull request.
if stage_output "$ENSO_TASK" pm | grep -qi 'do not merge'; then
  result block "Operator: $pr is approved, but its brief says it must not merge, so I left it open. Merge or close it yourself, then finish the task (enso task drop, or resume it to merge after all)."
fi
remote_head="$(view headRefOid .headRefOid)"
[ "$remote_head" = "$approved" ] \
  || result block "$pr head is ${remote_head:0:8}, not the approved ${approved:0:8}: someone pushed to the branch. A person should look; the change needs review and approval again."

# CI on the approved head.
deadline=$(( SECONDS + WORKFLOW_CI_WAIT ))
while :; do
  ci="$(gh api "repos/$WORKFLOW_REPO/commits/$approved/check-runs?per_page=100" --jq '
    [.check_runs[] | {name, status, conclusion}]' )"
  statuses="$(gh api "repos/$WORKFLOW_REPO/commits/$approved/status" --jq '[.statuses[] | {context, state}]')"
  verdict="$(python3 - "$ci" "$statuses" <<'PY'
import json, sys
runs, statuses = json.loads(sys.argv[1]), json.loads(sys.argv[2])
failed = [r["name"] for r in runs if r["status"] == "completed" and r["conclusion"] not in ("success", "neutral", "skipped")]
failed += [s["context"] for s in statuses if s["state"] in ("failure", "error")]
pending = [r["name"] for r in runs if r["status"] != "completed"] + [s["context"] for s in statuses if s["state"] == "pending"]
if failed:
    print("failed " + ", ".join(sorted(set(failed))))
elif pending or not runs:
    print("pending " + (", ".join(sorted(set(pending))) or "no check runs yet"))
else:
    print("passed")
PY
)"
  case "$verdict" in
    passed) break ;;
    failed*) result return "CI failed on ${approved:0:8}: ${verdict#failed }. Fix it in Build; see $pr." ;;
    pending*) (( SECONDS < deadline )) || result block "CI still running on ${approved:0:8} after $(( WORKFLOW_CI_WAIT / 60 )) minutes (${verdict#pending }). Resume the task to wait again."
              sleep 30 ;;
  esac
done

check_conflicts() {
  local mergeable attempt
  for attempt in 1 2 3 4 5; do
    mergeable="$(view mergeable .mergeable)"
    case "$mergeable" in
      CONFLICTING) result return "$pr conflicts with $WORKFLOW_BASE. Resolve the conflicts in Build and submit the updated head for review." ;;
      UNKNOWN) [ "$attempt" = 5 ] || sleep 2 ;;
      *) break ;;
    esac
  done
}
check_conflicts

gh pr ready "$pr" -R "$WORKFLOW_REPO" >/dev/null 2>&1 || true
check_base
if ! detail="$(gh pr merge "$pr" -R "$WORKFLOW_REPO" --merge --match-head-commit "$approved" 2>&1)"; then
  check_conflicts
  result block "GitHub refused to merge $pr at ${approved:0:8}. $(gist "$detail")"
fi
merged="$(view mergeCommit .mergeCommit.oid)"
"$ENSO_BIN" task ref "$ENSO_TASK" commit "$merged" --workspace "$ENSO_WORKSPACE" >/dev/null 2>&1 || true
result advance "Merged $pr into $WORKFLOW_BASE as ${merged:0:8}." "Merged $pr
Merge commit: $merged
Approved head: $approved"
