#!/usr/bin/env bash
# Switches the mail engine (the MiradorCore package) between its release and a local checkout.
#
#   scripts/local-core.sh on      build against ../core (the mirador-core repo, cloned next to this one)
#   scripts/local-core.sh off     back to the release in project.yml
#   scripts/local-core.sh status  which one Mirador.xcodeproj uses
#
# `on` writes project.local.yml (gitignored): it includes project.yml and replaces the
# MiradorCore package with the local path, then generates the project from it. project.yml
# is never touched. XcodeGen has no optional include, so while it is on, regenerate with
# `xcodegen --spec project.local.yml` (or run `on` again): a plain `xcodegen` goes back to
# the release.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LOCAL="$ROOT/project.local.yml"
CORE="$ROOT/../core"
PBXPROJ="$ROOT/Mirador.xcodeproj/project.pbxproj"
MARKER="# Written by scripts/local-core.sh"

ours() { [[ -f "$LOCAL" && "$(head -n 1 "$LOCAL")" == "$MARKER" ]]; }

case "${1:-}" in
  on)
    if [[ ! -f "$CORE/Package.swift" ]]; then
      echo "No mirador-core package at $CORE." >&2
      echo "Clone it first: git clone https://github.com/metalcated/mirador-core ../core" >&2
      exit 1
    fi
    if [[ -f "$LOCAL" ]] && ! ours; then
      echo "$LOCAL exists and was not written by this script; leaving it alone." >&2
      exit 1
    fi
    cat > "$LOCAL" <<EOF
$MARKER
# Builds MiradorCore from the local checkout in ../core instead of the release.
# Generate with: xcodegen --spec project.local.yml. Remove with scripts/local-core.sh off.
# This file is gitignored.
include:
  - project.yml
packages:
  MiradorCore:REPLACE:
    path: ../core
EOF
    (cd "$ROOT" && xcodegen --spec project.local.yml)
    echo "MiradorCore now builds from ../core."
    if [[ ! -d "$CORE/MiradorFFI.xcframework" ]]; then
      echo "No ../core/MiradorFFI.xcframework yet: run ../core/scripts/build-ios-core.sh first," >&2
      echo "and again after every change to the engine (without it, the package uses the release binary)." >&2
    else
      echo "Run ../core/scripts/build-ios-core.sh after every change to the engine."
    fi
    echo "While it is on, regenerate with: xcodegen --spec project.local.yml"
    ;;
  off)
    if [[ -f "$LOCAL" ]] && ! ours; then
      echo "$LOCAL was not written by this script; leaving it alone." >&2
      exit 1
    fi
    rm -f "$LOCAL"
    (cd "$ROOT" && xcodegen)
    echo "MiradorCore now comes from the release in project.yml."
    ;;
  status)
    if [[ ! -f "$PBXPROJ" ]]; then
      echo "No Mirador.xcodeproj yet: run xcodegen."
    elif awk '/XCLocalSwiftPackageReference/ { found = 1 } END { exit !found }' "$PBXPROJ"; then
      echo "Mirador.xcodeproj: local ../core"
    else
      echo "Mirador.xcodeproj: release $(sed -n 's/^ *exactVersion: *//p' "$ROOT/project.yml" | head -n 1) from github.com/metalcated/mirador-core"
    fi
    if ours; then
      echo "project.local.yml: present (regenerate with xcodegen --spec project.local.yml)"
    fi
    ;;
  *)
    echo "usage: $0 on|off|status" >&2
    exit 2
    ;;
esac
