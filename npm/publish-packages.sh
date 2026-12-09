#!/bin/sh
# Publishes the packages build-packages.sh packed, in the order it listed them
# in order.txt, so no published version names one that isn't there yet. A
# version the registry already has is skipped, so a run that failed partway
# can run again.
#
# Usage: npm/publish-packages.sh <package-dir> <npm-command>...
# The npm command and its options, such as `publish --tag latest`, get each
# tarball as their last argument. The registry and its credentials come from
# npm's own configuration.
set -eu

packages=$(cd "$1" && pwd)
shift

while read -r name version tarball; do
  if [ "$(npm view "$name@$version" version 2> /dev/null < /dev/null)" = "$version" ]; then
    echo "$name@$version is already published."
    continue
  fi
  npm "$@" "$packages/$tarball" < /dev/null
done < "$packages/order.txt"
