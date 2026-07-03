# Git Command Reference — Full Branch/PR/Tag Flow

## 0. One-time repo setup

```bash
git clone https://github.com/your-org/your-repo.git
cd your-repo

# Create the long-lived branches (if they don't exist yet)
git checkout -b develop main
git push -u origin develop

git checkout -b staging develop
git push -u origin staging

# main already exists by default (production)
```

Then in GitHub: Settings → Branches → add protection rules for `main`, `staging`, `develop`
(require PR, required status checks, required reviewers — see table from earlier).

Also: Settings → Environments → create `dev`, `staging`, `production` and add secrets
(`DEV_HOST`, `STAGING_HOST`, `PROD_HOST`, SSH keys, API URLs, etc.) and required
reviewers on `production`.

---

## 1. Feature branch flow (developer's day-to-day)

```bash
# Always branch off the latest develop
git checkout develop
git pull origin develop
git checkout -b feature/JIRA-123-login-page

# Work, commit
git add .
git commit -m "feat: add login page UI"
git push -u origin feature/JIRA-123-login-page
```

→ Push triggers `ci.yml` (lint, test, build).

```bash
# Open PR: feature/JIRA-123-login-page -> develop
gh pr create --base develop --head feature/JIRA-123-login-page \
  --title "feat: login page" --body "Implements login UI per JIRA-123"
```

After review + CI passes, merge via GitHub UI or:

```bash
gh pr merge --squash --delete-branch
```

→ Merge triggers `deploy-dev.yml` → auto-deploys `develop` to Dev server.

---

## 2. Promote develop → staging

```bash
git checkout staging
git pull origin staging

gh pr create --base staging --head develop \
  --title "chore: promote develop to staging" \
  --body "Weekly staging promotion - includes JIRA-123, JIRA-124"
```

Review + merge:

```bash
gh pr merge --merge   # use a real merge commit here, not squash, to preserve history
```

→ Triggers `deploy-staging.yml`: full test suite (unit + integration + e2e) then deploy to Staging server.

QA/stakeholders test on staging. If bugs found, fix on `feature/*` branches off `develop`, repeat step 1, then re-promote.

---

## 3. Promote staging → main (Production release)

```bash
git checkout main
git pull origin main

gh pr create --base main --head staging \
  --title "release: v1.4.0" \
  --body "Release notes: ..."

gh pr merge --merge
```

Now tag the release on `main` (this is what actually triggers prod deploy):

```bash
git checkout main
git pull origin main

git tag -a v1.4.0 -m "Release v1.4.0"
git push origin v1.4.0
```

→ Tag push triggers `deploy-prod.yml`: tests → build → **manual approval gate**
(GitHub Environment reviewer must approve in the Actions tab) → deploys to Production.

```bash
# To list tags / check current production version
git tag --sort=-creatordate | head -5
```

---

## 4. Hotfix flow (urgent prod bug, can't wait for full pipeline)

```bash
git checkout main
git pull origin main
git checkout -b hotfix/JIRA-999-payment-crash

# Fix it
git add .
git commit -m "fix: prevent crash on null payment token"
git push -u origin hotfix/JIRA-999-payment-crash

gh pr create --base main --head hotfix/JIRA-999-payment-crash \
  --title "hotfix: payment crash" --body "Fixes JIRA-999"

gh pr merge --merge
```

→ Merge into `main` triggers `hotfix.yml`: runs tests, auto-bumps patch version,
creates tag (e.g. `v1.4.1`), pushes tag → which triggers `deploy-prod.yml`.

**Back-merge the hotfix into staging and develop so they don't drift:**

```bash
git checkout staging
git pull origin staging
git merge main
git push origin staging

git checkout develop
git pull origin develop
git merge main
git push origin develop
```

(Or open PRs `main -> staging` and `main -> develop` instead of merging locally,
if you want CI/review on the back-merge too.)

---

## 5. Useful day-to-day commands

```bash
# See which branch you're on and sync state
git status
git fetch --all --prune

# Update your feature branch with latest develop (avoid conflicts at PR time)
git checkout feature/JIRA-123-login-page
git fetch origin
git rebase origin/develop
git push --force-with-lease

# Delete a merged local + remote branch
git branch -d feature/JIRA-123-login-page
git push origin --delete feature/JIRA-123-login-page

# Check what's different between staging and main (what will go to prod)
git log main..staging --oneline

# Check what's different between develop and staging (what's pending promotion)
git log staging..develop --oneline

# Rollback production: re-deploy a previous tag
git checkout v1.3.0
git tag -a v1.4.1-rollback -m "Rollback to v1.3.0 content"
git push origin v1.4.1-rollback
# (tag push triggers deploy-prod.yml again with the older code)
```

---

## 6. Quick reference: what triggers what

| Git action | Workflow triggered | Result |
|---|---|---|
| `git push origin feature/*` | `ci.yml` | Lint, unit test, build only |
| Open PR into `develop` | `ci.yml` (on PR) | Required checks before merge allowed |
| Merge PR into `develop` | `deploy-dev.yml` | Auto-deploy to Dev server |
| Merge PR into `staging` | `deploy-staging.yml` | Full test suite + auto-deploy to Staging |
| Merge PR into `main` | `hotfix.yml` (if direct hotfix) | Tests + auto-tag |
| `git push origin v1.4.0` (tag) | `deploy-prod.yml` | Tests + build + **manual approval** + deploy to Production |
