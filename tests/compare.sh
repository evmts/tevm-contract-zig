#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
sha=371087904845352fe578cee068d1a767676a5522
work=$(mktemp -d .ref.XXXXXXXX)
trap 'rm -rf -- "$work"' EXIT
while read -r checksum file; do
  prefix=src/
  if [[ $file = package.json ]]; then prefix=""; fi
  mkdir -p "$work/$(dirname "$file")"
  curl --fail --silent --show-error --retry 2 --max-time 60 \
    "https://raw.githubusercontent.com/evmts/tevm/$sha/packages/contract/${prefix}$file" \
    -o "$work/$file"
done < workspace.sha256
(cd "$work" && sha256sum -c ../workspace.sha256)
node compare.mjs "./$work/createContract.js"
