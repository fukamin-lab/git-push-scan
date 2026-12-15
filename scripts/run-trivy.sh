#!/usr/bin/env bash
# git-push-scan: Trivy filesystem scan wrapper.
#
# Usage:
#   scripts/run-trivy.sh <target-dir> [output.json]            # normal run (cached DB)
#   scripts/run-trivy.sh --update-db <target-dir> [output.json] # run that also refreshes the DB
#
# Environment:
#   GIT_PUSH_SCAN_HOME    Kit root (default: the parent directory of this script)
#   TRIVY_BIN        Path to the trivy binary (default: $GIT_PUSH_SCAN_HOME/bin/trivy,
#                    falling back to `trivy` on PATH)
#   TRIVY_CACHE_DIR  DB cache directory (default: $GIT_PUSH_SCAN_HOME/.trivy-cache).
#                    The wrapper passes it via --cache-dir because the
#                    config file does not expand environment variables
#                    in cache.dir (verified with v0.77.0).
#
# Behavior:
# - Uses config/trivy.yaml (grouped config format; scanners vuln+misconfig,
#   severity HIGH,CRITICAL, exit-code 1, db.skip-update true).
# - Normal runs never download the vulnerability DB (~1.9 GB); run
#   --update-db periodically (e.g. weekly) to refresh it. If the weekly
#   update fails, normal runs keep working with the old DB - treat their
#   results as "based on a stale DB" and retry the update.
# - If the target has a .trivyignore file, it is applied. See
#   config/trivyignore.example for the required format (reason + review
#   date are mandatory).
# - Exit code propagates: 0 = no HIGH/CRITICAL findings, 1 = findings or error.
set -u
KIT_ROOT="${GIT_PUSH_SCAN_HOME:-$(cd "$(dirname "$0")/.." && pwd)}"
if [ -n "${TRIVY_BIN:-}" ]; then
  TRIVY="$TRIVY_BIN"
elif [ -x "$KIT_ROOT/bin/trivy" ]; then
  TRIVY="$KIT_ROOT/bin/trivy"
else
  TRIVY="trivy"
fi
CONFIG="$KIT_ROOT/config/trivy.yaml"
CACHE_DIR="${TRIVY_CACHE_DIR:-$KIT_ROOT/.trivy-cache}"
UPDATE_DB=0
if [ "${1:-}" = "--update-db" ]; then UPDATE_DB=1; shift; fi
TARGET="${1:?usage: run-trivy.sh [--update-db] <target-dir> [output.json]}"
OUT="${2:-trivy-report.json}"
ARGS=(fs --config "$CONFIG" --cache-dir "$CACHE_DIR" --output "$OUT")
if [ -f "$TARGET/.trivyignore" ]; then ARGS+=(--ignorefile "$TARGET/.trivyignore"); fi
if [ "$UPDATE_DB" = "1" ]; then ARGS+=(--skip-db-update=false); fi
"$TRIVY" "${ARGS[@]}" "$TARGET"
exit $?
