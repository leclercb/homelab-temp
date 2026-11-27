#!/usr/bin/env bash
# Runs the linters and a syntax check. Run it before every deploy.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

log()  { printf '\n\033[1;34m==>\033[0m %s\n' "$*"; }
fail() { printf '\033[1;31mxx\033[0m %s\n' "$*" >&2; exit 1; }
have() { command -v "$1" >/dev/null 2>&1; }

log "yamllint"
have yamllint || fail "yamllint not installed (pipx install yamllint)"
yamllint .

log "ansible-lint"
have ansible-lint || fail "ansible-lint not installed (pipx install ansible-lint)"
(cd ansible && ansible-lint)

log "ansible-playbook --syntax-check"
(cd ansible && ansible-playbook playbooks/server.yml --syntax-check)

log "All checks passed."
