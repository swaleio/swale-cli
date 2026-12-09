#!/bin/sh
# Downloads a Swale CLI release from GitHub and verifies it: that manifest.json
# carries Swale's signature and is for this version, and that each binary is
# the one it describes. The signature says Swale produced the release; the
# checksums say these are the bytes it described.
#
# Usage: scripts/fetch-release.sh <version> <dir> [<platform>...]
# Downloads manifest.json and the named platforms' binaries, or every
# platform's when none is named, into <dir> under their release names. Needs
# curl, gpg, jq and sha256sum.
set -eu

# The fingerprint is pinned and the key is not. Rotation replaces the key
# material every two years but keeps the fingerprint, so pinning the key would
# put this file on that schedule. The key comes from swale.io rather than from
# the release it verifies: a key served beside what it signs would prove
# nothing.
fingerprint=F52CF38130C597453BE6BD7DD65BF0C473F6E965

version=$1
mkdir -p "$2"
cd "$2"
shift 2
base="https://github.com/swaleio/swale-cli/releases/download/v$version"

GNUPGHOME=$(mktemp -d)
export GNUPGHOME
trap 'rm -rf "$GNUPGHOME"' EXIT

curl -fsSL -o manifest.json "$base/manifest.json"
curl -fsSL -o manifest.json.sig "$base/manifest.json.sig"
curl -fsSL -o "$GNUPGHOME/key.asc" https://swale.io/.well-known/pgp-key.txt
gpg --batch --quiet --import "$GNUPGHOME/key.asc"

# gpg accepts a signature by any key in its keyring, and the file from swale.io
# could hold more than one, so only a signature by the pinned key counts, read
# from VALIDSIG. gpg also accepts a revoked key's signature, so REVKEYSIG is
# refused.
status=$(gpg --batch --status-fd 1 --verify manifest.json.sig manifest.json) || {
  echo "manifest.json.sig does not verify." >&2
  exit 1
}
signer=$(printf '%s\n' "$status" | awk '$2 == "VALIDSIG" { print $NF }')
if printf '%s\n' "$status" | grep -q '^\[GNUPG:\] REVKEYSIG' || [ "$signer" != "$fingerprint" ]; then
  echo "manifest.json is not signed by $fingerprint." >&2
  exit 1
fi

sums=$(jq -er --arg version "$version" '
  if .version != $version then error("manifest.json is for \(.version), not \($version)") else . end
  | .platforms as $platforms
  | ($ARGS.positional | if . == [] then $platforms | keys else . end)[]
  | ($platforms[.] // error("manifest.json has no \(.) build"))
  | "\(.checksum)  \(.asset)"' --args "$@" < manifest.json)

printf '%s\n' "$sums" | while read -r _ asset; do
  curl -fsSL -o "$asset" "$base/$asset"
done
printf '%s\n' "$sums" | sha256sum --check --strict
