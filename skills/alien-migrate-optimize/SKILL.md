---
name: alien-migrate-optimize
description: Convert hot Python, Node.js, and WebAssembly modules to Alien slices and iteratively optimize them with profile-guided coalescing, zero-C builds, differential verification, mutation gating, and interleaved A/B benchmarking via alien-migrate MCP tools or CLI.
---

# Alien Migrate and Optimize Playbook

Use this skill whenever migrating code to Alien or optimizing an existing
`alien-migrate` slice. Always pair conversion with measurement-driven
optimization: never port blindly, never skip differential verification, and
never claim a speedup without an interleaved A/B JSON receipt.

## Tool Mapping (MCP or CLI)

- Doctor: MCP `migrate_doctor` or `alien-migrate doctor [--json doctor.json]`
- Scan (static leaf-first default, zero target execution): MCP `migrate_scan` (omit `workload`; it returns a bounded summary, so pass `json_out` for the full graph, plus optional `config` and `exclude`) or `alien-migrate scan --repo <dir> --target python|node|wasm --json scan.json [--config alien-migrate.sexp] [--exclude tests,bench]`
- Advise: MCP `migrate_advise` or `alien-migrate advise --scan scan.json [--bench bench.json]`
- Init: MCP `migrate_init` or `alien-migrate init --scan scan.json --out <dir> --target python|node|wasm [--with-tests]`
- Build: MCP `migrate_build` or `alien-migrate build --spec migrate.sexp --out <out>`
- Verify: MCP `migrate_verify` or `alien-migrate verify --spec migrate.sexp --out <out> --ref <mod> [--ref-map <export>=<qualified>]` (the map aims an export at a private helper, a static method, or a renamed function, and the packet spells it)
- Suite parity: MCP `migrate_suite_parity` or `alien-migrate parity --dir <repo> --fallback-env ALIEN_MIGRATE_FALLBACK --cmd "<test>"`
- Mutate (optional `alien-pit`): MCP `migrate_mutate` or `alien-migrate mutate --target <file> --test-cmd "<cmd>"`
- Bench: MCP `migrate_bench` or `alien-migrate bench --setup <s> --baseline-stmt <b> --alien-stmt <a> --target python|node|wasm --json bench.json`
- Scorecard: MCP `migrate_scorecard` or `alien-migrate scorecard --inputs a.json,b.json [--svg-dir <dir>]`
- Pack: MCP `migrate_pack` or `alien-migrate pack --spec migrate.sexp --out <out>|--assemble-npm <dirs>|--assemble-py <whls> --dist <dist> --version <ver>`
- Render review view: MCP `migrate_render` or `alien-migrate render --file <src.als|src.aln> --target python|node|wasm`
- Ledger: MCP `migrate_plan` / `migrate_next` / `migrate_accept` / `migrate_status`, or the matching CLI commands
- Playbook lookup: MCP `migrate_playbook` (topics: `overview`, `manifest`, `alien-s`, `alien-lib`, `event-tape`, `optimize-loop`)

## Phase 1: Discover Migration Waves (Leaf-First)

1. Run `migrate_doctor` to verify zero-C readiness, then run `migrate_scan` on the repository (omit `workload` for the static graph, or supply `workload` for optional runtime profiling). Put aliases and excludes in `alien-migrate.sexp` at the repo root when the setup needs them, and read the diagnostics before you trust a leaf. `docs/support.md` in the alien-migrate repo says what the scanner resolves, refuses, and doesn't claim.
2. Order work by `call_wave`, and read `wave_reason` on every node you take. Conservative Wave 1 isn't the first ring of callers, because it mixes true callers with functions whose callees the scanner couldn't confirm. A node with `unresolved-calls` is an unknown to verify, not a leaf. Migrate mutual-recursion groups together, and leave async, generator, and dynamic boundaries as thin host adapters.
3. The MCP reply is a summary, so pass `json_out` when you need every node and edge, then hand that path to `migrate_advise` as `scan_path` or `migrate_init` as `scan`. For string outputs, declare `(return str-out)` or `(return bytes-out)`, `str-list` for a flat list of strings, `substr` for a range of a large string, flat records, tuples, and optionals for declared data, and `match` when the host should run its own regex. Data types need `(mode alien-s)`. A record is a dict or object, a tuple is a Python tuple or a JavaScript array over the same tape, a list can't sit inside either one, and Python record stubs are blander than tuple stubs or TypeScript ones. The data boundary carries ABI fingerprint v6, and v3 to v5 receipts are stale. Python handles every shape in its native bridge. Node keeps records, their lists, nested tuples, ranges, and matches in JavaScript on purpose, because the JIT beat public Node-API there, while its addon keeps optional leaves and flat tuples. Wasm uses JavaScript for everything. See `docs/abi.md` for the supported scope and measured copy costs; records, matches, and small lists buy expressibility where the work is trivial, and they lose on trivial per-token work.
4. Check the shape of the work against the real pilots before you promise a gain. Python-Markdown's coarse stage ran at 1.00x core and 1.02x with extensions, while marked's data stage reached only 0.22x with ranges at 0.59x, because thousands of tiny tokens and matches crossed. Diff-match-patch ran 23.22x to 23.49x faster, and that repository was deliberately chosen for computation behind a coarse boundary, so it isn't representative. Its default timeout isn't a ratio either, since upstream gave up after its second where the migrated seam finished the diff. Prefer a coarse document, buffer, or whole-cycle seam, and measure the whole library, not only the kernel.
5. Leave some seams where they are. Tiny per-token and per-match decisions, constants and identity methods, a comparison after a host regex, cleanup merge on an already-merged diff, and readers that add up tuple lengths all stay cheaper in the host. A substring range can rescue a native seam that's copying a large suffix, but it isn't a reason to move `firstLine` or an `indexOf` out of JavaScript. If batching across items would mean moving dispatch, callbacks, or identity state, that's your answer: don't migrate that node for speed.
6. Don't claim a host nobody has tested. Node 18 and Python 3.11 are declared floors with a configured probe that hasn't run live yet. Erasable TypeScript as its own verify reference needs type stripping by default, which starts at 22.18 in the Node 22 line. The suite pins 22.18 or a later 22 and marked ran there, while later majors are untested rather than known to be broken. Native Windows doesn't ship, because the pinned compiler cross-compiles Win64 COFF kernels but refuses both generated bridges.

