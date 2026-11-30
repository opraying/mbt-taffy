# Build, Test & Packaging Guide (`opraying/layout`)

How to check, test, run examples, and package consumer SDKs for pure-MoonBit `opraying/layout`.
Invariants live in [`AGENTS.md`](AGENTS.md).

## 1. Prerequisites

- MoonBit toolchain (`moon` / `moonc` v0.10.22+).
- Zero external module dependencies (`supported_targets = "native+js"`).

## 2. Unified CLI and Forced Recipes

| Command | Role |
| --- | --- |
| `./scripts/layout-build.sh generate [Pkg ...] [--with-deps] [-j N] [--force] [--check]` | Pure-MoonBit generate hook (no-op stamp). |
| `./scripts/layout-build.sh check [Pkg ...]` | Run ONE `moon check --deny-warn --target native` and ONE `moon check --deny-warn --target js`. |
| `./scripts/layout-build.sh test [args...]` | Run `moon test` on both `native` and `js`. |
| `./scripts/layout-build.sh build <path>` / `run <path>` | `moon build` / `moon run` (`MOON_TARGET=native\|js`). |
| `./scripts/layout-build.sh pack [--generate] [--check]` | Stage consumer tarball `_release/layout-<version>.tar.gz`. |
| `./scripts/layout-build.sh publish-check` | Tree invariants, 0-warning dual-target check, and `.moonignore` archive check. |
| `./scripts/layout-build.sh fmt` / `fmt-check` | Format / check MoonBit sources via `moonfmt`. |

| # | Situation | Command |
| --- | --- | --- |
| **R1** | Stamp one package | `./scripts/layout-build.sh generate <Pkg> --with-deps` then `check` |
| **R2** | Stamp all packages | `./scripts/layout-build.sh generate` then `check` |
| **R3** | 0-warning dual-target check | `./scripts/layout-build.sh check` |
| **R4** | Runtime tests | `./scripts/layout-build.sh test` or `test --release` |
| **R5** | Tree, fmt, publish check | `./scripts/check-tree.sh` and `./scripts/layout-build.sh publish-check` |
| **R6** | Full CI gate, once | `./scripts/ci.sh` |
| **R7** | Consumer tarball & workspace smoke | `./scripts/layout-build.sh pack --check` and `./scripts/test-sdk-consumer.sh` |
| **R14** | Force generate hook | `./scripts/layout-build.sh generate --force` |
| **R15** | Targeted generate hook | `./scripts/layout-build.sh generate <Pkg>` |
