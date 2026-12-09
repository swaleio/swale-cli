#!/bin/sh
# Publishes the packed packages to a throwaway local registry with
# publish-packages.sh, the same as a release does, installs them from it the
# way a user would with each package manager named, and checks that the CLI
# they install runs on this machine.
#
# Usage: npm/test-install.sh <version> <package-dir> <expected-package> <client>...
# <package-dir> is build-packages.sh's output. <expected-package> is the
# platform package this machine should get. Clients: npm, pnpm, yarn, bun.
set -eu

version=$1
packages=$(cd "$2" && pwd)
expected=$3
shift 3
here=$(cd "$(dirname "$0")" && pwd)

# The real path, because npm ci refuses a project reached through a symlink,
# and macOS's temporary folders are (/var is /private/var).
work=$(cd "$(mktemp -d)" && pwd -P)
registry=http://127.0.0.1:4873
failures=0

# The package manager versions the test runs.
# renovate: datasource=npm depName=pnpm
pnpm_version=12.28.0
# renovate: datasource=npm depName=@yarnpkg/cli-dist
yarn_version=4.19.0

case $version in
  *-*) tag=next ;;
  *) tag=latest ;;
esac

# Every client gets its own cache here, so nothing installed earlier on the
# machine, from npm's registry or another run, can stand in for these packages.
export npm_config_cache="$work/npm-cache"
export npm_config_update_notifier=false
export npm_config_fund=false
export npm_config_audit=false
export COREPACK_ENABLE_DOWNLOAD_PROMPT=0
export COREPACK_HOME="$work/corepack"

fail() {
  echo "FAIL: $*" >&2
  failures=$((failures + 1))
}

# The local registry runs exactly the packages npm/test-registry's lockfile
# pins, so a new release of one of them never runs here unreviewed.
mkdir "$work/verdaccio"
cp "$here/test-registry/package.json" "$here/test-registry/package-lock.json" "$work/verdaccio/"
npm ci --prefix "$work/verdaccio" --ignore-scripts --loglevel=error
cat > "$work/verdaccio.yaml" <<'EOF'
storage: ./storage
max_body_size: 200mb
auth:
  htpasswd:
    file: ./htpasswd
uplinks:
  npmjs:
    url: https://registry.npmjs.org/
packages:
  '@swaleio/*':
    access: $all
    publish: $authenticated
  '**':
    access: $all
    proxy: npmjs
log:
  type: stdout
  format: pretty
  level: warn
EOF
node "$work/verdaccio/node_modules/verdaccio/bin/verdaccio" --config "$work/verdaccio.yaml" --listen 127.0.0.1:4873 > "$work/verdaccio.log" 2>&1 &
registry_pid=$!
trap 'kill "$registry_pid" 2>/dev/null || true' EXIT

tries=0
until node -e 'fetch(process.argv[1]).then((r) => { process.exitCode = r.ok ? 0 : 1; }, () => { process.exitCode = 1; })' "$registry/-/ping"; do
  tries=$((tries + 1))
  if [ "$tries" -ge 60 ]; then
    cat "$work/verdaccio.log" >&2
    echo "The local registry did not start." >&2
    exit 1
  fi
  sleep 1
done

