#!/usr/bin/env bash
# git-push-scan: pre-push secret scan wrapper for Gitleaks.
#
# Usage:
#   scripts/scan-before-push.sh <repo-or-dir> [report.json]
#   GITLEAKS_BASELINE=baseline.json scripts/scan-before-push.sh <repo-or-dir>
#
# Environment:
#   GIT_PUSH_SCAN_HOME   Kit root (default: the parent directory of this script)
#   GITLEAKS_BIN    Path to the gitleaks binary (default: $GIT_PUSH_SCAN_HOME/bin/gitleaks,
#                   falling back to `gitleaks` on PATH)
#   GITLEAKS_BASELINE  Optional baseline report; only findings not in the
#                   baseline are reported.
#
# Behavior:
# - Always --redact: reports must never contain secret values. (Verified:
#   without --redact, every finding's value is written to the report in
#   plain text - the report itself becomes a collection of secrets.)
# - Uses the kit config (config/gitleaks.toml: upstream defaults extended
#   with extra rules for key types the defaults do not cover).
# - Git repositories are scanned with `gitleaks git` (full history),
#   anything else with `gitleaks dir`.
# - Exit code propagates: 0 = no leaks, 1 = leaks found or error.
set -u
KIT_ROOT="${GIT_PUSH_SCAN_HOME:-$(cd "$(dirname "$0")/.." && pwd)}"
if [ -n "${GITLEAKS_BIN:-}" ]; then
  GITLEAKS="$GITLEAKS_BIN"
elif [ -x "$KIT_ROOT/bin/gitleaks" ]; then
  GITLEAKS="$KIT_ROOT/bin/gitleaks"
else
  GITLEAKS="gitleaks"
fi
CONFIG="$KIT_ROOT/config/gitleaks.toml"
TARGET="${1:?usage: scan-before-push.sh <repo-or-dir> [report.json]}"
REPORT="${2:-gitleaks-report.json}"
ARGS=(--redact --config "$CONFIG" --report-format json --report-path "$REPORT")
if [ -n "${GITLEAKS_BASELINE:-}" ]; then ARGS+=(--baseline-path "$GITLEAKS_BASELINE"); fi
if git -C "$TARGET" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  "$GITLEAKS" git "${ARGS[@]}" "$TARGET"
else
  "$GITLEAKS" dir "${ARGS[@]}" "$TARGET"
fi
exit $?
