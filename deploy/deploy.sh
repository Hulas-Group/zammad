#!/usr/bin/env bash
# Copyright (C) 2012-2026 Zammad Foundation, https://zammad-foundation.org/

# Brings the helpdesk on this server to the latest state of the main branch.
set -euo pipefail

BRANCH=main
SETUP=deploy/customize.rb

say() { printf '\n== %s\n' "$*"; }
fail() {
  printf '\nFAILED: %s\n' "$*" >&2
  exit 1
}
k() { kubectl -n helpdesk "$@"; }
image() { k get deploy zammad -o jsonpath='{.spec.template.spec.containers[0].image}'; }

pull() {
  say "Reading $BRANCH"
  [ -z "$(git status --porcelain --untracked-files=no)" ] || fail "This folder has local changes. See: git status"
  git fetch --quiet origin "+refs/heads/$BRANCH:refs/remotes/origin/$BRANCH"
  if git show-ref --verify --quiet "refs/heads/$BRANCH"; then
    git switch --quiet "$BRANCH"
    git merge --quiet --ff-only "origin/$BRANCH"
  else
    git switch --quiet --no-track -c "$BRANCH" "origin/$BRANCH"
  fi
  git log -1 --format='%h %s'
}

backup() {
  local job
  job="before-deploy-$(date +%Y%m%d-%H%M%S)"
  say "Backing up"
  k create job --from=cronjob/backup "$job"
  k wait --for=condition=complete "job/$job" --timeout=30m || fail "No backup, so nothing was changed. See: kubectl -n helpdesk logs job/$job"
}

rollout() {
  k rollout status deploy/zammad --timeout=15m
}

apply() {
  local before=$1
  say "Applying"
  kubectl apply -k deploy/k8s
  if rollout; then return; fi

  k get pods
  # Going back to an older Zammad version could break a database that was already upgraded.
  if [ -n "$before" ] && [ "$before" = "$(image)" ]; then
    k rollout undo deploy/zammad
    rollout || true
    fail "Zammad did not start, so the previous setup was put back."
  fi
  fail "Zammad did not start. See: kubectl -n helpdesk logs deploy/zammad --all-containers --tail 50"
}

# Running the setup again resets changes made in Zammad's settings, so it runs only when the file changed.
customize() {
  local hash
  hash=$(sha256sum "$SETUP" | cut -c1-16)
  if [ "$(k get deploy zammad -o jsonpath='{.metadata.annotations.hulas-setup}')" = "$hash" ]; then return; fi

  say "Setting up the form, lists and buttons"
  k exec -i deploy/zammad -c rails -- bundle exec rails r - < "$SETUP" || fail "The setup stopped with an error."
  k annotate deploy zammad "hulas-setup=$hash" --overwrite
  k rollout restart deploy/zammad
  rollout
}

check() {
  say "Checking the site"
  k exec deploy/zammad -c rails -- curl -fsS -o /dev/null http://127.0.0.1:8080/ || fail "Zammad runs, but the site does not answer."
  echo "Done: https://helpdesk.hulasgroup.com"
}

main() {
  cd "$(dirname "${BASH_SOURCE[0]}")/.."
  command -v kubectl > /dev/null || fail "kubectl was not found."

  if [ "${1:-}" != --pulled ]; then
    exec 9> /tmp/hulas-helpdesk-deploy.lock
    flock -n 9 || fail "Another deploy is running."
    pull
    # Start again, so the version of this script from main does the work.
    exec bash deploy/deploy.sh --pulled
  fi

  local before=""
  k get secret helpdesk-secrets helpdesk-tls > /dev/null || fail "First follow the install steps in deploy/README.md."
  if k get deploy zammad > /dev/null 2>&1; then
    before=$(image)
    backup
  fi
  apply "$before"
  customize
  check
}

main "$@"
exit