token=$(node -e '
  fetch(process.argv[1], {
    method: "PUT",
    headers: { "content-type": "application/json" },
    body: JSON.stringify({ name: "test", password: "test-password" }),
  })
    .then((r) => r.json())
    .then((body) => {
      if (!body.token) throw new Error(JSON.stringify(body));
      console.log(body.token);
    });
' "$registry/-/user/org.couchdb.user:test")
printf '//127.0.0.1:4873/:_authToken=%s\n' "$token" > "$work/npmrc"

npm_config_registry="$registry/" npm_config_userconfig="$work/npmrc" \
  sh "$here/publish-packages.sh" "$packages" publish --tag "$tag" --provenance=false --silent

mkdir "$work/empty"
cd "$work/empty"

# <label> <command>...: the command, given --version, must print exactly the
# version being tested.
expect_version() {
  label=$1
  shift
  if ! output=$("$@" --version 2> "$work/stderr"); then
    cat "$work/stderr" >&2
    fail "$label exited with an error"
    return 0
  fi
  if [ "$output" != "$version" ]; then
    cat "$work/stderr" >&2
    fail "$label printed '$output', expected '$version'"
    return 0
  fi
  echo "ok: $label"
}

# A global install's command and package folder sit in different places on
# Windows than elsewhere.
global_bin() {
  if [ -e "$1/swale.cmd" ]; then echo "$1/swale.cmd"; else echo "$1/bin/swale"; fi
}

for client in "$@"; do
  case $client in
    npm)
      npm install -g --prefix "$work/global" --registry "$registry/" --silent "@swaleio/cli@$version"
      swale=$(global_bin "$work/global")
      expect_version "npm install -g @swaleio/cli" "$swale"

      installed=$(find "$work/global" -type d -path '*node_modules/@swaleio/cli-*' -prune -exec basename {} \; | sort | tr '\n' ' ')
      if [ "$installed" != "${expected#@swaleio/} " ]; then
        fail "npm installed the platform packages '$installed', expected only '${expected#@swaleio/}'"
      else
        echo "ok: npm installed only $expected"
      fi

      # The launcher must hand back the binary's own exit code, failures included.
      binary=$(find "$work/global" -type f \( -name swale -o -name swale.exe \) -path "*${expected#@swaleio/}*" | head -n 1)
      set +e
      "$binary" no-such-command > /dev/null 2>&1
      direct=$?
      "$swale" no-such-command > /dev/null 2>&1
      launched=$?
      set -e
      if [ "$direct" -eq 0 ] || [ "$launched" -ne "$direct" ]; then
        fail "an unknown command exited $direct from the binary and $launched through the launcher"
      else
        echo "ok: the launcher passes on exit code $direct"
      fi

      # npm skips optional dependencies only in a project; a global install
      # takes them regardless.
      mkdir "$work/project"
      (cd "$work/project" && npm init -y > /dev/null &&
        npm install --registry "$registry/" --omit=optional --silent "@swaleio/cli@$version")
      set +e
      (cd "$work/project" && npx --no-install swale --version) > /dev/null 2> "$work/stderr"
      code=$?
      set -e
      if [ "$code" -eq 0 ] || ! grep -q "$expected" "$work/stderr"; then
        cat "$work/stderr" >&2
        fail "without optional dependencies, swale exited $code without naming $expected"
      else
        echo "ok: without optional dependencies, swale names the missing $expected"
      fi

      expect_version "npx @swaleio/cli" npx --registry "$registry/" --yes "@swaleio/cli@$version"
      ;;
    pnpm)
      expect_version "pnpm dlx @swaleio/cli" corepack "pnpm@$pnpm_version" --registry "$registry/" --store-dir "$work/pnpm-store" \
        dlx "@swaleio/cli@$version"
      ;;
    yarn)
      # Yarn holds back versions younger than a day by default, and these were
      # published seconds ago.
      expect_version "yarn dlx @swaleio/cli" env YARN_NPM_REGISTRY_SERVER="$registry" YARN_UNSAFE_HTTP_WHITELIST=127.0.0.1 \
        YARN_NPM_MINIMAL_AGE_GATE=0 YARN_ENABLE_TELEMETRY=0 YARN_GLOBAL_FOLDER="$work/yarn" \
        corepack "yarn@$yarn_version" dlx --quiet -p "@swaleio/cli@$version" swale
      ;;
    bun)
      expect_version "bunx @swaleio/cli" env BUN_CONFIG_REGISTRY="$registry/" BUN_INSTALL_CACHE_DIR="$work/bun-cache" \
        bunx "@swaleio/cli@$version"
      ;;
    *)
      echo "Unknown client: $client" >&2
      exit 2
      ;;
  esac
done

if [ "$failures" -ne 0 ]; then
  echo "$failures check(s) failed." >&2
  exit 1
fi
