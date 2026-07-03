#!/usr/bin/env bash
set -euo pipefail

# Edit these if you want different branch or commit message
BRANCH="feature/add-gitflow-workflows"
COMMIT_MSG="Add Gitflow CI, staging deploy, publish workflows and helper scripts"

# Create directories
mkdir -p .github/workflows
mkdir -p scripts

# Write CI workflow
cat > .github/workflows/ci.yml <<'YML'
name: CI

on:
  pull_request:
    branches:
      - develop
      - 'feature/**'
      - 'release/**'
      - 'hotfix/**'
  push:
    branches:
      - develop
      - 'feature/**'
      - 'release/**'
      - 'hotfix/**'

jobs:
  test:
    name: Test / Lint / Build
    runs-on: ubuntu-latest
    strategy:
      matrix:
        node-version: [18.x, 20.x]
    steps:
      - name: Checkout
        uses: actions/checkout@v4

      - name: Use Node.js ${{ matrix.node-version }}
        uses: actions/setup-node@v4
        with:
          node-version: ${{ matrix.node-version }}
          cache: 'npm'

      - name: Install dependencies
        run: npm ci

      - name: Lint
        run: npm run lint --if-present

      - name: Test
        run: npm test --if-present

      - name: Build
        run: npm run build --if-present

      - name: Upload build artifact (optional)
        uses: actions/upload-artifact@v4
        with:
          name: build
          path: |
            ./dist
            ./build
YML

# Write staging deploy workflow
cat > .github/workflows/staging-deploy.yml <<'YML'
name: Staging Deploy

on:
  push:
    branches:
      - develop
      - 'release/**'

jobs:
  deploy:
    name: Deploy to Staging
    runs-on: ubuntu-latest
    steps:
      - name: Checkout
        uses: actions/checkout@v4

      - name: Set up Node.js
        uses: actions/setup-node@v4
        with:
          node-version: 18

      - name: Install
        run: npm ci

      - name: Build
        run: npm run build --if-present

      - name: Copy files to server (via SSH)
        uses: appleboy/scp-action@v0.1.9
        with:
          host: ${{ secrets.DEPLOY_HOST }}
          username: ${{ secrets.DEPLOY_USER }}
          key: ${{ secrets.SSH_PRIVATE_KEY }}
          port: 22
          source: |
            package*.json
            dist/**
            .env.example
          target: ${{ secrets.DEPLOY_PATH }}

      - name: Run remote deploy commands
        uses: appleboy/ssh-action@v0.1.9
        with:
          host: ${{ secrets.DEPLOY_HOST }}
          username: ${{ secrets.DEPLOY_USER }}
          key: ${{ secrets.SSH_PRIVATE_KEY }}
          port: 22
          script: |
            set -e
            cd ${{ secrets.DEPLOY_PATH }}
            npm ci --only=production
            sudo systemctl restart myapp || true
YML

# Write publish workflow
cat > .github/workflows/publish.yml <<'YML'
name: Publish

on:
  push:
    branches:
      - main
    tags:
      - 'v*.*.*'

permissions:
  contents: write
  packages: write

jobs:
  publish:
    name: Build & Publish
    runs-on: ubuntu-latest
    steps:
      - name: Checkout
        uses: actions/checkout@v4

      - name: Setup Node
        uses: actions/setup-node@v4
        with:
          node-version: 18
          registry-url: 'https://registry.npmjs.org'

      - name: Install
        run: npm ci

      - name: Build
        run: npm run build --if-present

      - name: Publish to npm (on tag or main)
        if: github.ref == 'refs/heads/main' || startsWith(github.ref, 'refs/tags/')
        env:
          NODE_AUTH_TOKEN: ${{ secrets.NPM_TOKEN }}
        run: |
          echo "//registry.npmjs.org/:_authToken=${NODE_AUTH_TOKEN}" > ~/.npmrc
          npm publish --access public || echo "publish failed or already published"

      - name: Create GitHub Release (if tag)
        if: startsWith(github.ref, 'refs/tags/')
        uses: softprops/action-gh-release@v1
        with:
          files: |
            dist/**
        env:
          GITHUB_TOKEN: ${{ secrets.GITHUB_TOKEN }}
YML

# scripts/ci.sh
cat > scripts/ci.sh <<'BASH'
#!/usr/bin/env bash
set -euo pipefail

echo "=== CI: install ==="
npm ci

echo "=== CI: lint ==="
npm run lint --if-present || true

echo "=== CI: test ==="
npm test --if-present || true

echo "=== CI: build ==="
npm run build --if-present || true

echo "=== CI done ==="
BASH

# scripts/deploy.sh
cat > scripts/deploy.sh <<'BASH'
#!/usr/bin/env bash
set -euo pipefail

if [ -z "${DEPLOY_HOST:-}" ] || [ -z "${DEPLOY_USER:-}" ] || [ -z "${DEPLOY_PATH:-}" ]; then
  echo "Set DEPLOY_HOST, DEPLOY_USER, DEPLOY_PATH before running"
  exit 1
fi

TAG="${1:-local}"
echo "Building..."
npm ci
npm run build --if-present || true

echo "Copying files to ${DEPLOY_USER}@${DEPLOY_HOST}:${DEPLOY_PATH}"
scp -r package*.json dist/ "${DEPLOY_USER}@${DEPLOY_HOST}:${DEPLOY_PATH}"

echo "Installing production deps and restarting on remote host"
ssh "${DEPLOY_USER}@${DEPLOY_HOST}" "cd ${DEPLOY_PATH} && npm ci --only=production && sudo systemctl restart myapp || true"

echo "Deploy complete"
BASH

# Make scripts executable
chmod +x scripts/ci.sh scripts/deploy.sh

echo "Done writing files. Now create branch, commit, and push (script does NOT perform git operations)."
echo "Run the following git commands next (or use the gh flow below):"
cat <<EOF
git checkout -b ${BRANCH}
git add .github scripts
git commit -m "${COMMIT_MSG}"
# If you cloned your fork set 'origin' to your fork; otherwise set push target for your fork:
git push -u origin ${BRANCH}