## Phase 2: Choose Architecture and Mode

- Use **`alien-s`** (Typed Alien-S `.als`, zero GC, zero libc, zero C compiler, `1-12 KB` `.o`) by default for scanners, parsers, codecs, and numeric loops across Python, Node.js, and WebAssembly.
- Use **`alien-lib`** (hosted Pure-Alien `.aln --lib`) only when you need full Alien stdlib modules (`str`, `sjson`, maps/vectors, `c-bytes-view`).
- Pick the coarsest seam from `coalesce_seams[0]`:
  - **Parser / lexer / codec with chatty leaves:** use the **coalesced event-tape** pattern (one GIL-free Alien-S call writing fixed-width records into a tape buffer, materialized once in Typed Alien-S via `als-extra` + `custom-als`).
  - **Numeric / byte-scanning loop:** use portable `v128` SIMD primitives (`load-v128-u8`, `v128-splat-u8`, `v128-i8x16-eq`, `v128-u8x16-or`, `v128-extract-i32`, as in `examples/csv_simd_pilot/csv_tape.als`) with `(allow-fp-simd t)` over zero-copy slices so one `.als` kernel compiles to x86-64 SSE/AVX, AArch64 NEON, Apple Silicon, Win64 COFF, and Wasm32 SIMD128. The COFF object isn't a loadable Windows extension.
  - **General coarse loop:** hoist the full enclosing loop across the FFI boundary.

## Phase 3: Implement and Build

1. Scaffold with `migrate_init` or write `migrate.sexp` with:
   - Explicit `(target python|node|wasm)`, `(mode alien-s|alien-lib)`, `(opt "-O2")`, `(verify-ir t)`.
   - `(fallback-env "ALIEN_MIGRATE_FALLBACK")` on Python/Node so rollback always works (omit on Wasm).
   - `(gil-release t)` only on pure functions with immutable buffers (rejected automatically on `mut-*` buffers).
   - Clean ASCII identifiers avoiding host, C, and wrapper-reserved names (`then`, `BACKEND`, `memory`, `FALLBACK_ENV`, etc.).
2. Keep `.als` / `.aln` as the single canonical source of truth.
3. Build with `migrate_build`. Fix any `--verify-ir` or header ABI check errors before proceeding.

## Phase 4: Differential Equivalence, Suite Parity, and Mutation Gate

1. Run `migrate_verify` and require `mismatches == 0`. A `match` export can't produce that receipt, since verify doesn't know the caller's regex, so it needs a domain harness that runs the real pattern and the ledger won't record it yet. A `custom-als` export has no automatic fuzzing either.
2. Run `migrate_suite_parity` on the repository's real test suite under both `fallback=1` and `fallback=0`.
3. Optionally run `migrate_mutate` (if `alien-pit` is installed) and harden tests against any `survived_mutants`.

## Phase 5: Measure, Coalesce, Package, and Render

1. Run `migrate_bench` with interleaved rounds (`min`, `median`, `p95`, `CV%`).
2. If `alien_cv_pct > 10%`, increase `--rounds` / `--inner` before trusting medians.
3. If speedup `< 3.0x` on a coarse slice or host call reduction `< 50%`, ask whether a coarser seam really exists before you coalesce further. A loop, a whole recursion cycle, or a document is worth another round. Tiny tokens behind dispatch and callbacks aren't, and leaving them in the host is a result rather than a failure to try harder. Never turn a timeout into a ratio when one side gave up and the other finished, because that isn't comparable work.
4. Run `migrate_scorecard` (with optional `svg_dir` for paired `390px` dark and light SVGs), `migrate_pack` for zero-C `.whl` or npm distribution, and `migrate_render` for read-only team review.

## Long Migrations: Use the Ledger

When the migration won't finish in one session, the ledger is the state, and
you shouldn't reconstruct it from notes. Run `migrate_plan` once and commit
`migration.sexp`, take work from `migrate_next`, and record it with
`migrate_accept`, which only accepts verify and bench receipts bound to the
current build, to the definition verify tested, which the receipt locates by file and line, and to every in-repo module that run loaded. Start each later session with `migrate_status`, because drift
under an accepted slice means its proof is stale. The ledger reads the full graph and orders it by call wave, and it refuses a
truncated report or a stale receipt by name. It still can't accept a match
export or an instance method, so a domain harness carries those claims. See `docs/migration-ledger.md`
for its limits.
