# Swale CLI

`swale` is the command line interface to [Swale](https://swale.io): create and run workflows, and manage projects, task definitions and secrets from a terminal.

## Install

```sh
npm install -g @swaleio/cli
```

Or run it without installing:

```sh
npx @swaleio/cli --help
```

`pnpm dlx @swaleio/cli`, `yarn dlx -p @swaleio/cli swale` and `bunx @swaleio/cli` work too.

This package holds a small Node.js launcher. Your package manager installs the binary for your machine beside it, from one of the `@swaleio/cli-<platform>` packages, and the launcher runs it. It's the binary published on the [releases page](https://github.com/swaleio/swale-cli/releases), where you can [verify it](https://docs.swale.io/reference/install-cli#verifying-a-download).

[Install the CLI](https://docs.swale.io/reference/install-cli) has the other ways to install it, including installers that don't need Node.js. The [CLI reference](https://docs.swale.io/reference/cli-reference) lists every command and option.

## Feedback

Report a bug or request a feature in [swaleio/feedback](https://github.com/swaleio/feedback), and ask questions in [Discussions](https://github.com/orgs/swaleio/discussions).
