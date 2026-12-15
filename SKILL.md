# SKILL: git-push-scan

Instructions for any AI agent (or human) operating this kit. The kit is
product-agnostic: follow the steps with whatever shell/agent tooling you
have.

## Purpose

Prevent two classes of accidents in day-to-day development:

1. **Secret leakage** - API keys, tokens, and private keys getting
   committed and pushed (Gitleaks, run *before* the push).
2. **Known-vulnerable dependencies and IaC misconfigurations** shipping
   unnoticed (Trivy filesystem scan, severity HIGH/CRITICAL as the gate).

The kit does not modify the tools; it pins their versions, verifies
their checksums, and ships tuned configuration plus thin wrappers.

## Setup (once per machine)

1. Run `./install.sh`. It downloads Gitleaks v8.30.1 and Trivy v0.77.0
   from the official GitHub Releases and verifies sha256 against the
   official checksums before placing them in `./bin/`.
   - Supported: Linux x86_64/arm64, macOS x86_64/arm64. On other
     platforms it stops with a reason; do not work around it by fetching
     unverified binaries from elsewhere.
2. Set `GIT_PUSH_SCAN_HOME` to the kit directory if you call the scripts from
   elsewhere (the pre-push hook sample needs it).
3. For Trivy, do one DB refresh run first (see below). The vulnerability
   DB is about 1.9 GB; normal runs must not re-download it.

## Running the scans

### Secret scan (before every push)

```sh
scripts/scan-before-push.sh <repo-or-dir> [report.json]
```

- Git repositories are scanned over their full history; plain
  directories are scanned as files.
- Exit code: `0` = no leaks, `1` = leaks found (or an error - read the
  output to tell which).
- The wrapper always passes `--redact`. Reports therefore contain rule
  IDs, file paths, line numbers, and fingerprints, but **never the
  secret values**.

### Vulnerability / misconfig scan

```sh
scripts/run-trivy.sh <target-dir> [output.json]              # normal run
scripts/run-trivy.sh --update-db <target-dir> [output.json]  # weekly DB refresh
```

- Exit code: `0` = no HIGH/CRITICAL findings, `1` = findings (or an
  error). The exit-code comes from `config/trivy.yaml`; raw Trivy
  without it exits 0 even when it finds vulnerabilities.
- Normal runs use the cached DB (`db.skip-update: true`). Only the
  periodic `--update-db` run may download. If a DB update fails, normal
  runs still work with the old DB; note the staleness when reporting.

## Reading the results

- **Gitleaks JSON report**: one object per finding with `RuleID`,
  `File`, `StartLine`, `Fingerprint`, `Entropy`. With `--redact`,
  `Match`/`Secret` are `REDACTED`. Use the fingerprint to reference a
  finding - never reconstruct or guess the value.
- **Trivy JSON report**: `Results[]` grouped by target file, each with
  `Vulnerabilities[]` (CVE ID, severity, installed/fixed versions) and
  `Misconfigurations[]` (check ID such as `DS-0002`, severity).
- A clean run is a report of `[]` / empty results plus exit code 0.
  Report both the exit code and the finding counts, by severity.

## Handling false positives (and accepted findings)

Never silence a finding by deleting the rule or widening the config.
Use the narrow, documented mechanisms:

- **Gitleaks**: add an entry to `.gitleaksignore` (per-fingerprint) or a
  scoped allowlist in the config, only after confirming the finding is
  not a real secret. Record *why* next to the entry.
  - Warning: an empty `[allowlist]` section makes Gitleaks fail to load
    the config (verified). Only add the section when it has entries.
- **Trivy**: prefer `scan.skip-dirs` in `config/trivy.yaml` when the
  finding lives in a vendored/generated tree (`.venv`, `node_modules`).
  Otherwise copy `config/trivyignore.example` to `.trivyignore` in the
  scanned project and add the single CVE/check ID with a **mandatory
  reason comment and review date**. No blanket, permanent ignores.
  - Note: plain `.trivyignore` entries do not suppress misconfig
    findings in v0.77; that is what skip-dirs is for.
- After any such change, re-run the scan and confirm (a) the false
  positive is gone and (b) known-positive samples are still detected.

## Hard rules

- **Never** print, copy, or send a secret value into a report, log,
  chat, commit, or issue. If a scan ran without `--redact` by mistake,
  treat the report as sensitive material: do not quote it, delete it,
  and re-run with `--redact`.
- **Never** run the secret scan without `--redact` (the wrappers already
  enforce it; keep it that way when calling the tools directly).
- Do not commit `bin/`, the Trivy DB cache, or scan reports.
- Do not "fix" a failing scan by lowering severities, removing
  scanners, or adding ignores without a recorded reason and review
  date.
- Key formats change: rules in `config/gitleaks.toml` marked
  "provisional" (e.g. Modal) are best-effort. A clean scan is evidence,
  not a guarantee - say so when reporting.

## Known gotchas (all verified by measurement)

- Trivy config files use grouped keys (`scan.scanners`, `db.skip-update`).
  Flat top-level keys are silently ignored - no error, wrong behavior.
- Trivy exits 0 by default even with findings; `exit-code: 1` in the
  config is what makes CI/hooks actually gate.
- Trivy's config file does not expand environment variables in
  `cache.dir`; the wrapper passes `--cache-dir` instead.
- Trivy's default `fs` scan does not include Dockerfile misconfig checks
  unless the `misconfig` scanner is enabled (it is, in this kit's
  config).
- Gitleaks default rules are format-strict: a key that deviates from the
  documented format of its provider may not be detected. The custom
  rules in this kit cover several formats the defaults miss (OpenRouter,
  Tailscale, Google OAuth client secrets, Vercel, Modal provisional,
  Notion legacy), but coverage is not complete.
