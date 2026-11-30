# layout (`mbt-layout`)

Pure-MoonBit CSS layout engine & headless virtual geometry library (`opraying/layout`, `0.1.0`): zero-FFI `native+js` packages (`Layout`, `LayoutVirtual`).

## Layout

| Path | Role |
| --- | --- |
| `Layout/` | Taffy-0.15-class CSS layout engine: slab `LayoutTree`, `LayoutStyle`, Flexbox, Grid, Block, Table, Out-of-Flow, Sticky, cumulative device-pixel rounding, measurement (`supported_targets = "native+js"`, zero FFI). |
| `LayoutVirtual/` | Headless O(log N) Fenwick tree prefix sums, virtualized list windowing + overscan + anchor preservation (`ListState`), and viewport-clamped overlay placement (`overlay_place`, `OverlayBook`). |
| `examples/` | Runnable sample applications (`examples/hello`). |
| `bench/` | Deterministic release benchmarks (`1k` Flex/Grid layout, `1k` incremental dirty relayout, `10k` Fenwick virtual scroll windowing). |
| `scripts/` | `layout-build.sh`, `ci.sh`, `check-tree.sh`, `check-fmt.sh`, `pack-sdk.sh`, `test-sdk-consumer.sh`, `new-app.sh`, `api-snapshot.sh`, `check-mbt-idioms.mjs`. |

## Invariants

- **Strict target isolation**: Every package declares `supported_targets = "native+js"` with zero `extern` FFI declarations and zero external module dependencies, compiling and passing tests cleanly on both `--target native` and `--target js`.
- **Consumer neutrality**: Zero consumer-specific internal names or machine-local paths in source files or docs.
- **No generated TypeScript or JavaScript in git**: `check-tree.sh` rejects any `.ts`/`.js`/`.mts`/`.cjs` files.
- **Zero warning suppressions**: No `warnings = "-..."` overrides in any `moon.pkg`.
- **Single-process checking**: `./scripts/layout-build.sh check` runs ONE `moon check --deny-warn` per target (`native`, `js`), never per-package loops.
- **No machine-local paths**: Resolve tools via `PATH`, `MOON_HOME`, and `API_BASELINE_DIR`.

## Forced Recipes

| # | Situation | Command (from repo root) | Forbidden substitutes |
| --- | --- | --- | --- |
| R1 | Regenerate / stamp one package | `./scripts/layout-build.sh generate <Pkg> --with-deps` then `check` | per-pkg loops; `ci.sh` |
| R2 | Regenerate / stamp all packages | `./scripts/layout-build.sh generate` then `check` | manual `_build` deletes |
| R3 | Whole-module 0-warning check (`native` + `js`) | `./scripts/layout-build.sh check` | `for p in ...; moon check` |
| R4 | Package unit tests (debug and release) | `./scripts/layout-build.sh test` / `test --release` | skipping either target |
| R5 | Tree, formatting, and packaging checks | `./scripts/check-tree.sh`, `./scripts/layout-build.sh fmt-check`, `./scripts/layout-build.sh publish-check` | skipping `--check` |
| R6 | Full CI gate (**once** at end) | `./scripts/ci.sh` | running `ci.sh` per save |
| R7 | Consumer SDK tarball & standalone smoke | `./scripts/layout-build.sh pack --check` and `./scripts/test-sdk-consumer.sh` | packing without `--check` |
| R14 | Force generate hook | `./scripts/layout-build.sh generate --force` | `rm -rf _build` |
| R15 | Targeted generate hook | `./scripts/layout-build.sh generate <Pkg>` | ad-hoc scripts |

## Emitter and Performance Guardrails

- **Write-if-changed**: Pure-MoonBit source tree (no codegen emitter); keep `moon info` and `moonfmt` idempotent so warm `moon check` stays incremental.
- **Regression check**: After modifying build or packaging scripts, run `../../mbt-platforms/verify-script-ux.sh` and `../../mbt-platforms/bench-platforms.py --help`.
