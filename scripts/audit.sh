#!/usr/bin/env bash
# Looks for secrets in the git history, and for mistakes in the scripts and workflows.
# Needs mise.
set -euo pipefail
cd "$(dirname "$0")/.."

mise exec -- gitleaks git --no-banner --redact --log-level warn .
mise exec -- shellcheck scripts/check scripts/*.sh .github/release-notes.sh .githooks/*
mise exec -- actionlint
mise exec -- zizmor --quiet --offline --persona pedantic .github
echo "ok: audit"
