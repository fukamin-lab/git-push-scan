#!/usr/bin/env bash
# git-push-scan installer.
#
# Downloads the pinned tool binaries from their official GitHub Releases,
# verifies them against the official checksums file (sha256), and puts
# them in ./bin/ next to this script.
#
#   Gitleaks v8.30.1  https://github.com/gitleaks/gitleaks
#   Trivy    v0.77.0  https://github.com/aquasecurity/trivy
#
# Supported: Linux x86_64 / arm64, macOS x86_64 / arm64.
# On anything else the script stops and says why.
# Idempotent: if ./bin already holds the pinned version, the download
# for that tool is skipped.
set -eu

GITLEAKS_VERSION="8.30.1"
TRIVY_VERSION="0.77.0"

KIT_ROOT="$(cd "$(dirname "$0")" && pwd)"
BIN_DIR="$KIT_ROOT/bin"
mkdir -p "$BIN_DIR"

fail() { echo "install.sh: $*" >&2; exit 1; }

# --- platform detection ---------------------------------------------------
OS="$(uname -s)"
ARCH="$(uname -m)"
case "$OS" in
  Linux)  os_gitleaks="linux";  os_trivy="Linux" ;;
  Darwin) os_gitleaks="darwin"; os_trivy="macOS" ;;
  *) fail "unsupported OS: $OS (supported: Linux, macOS)" ;;
esac
case "$ARCH" in
  x86_64|amd64) arch_gitleaks="x64";    arch_trivy="64bit" ;;
  arm64|aarch64) arch_gitleaks="arm64"; arch_trivy="ARM64" ;;
  *) fail "unsupported architecture: $ARCH (supported: x86_64, arm64)" ;;
esac

command -v curl >/dev/null 2>&1 || fail "curl is required but not found"
command -v tar  >/dev/null 2>&1 || fail "tar is required but not found"
if command -v sha256sum >/dev/null 2>&1; then
  SHA256="sha256sum"
elif command -v shasum >/dev/null 2>&1; then
  SHA256="shasum -a 256"
else
  fail "sha256sum or shasum is required but not found"
fi

# --- helpers ---------------------------------------------------------------
# install_tool <name> <version> <asset-file> <checksums-url> <tarball-url> <binary-name> <current-version>
install_tool() {
  name="$1"; version="$2"; asset="$3"; checksums_url="$4"; tarball_url="$5"; binary="$6"; current="$7"
  if [ "$current" = "$version" ]; then
    echo "$name $version already installed in $BIN_DIR - skipping"
    return 0
  fi
  tmp="$(mktemp -d)"
  trap 'rm -rf "$tmp"' EXIT INT TERM
  echo "Downloading $name $version ($asset) ..."
  curl -fsSL -o "$tmp/checksums.txt" "$checksums_url"
  curl -fsSL -o "$tmp/$asset" "$tarball_url"
  expected="$(awk -v a="$asset" '$2 == a {print $1}' "$tmp/checksums.txt")"
  [ -n "$expected" ] || fail "no checksum entry for $asset in the official checksums file"
  actual="$($SHA256 "$tmp/$asset" | awk '{print $1}')"
  [ "$actual" = "$expected" ] || fail "checksum mismatch for $asset (expected $expected, got $actual)"
  echo "Checksum OK ($actual)"
  tar -xzf "$tmp/$asset" -C "$tmp"
  [ -f "$tmp/$binary" ] || fail "binary '$binary' not found inside $asset"
  install -m 0755 "$tmp/$binary" "$BIN_DIR/$binary"
  rm -rf "$tmp"
  trap - EXIT INT TERM
  echo "$name installed: $BIN_DIR/$binary"
}

# --- gitleaks ---------------------------------------------------------------
current_gitleaks=""
if [ -x "$BIN_DIR/gitleaks" ]; then
  current_gitleaks="$("$BIN_DIR/gitleaks" version 2>/dev/null || true)"
fi
gl_asset="gitleaks_${GITLEAKS_VERSION}_${os_gitleaks}_${arch_gitleaks}.tar.gz"
gl_base="https://github.com/gitleaks/gitleaks/releases/download/v${GITLEAKS_VERSION}"
install_tool "gitleaks" "$GITLEAKS_VERSION" "$gl_asset" \
  "$gl_base/gitleaks_${GITLEAKS_VERSION}_checksums.txt" \
  "$gl_base/$gl_asset" "gitleaks" "$current_gitleaks"

# --- trivy -------------------------------------------------------------------
current_trivy=""
if [ -x "$BIN_DIR/trivy" ]; then
  current_trivy="$("$BIN_DIR/trivy" --version 2>/dev/null | awk -F': *' '/^Version:/ {print $2; exit}')"
fi
tv_asset="trivy_${TRIVY_VERSION}_${os_trivy}-${arch_trivy}.tar.gz"
tv_base="https://github.com/aquasecurity/trivy/releases/download/v${TRIVY_VERSION}"
install_tool "trivy" "$TRIVY_VERSION" "$tv_asset" \
  "$tv_base/trivy_${TRIVY_VERSION}_checksums.txt" \
  "$tv_base/$tv_asset" "trivy" "$current_trivy"

echo "Done. Binaries are in $BIN_DIR"
"$BIN_DIR/gitleaks" version
"$BIN_DIR/trivy" --version | head -n 1
