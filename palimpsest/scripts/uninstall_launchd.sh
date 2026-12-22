#!/usr/bin/env bash
set -euo pipefail

for label in \
  io.palimpsest.daily-worker \
  io.palimpsest.frontend \
  io.palimpsest.backend \
  io.palimpsest.postgres
do
  launchctl bootout "gui/$UID/$label" >/dev/null 2>&1 || true
  rm -f "$HOME/Library/LaunchAgents/$label.plist"
done
echo "palimpsest_launchd_uninstalled"
