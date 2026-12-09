#!/usr/bin/env node
// Runs the Swale CLI. The binary itself comes from the @swaleio/cli-<platform>
// package that npm installed for this machine; this file finds it and starts
// it with the same arguments, terminal and exit code.
// https://docs.swale.io/reference/install-cli
'use strict';

const { spawn } = require('node:child_process');
const { readFileSync } = require('node:fs');
const path = require('node:path');

/**
 * @param {string} message
 * @returns {never}
 */
function fail(message) {
  process.stderr.write(`swale: ${message}\n`);
  process.exit(1);
}

/** @returns {boolean} */
function isMusl() {
  // Some package managers install both Linux builds, so which one is present
  // can't decide this; the C library the machine runs on does.
  try {
    const ldd = readFileSync('/usr/bin/ldd', 'latin1');
    if (ldd.includes('musl')) return true;
    if (ldd.includes('GNU C Library') || ldd.includes('GLIBC')) return false;
  } catch {}
  try {
    process.report.excludeNetwork = true;
    const header = /** @type {{ glibcVersionRuntime?: string }} */ (process.report.getReport().header);
    return !header.glibcVersionRuntime;
  } catch {
    return false;
  }
}

const libc = process.platform === 'linux' && isMusl() ? '-musl' : '';
const name = `@swaleio/cli-${process.platform}-${process.arch}${libc}`;

/** @type {{ optionalDependencies: Record<string, string> }} */
const { optionalDependencies } = require('../package.json');
if (!(name in optionalDependencies)) {
  fail(`there is no Swale CLI build for ${process.platform} ${process.arch}${libc}. https://docs.swale.io/reference/install-cli lists the platforms it runs on.`);
}

/** @type {string} */
let binary;
try {
  binary = path.join(path.dirname(require.resolve(`${name}/package.json`)), process.platform === 'win32' ? 'swale.exe' : 'swale');
} catch {
  fail(`${name}, which holds the Swale CLI for this machine, is not installed. Reinstall without skipping optional dependencies (--omit=optional or --no-optional).`);
}

const child = spawn(binary, process.argv.slice(2), { stdio: 'inherit' });

// Ctrl+C reaches the CLI straight from the terminal; passing it on as well
// would make one keypress count twice.
process.on('SIGINT', () => {});
for (const signal of /** @type {const} */ (['SIGTERM', 'SIGHUP'])) {
  process.on(signal, () => child.kill(signal));
}

child.on('error', (error) => fail(`could not start ${binary}: ${error.message}`));
child.on('exit', (code, signal) => {
  if (signal) {
    process.removeAllListeners(signal);
    process.kill(process.pid, signal);
    return;
  }
  process.exit(code ?? 1);
});
