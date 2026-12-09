#!/usr/bin/env bash
# Builds the npm packages for one release from its binaries: one package per
# platform in npm/platforms.json, @swaleio/cli, and swale. Packs them into the
# output directory and lists them in order.txt there in publish order, each
# after the ones it depends on, one line per package: name, version, tarball.
#
# A platform's package differs from the others only in its row of
# platforms.json. The launcher derives the same package and binary names from
# Node's platform, arch and C library, so a row that disagrees with it fails
# the install test on that platform.
#
# Usage: npm/build-packages.sh <version> <release-dir> <output-dir>
# <release-dir> holds the release's manifest.json and binaries, as
# scripts/fetch-release.sh leaves them.
set -euo pipefail

version=$1
release=$(cd "$2" && pwd)
mkdir -p "$3"
out=$(cd "$3" && pwd)
here=$(cd "$(dirname "$0")" && pwd)
platforms="$here/platforms.json"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

if [[ $(jq -r '.version' "$release/manifest.json") != "$version" ]]; then
  echo "manifest.json is not for version $version." >&2
  exit 1
fi

if ! diff <(jq -r '.platforms | keys[]' "$release/manifest.json" | sort) <(jq -r 'keys[]' "$platforms" | sort); then
  echo "manifest.json and npm/platforms.json list different platforms." >&2
  exit 1
fi

pack() {
  (cd "$1" && npm pack --pack-destination "$out" --json) | jq -r '.[0] | "\(.name) \(.version) \(.filename)"' >> "$out/order.txt"
}

: > "$out/order.txt"

for rid in $(jq -r 'keys[]' "$platforms"); do
  IFS=$'\t' read -r name binary label < <(jq -r --arg rid "$rid" '.[$rid] | [.package, .binary, .label] | @tsv' "$platforms")
  asset=$(jq -er --arg rid "$rid" '.platforms[$rid].asset' "$release/manifest.json")

  dir="$work/${name#@swaleio/}"
  mkdir -p "$dir"
  cp "$release/$asset" "$dir/$binary"
  chmod 0755 "$dir/$binary"

  jq --arg rid "$rid" --arg version "$version" --slurpfile platforms "$platforms" \
    '$platforms[0][$rid] as $p
      | {name: $p.package, version: $version, description: "The Swale CLI binary for \($p.label). Install @swaleio/cli, which installs this package where it fits."}
      + .
      + {os: [$p.os], cpu: [$p.cpu]}
      + (if $p.libc then {libc: [$p.libc]} else {} end)
      + {files: [$p.binary]}' \
    "$here/platform/package.json" > "$dir/package.json"
  sed -e "s|{{package}}|$name|g" -e "s|{{platform}}|$label|g" "$here/platform/README.md" > "$dir/README.md"

  pack "$dir"
done

cp -R "$here/cli" "$work/cli"
jq --arg version "$version" --slurpfile platforms "$platforms" \
  '.version = $version | .optionalDependencies = ([$platforms[0][].package] | map({key: ., value: $version}) | from_entries)' \
  "$here/cli/package.json" > "$work/cli/package.json"
pack "$work/cli"

cp -R "$here/swale" "$work/swale"
jq --arg version "$version" '.version = $version | .dependencies = {"@swaleio/cli": $version}' \
  "$here/swale/package.json" > "$work/swale/package.json"
pack "$work/swale"
