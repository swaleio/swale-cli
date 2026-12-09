#!/bin/sh
# Runs `npx @swaleio/cli@<version> --version` from npm until it prints the
# version. A new version can take a few minutes to reach every npm mirror, so
# it tries for up to ten.
#
# Usage: npm/check-published.sh <version>
set -u

version=$1
tries=0

while [ "$tries" -lt 20 ]; do
  if output=$(npx --yes "@swaleio/cli@$version" --version) && [ "$output" = "$version" ]; then
    echo "npx @swaleio/cli@$version printed $output."
    exit 0
  fi
  tries=$((tries + 1))
  sleep 30
done

echo "npx @swaleio/cli@$version did not print $version." >&2
exit 1
