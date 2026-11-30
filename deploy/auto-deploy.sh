#!/bin/bash
# Pull-based deploy for the Credit Book server.
#
# A systemd timer runs this every 5 minutes. It redeploys only when the main
# branch on GitHub has a new commit AND that commit passed the CI workflow.
# The server pulls; GitHub never connects in, and no AWS keys are stored anywhere.
#
# Everything is inside main() so bash reads the whole file before git can change it.
set -euo pipefail

REPO_DIR="/home/ssm-user/credit-book"
API="https://api.github.com/repos/MirMohammadHashim/credit-book"

# Prints "success", "failed" or "pending" for the CI checks of one commit.
ci_status() {
  curl -fsS --max-time 20 "$API/commits/$1/check-runs" | python3 -c '
import json, sys
runs = json.load(sys.stdin)["check_runs"]
if not runs or any(r["status"] != "completed" for r in runs):
    print("pending")
elif all(r["conclusion"] == "success" for r in runs):
    print("success")
else:
    print("failed")
'
}

health_check() {
  for _ in $(seq 1 15); do
    if curl -fsS --max-time 5 http://localhost/api/health >/dev/null; then
      echo "Health check passed."
      return 0
    fi
    sleep 2
  done
  echo "Health check FAILED after deploy." >&2
  return 1
}

main() {
  cd "$REPO_DIR"
  git fetch --quiet origin main

  local local_sha remote_sha status
  local_sha=$(git rev-parse HEAD)
  remote_sha=$(git rev-parse origin/main)

  if [ "$local_sha" = "$remote_sha" ]; then
    exit 0
  fi

  status=$(ci_status "$remote_sha" || echo "unknown")
  if [ "$status" != "success" ]; then
    echo "Commit ${remote_sha:0:7}: CI status is $status, not deploying."
    exit 0
  fi

  if git diff --name-only "$local_sha" "$remote_sha" | grep -qE '^(backend/|frontend/|deploy\.sh$)'; then
    echo "Commit ${remote_sha:0:7} passed CI and changes the app. Deploying."
    bash deploy.sh
    health_check
  else
    echo "Commit ${remote_sha:0:7} passed CI and only changes docs or config. Updating files, no redeploy."
    git merge --ff-only --quiet origin/main
  fi
}

main
exit $?
