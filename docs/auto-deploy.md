# Automatic deploys (pull-based)

CI checks every push (see `.github/workflows/ci.yml`). This page covers the other half: getting a good commit onto the server without anyone typing `deploy.sh`.

## How it works

```
git push  ->  GitHub Actions CI (lint, tests, Docker build)
                       |
          main has a new green commit
                       |
EC2 timer (every 5 min) -> checks GitHub -> runs deploy.sh -> health check
```

- A systemd timer on the EC2 server runs `deploy/auto-deploy.sh` every 5 minutes.
- The script fetches `main` and compares it with what is running. If nothing is new, it exits.
- If there is a new commit, it asks GitHub whether CI passed for that exact commit. It deploys only if every check is green. Pending or failed CI means no deploy.
- If the commit changes `backend/`, `frontend/` or `deploy.sh`, it runs `deploy.sh` and then calls `/api/health`. If only docs changed, it updates the files and leaves the container alone.

## Why pull instead of push

A push-style pipeline (GitHub connects to AWS) needs either long-lived AWS access keys stored in GitHub, or an OIDC role. My account is on the AWS Free plan and I could not create the OIDC identity provider, and I did not want to store access keys in GitHub. With the pull style:

- GitHub never connects to the server, and nothing is opened in the security groups.
- No AWS credentials are stored in GitHub.
- The server only needs to reach GitHub over HTTPS, which it already does for `git pull`.

## Files

| File | Purpose |
|---|---|
| `deploy/auto-deploy.sh` | The check-and-deploy logic |
| `deploy/credit-book-deploy.service` | systemd unit that runs the script once, as `ssm-user` |
| `deploy/credit-book-deploy.timer` | Runs the service 2 minutes after boot, then 5 minutes after each run |

## Install on the server

```bash
cd ~/credit-book && git pull
sudo cp deploy/credit-book-deploy.service deploy/credit-book-deploy.timer /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now credit-book-deploy.timer
systemctl list-timers credit-book-deploy.timer
```

## Watch it

```bash
journalctl -u credit-book-deploy.service -n 30 --no-pager
```

To stop automatic deploys: `sudo systemctl disable --now credit-book-deploy.timer`.

## Limits I know about

| Limit | Why it matters | Next step |
|---|---|---|
| Up to 5 minutes between a green build and the deploy | Not instant | Shorter interval, or push-based deploys once OIDC is available |
| Only runs while the EC2 instance is running | A stopped server deploys when it next starts | None needed |
| No automatic rollback | A bad deploy that passes CI stays live until fixed | Keep the previous image tagged and roll back on a failed health check |
| Anyone who can push to `main` controls the server | The GitHub account is the trust boundary | GitHub two-step verification and branch protection |
| Unauthenticated GitHub API (60 requests per hour) | Enough for a check only when a new commit appears | Not an issue at this size |
| Tests do not touch the database | CI cannot catch a broken SQL query | Add integration tests against a local MySQL container |
