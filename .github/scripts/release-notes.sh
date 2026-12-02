#!/usr/bin/env bash
# Usage: release-notes.sh <version>   (e.g. 0.1.0, run from the repo root)
# Prints the GitHub release notes for v<version>: the "### v<version>" section
# from README.md, then the same section from README.zh-TW.md. Fails if either
# README has no notes for that version, so a release cannot go out without
# notes in both languages.
set -euo pipefail
version=${1:?usage: release-notes.sh <version>}

section() {
  # From the "### v<version>" heading (exact version, then a space or the end
  # of the line) up to the next heading or the hidden template comment.
  awk -v h="### v$version" '
    found && (/^##/ || /^<!--/) { exit }
    $0 == h || index($0, h " ") == 1 { found = 1 }
    found { print }
  ' "$1"
}

en=$(section README.md)
zh=$(section README.zh-TW.md)
[ -n "$en" ] || { echo "README.md has no '### v$version' release notes" >&2; exit 1; }
[ -n "$zh" ] || { echo "README.zh-TW.md has no '### v$version' release notes" >&2; exit 1; }

printf '%s\n\n---\n\n%s\n\n---\n\n' "$en" "$zh"
echo "Packages are unsigned; see [Install](https://github.com/jeff1121/IpCamViewer#install) ([安裝](https://github.com/jeff1121/IpCamViewer/blob/main/README.zh-TW.md#安裝)). \`SHA256SUMS.txt\` lists the checksums of the packages."
