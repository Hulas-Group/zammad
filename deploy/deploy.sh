#!/usr/bin/env bash
# Copyright (C) 2012-2026 Zammad Foundation, https://zammad-foundation.org/

# Brings the helpdesk on this server to the latest state of the main branch.
set -euo pipefail

BRANCH=main
SETUP=deploy/customize.rb
HELP=deploy/help_pages.rb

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

# Waits until the new pod serves visitors and the old one is gone.
rollout() {
  k rollout status deploy/zammad --timeout=15m || return 1
  for _ in $(seq 1 60); do
    [ -n "$(k get pods -l app=zammad -o jsonpath='{.items[*].metadata.deletionTimestamp}')" ] || return 0
    sleep 2
  done
  return 1
}

# A new Zammad version changes the database, and the old version cannot work with that.
# So this is the one case where the site stops. The download happens before.
stop_for_update() {
  local new=$1
  say "New Zammad version: downloading $new"
  k delete pod download --ignore-not-found
  k run download --image="$new" --restart=Never --command -- true
  k wait --for=jsonpath='{.status.phase}'=Succeeded pod/download --timeout=15m || fail "The download failed, so nothing was changed."
  k delete pod download

  say "Stopping Zammad for the update"
  k scale deploy/zammad --replicas=0
  if k get deploy worker > /dev/null 2>&1; then k scale deploy/worker --replicas=0; fi
  k wait --for=delete pod -l 'app in (zammad, worker)' --timeout=3m
}

# Starts what an update stopped.
start() {
  if [ "$(k get deploy "$1" -o jsonpath='{.spec.replicas}')" = 0 ]; then k scale "deploy/$1" --replicas=1; fi
}

apply() {
  local before=$1 new
  # The server checks everything first, so a mistake in the files changes nothing.
  if [ -n "$before" ]; then
    kubectl apply -k deploy/k8s --dry-run=server > /dev/null || fail "The cluster does not accept the new files, so nothing was changed."
  fi
  new=$(kubectl kustomize deploy/k8s | awk '$1 == "image:" && $2 ~ /zammad/ && !v { v = $2 } END { print v }')
  [ -n "$new" ] || fail "No Zammad version found in deploy/k8s."
  if [ -n "$before" ] && [ "$before" != "$new" ]; then stop_for_update "$new"; fi

  say "Applying"
  # The website first: before the worker had its own pod, the website's old pod did that work too.
  kubectl apply -k deploy/k8s -l 'part!=worker'
  start zammad
  if rollout; then
    kubectl apply -k deploy/k8s -l part=worker
    start worker
    k rollout status deploy/worker --timeout=10m || fail "The site works, but emails do not. See: kubectl -n helpdesk logs deploy/worker"
    return
  fi

  k get pods
  # Going back to an older Zammad version could break a database that was already upgraded.
  if [ -n "$before" ] && [ "$before" = "$(image)" ]; then
    k rollout undo deploy/zammad
    rollout || true
    fail "The new setup did not start. The previous one is still running."
  fi
  fail "Zammad did not start. See: kubectl -n helpdesk logs deploy/zammad --all-containers --tail 50"
}

# Only adds what is new and never changes existing settings. New form fields need the restart.
customize() {
  local hash
  hash=$(sha256sum "$SETUP" | cut -c1-16)
  if [ "$(k get deploy zammad -o jsonpath='{.metadata.annotations.hulas-setup}')" = "$hash" ]; then return; fi

  say "Setting up the form, lists and buttons"
  k exec -i deploy/zammad -c rails -- bundle exec rails r - < "$SETUP" || fail "The setup stopped with an error."
  k annotate deploy zammad "hulas-setup=$hash" --overwrite
  k rollout restart deploy/zammad deploy/worker
  rollout || fail "Zammad did not restart. The previous pod is still running."
  k rollout status deploy/worker --timeout=10m
  # Asks people who have Zammad open to load the new form.
  k exec deploy/zammad -c rails -- bundle exec rails r 'AppVersion.trigger_browser_reload(AppVersion::MSG_CONFIG_CHANGED)'
}

# Only adds pages that are missing, so nothing has to restart.
help_pages() {
  local hash
  hash=$(sha256sum "$HELP" | cut -c1-16)
  if [ "$(k get deploy zammad -o jsonpath='{.metadata.annotations.hulas-help}')" = "$hash" ]; then return; fi

  say "Adding help pages"
  k exec -i deploy/zammad -c rails -- bundle exec rails r - < "$HELP" || fail "The site works, but the help pages were not added."
  k annotate deploy zammad "hulas-help=$hash" --overwrite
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
  help_pages
  check
}

main "$@"
exit
