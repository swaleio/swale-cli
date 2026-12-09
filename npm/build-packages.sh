#!/usr/bin/env bash
# Builds the npm packages for one release from its binaries: one package per
# platform in npm/platforms.json, @swaleio/cli, and swale. Packs them into the
# output directory and lists them in publish order in order.txt there, each
# package after the ones it depends on.
#
# Usage: npm/build-packages.sh <version> <release-dir> <output-dir>
# <release-dir> holds the release's manifest.json and binaries, already
# checked against the signed manifest.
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
  (cd "$1" && npm pack --pack-destination "$out" --json) | jq -r '.[0].filename' >> "$out/order.txt"
}

: > "$out/order.txt"
names=()

for rid in $(jq -r 'keys[]' "$platforms"); do
  os=$(jq -r --arg rid "$rid" '.[$rid].os' "$platforms")
  cpu=$(jq -r --arg rid "$rid" '.[$rid].cpu' "$platforms")
  libc=$(jq -r --arg rid "$rid" '.[$rid].libc // ""' "$platforms")

  # The launcher derives the same name from Node's platform, arch and C
  # library, so the two must change together.
  name="@swaleio/cli-$os-$cpu"
  [[ $libc == musl ]] && name+="-musl"

  case $os-$libc in
    linux-musl) label="Linux $cpu (musl, such as Alpine)" ;;
    linux-*) label="Linux $cpu (glibc)" ;;
    darwin-*) label="macOS $cpu" ;;
    win32-*) label="Windows $cpu" ;;
  esac

  exe=swale
  [[ $os == win32 ]] && exe=swale.exe

  dir="$work/${name#@swaleio/}"
  mkdir -p "$dir"
  asset=$(jq -er --arg rid "$rid" '.platforms[$rid].asset' "$release/manifest.json")
  cp "$release/$asset" "$dir/$exe"
  chmod 0755 "$dir/$exe"

  jq --arg name "$name" --arg version "$version" --arg label "$label" \
    --arg os "$os" --arg cpu "$cpu" --arg libc "$libc" --arg exe "$exe" \
    '{name: $name, version: $version, description: "The Swale CLI binary for \($label). Install @swaleio/cli, which installs this package where it fits."}
      + .
      + {os: [$os], cpu: [$cpu]}
      + (if $libc == "" then {} else {libc: [$libc]} end)
      + {files: [$exe]}' \
    "$here/platform/package.json" > "$dir/package.json"
  sed -e "s|{{package}}|$name|g" -e "s|{{platform}}|$label|g" "$here/platform/README.md" > "$dir/README.md"

  pack "$dir"
  names+=("$name")
done

cp -R "$here/cli" "$work/cli"
jq --arg version "$version" \
  '.version = $version | .optionalDependencies = ($ARGS.positional | map({key: ., value: $version}) | from_entries)' \
  --args "${names[@]}" < "$here/cli/package.json" > "$work/cli/package.json"
pack "$work/cli"

cp -R "$here/swale" "$work/swale"
jq --arg version "$version" '.version = $version | .dependencies = {"@swaleio/cli": $version}' \
  "$here/swale/package.json" > "$work/swale/package.json"
pack "$work/swale"
