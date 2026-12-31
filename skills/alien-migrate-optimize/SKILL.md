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
- Scan (static leaf-first default, zero target execution): MCP `migrate_scan` (omit `workload`) or `alien-migrate scan --repo <dir> --target python|node|wasm --json scan.json` (pass `--workload <code>` for optional profiled scan)
- Advise: MCP `migrate_advise` or `alien-migrate advise --scan scan.json [--bench bench.json]`
- Init: MCP `migrate_init` or `alien-migrate init --scan scan.json --out <dir> --target python|node|wasm [--with-tests]`
- Build: MCP `migrate_build` or `alien-migrate build --spec migrate.sexp --out <out>`
- Verify: MCP `migrate_verify` or `alien-migrate verify --spec migrate.sexp --out <out> --ref <mod>`
- Suite parity: MCP `migrate_suite_parity` or `alien-migrate parity --dir <repo> --fallback-env ALIEN_MIGRATE_FALLBACK --cmd "<test>"`
- Mutate (optional `alien-pit`): MCP `migrate_mutate` or `alien-migrate mutate --target <file> --test-cmd "<cmd>"`
- Bench: MCP `migrate_bench` or `alien-migrate bench --setup <s> --baseline-stmt <b> --alien-stmt <a> --target python|node|wasm --json bench.json`
- Scorecard: MCP `migrate_scorecard` or `alien-migrate scorecard --inputs a.json,b.json [--svg-dir <dir>]`
- Pack: MCP `migrate_pack` or `alien-migrate pack --spec migrate.sexp --out <out>|--assemble-npm <dirs>|--assemble-py <whls> --dist <dist> --version <ver>`
- Render review view: MCP `migrate_render` or `alien-migrate render --file <src.als|src.aln> --target python|node|wasm`
- Playbook lookup: MCP `migrate_playbook` (topics: `overview`, `manifest`, `alien-s`, `alien-lib`, `event-tape`, `optimize-loop`)

## Phase 1: Discover Migration Waves (Leaf-First)

1. Run `migrate_doctor` to verify zero-C readiness, then run `migrate_scan` on the repository (omit `workload` for default zero-execution static leaf-first call-graph waves, or supply `workload` for optional runtime profiling).
2. Read the JSON receipt:
   - Static leaf-first mode: follow `actionable_units` starting from Wave-0 pure leaves (`[A]`/`[B]`), migrating mutual-recursion SCC groups (`[C]`) together and leaving async/generator/dynamic host boundaries (`[D]`) as thin adapters.
   - Profiled mode: `[A]` coarse loop, `[B]` non-loop leaf, `[C]` chatty leaf (coalesce), `[D]` async/dynamic boundary.
3. Run `migrate_advise` on `scan.json` to get the recommended migration unit, strategy, optimization levers, and starter `migrate.sexp` template. For string/byte outputs, declare `(return str-out)` or `(return bytes-out)`, `str-list`/`str-list-out` for a flat list of strings, or `(pair A B)` for exactly two values, so `alien-migrate` generates the zero-C output-buffer bridge automatically (zero `custom-als` required; see `docs/abi.md`, including `(unchanged-from ...)` and what stays unsupported).

## Phase 2: Choose Architecture and Mode

- Use **`alien-s`** (Typed Alien-S `.als`, zero GC, zero libc, zero C compiler, `1-12 KB` `.o`) by default for scanners, parsers, codecs, and numeric loops across Python, Node.js, and WebAssembly.
- Use **`alien-lib`** (hosted Pure-Alien `.aln --lib`) only when you need full Alien stdlib modules (`str`, `sjson`, maps/vectors, `c-bytes-view`).
- Pick the coarsest seam from `coalesce_seams[0]`:
  - **Parser / lexer / codec with chatty leaves:** use the **coalesced event-tape** pattern (one GIL-free Alien-S call writing fixed-width records into a tape buffer, materialized once in Typed Alien-S via `als-extra` + `custom-als`).
  - **Numeric / byte-scanning loop:** use portable `v128` SIMD primitives (`load-v128-u8`, `v128-splat-u8`, `v128-i8x16-eq`, `v128-u8x16-or`, `v128-extract-i32`, as in `examples/csv_simd_pilot/csv_tape.als`) with `(allow-fp-simd t)` over zero-copy slices so one `.als` file compiles to x86-64 SSE/AVX, AArch64 NEON, Apple Silicon, Win64 COFF, and Wasm32 SIMD128.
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

1. Run `migrate_verify` and require `mismatches == 0`.
2. Run `migrate_suite_parity` on the repository's real test suite under both `fallback=1` and `fallback=0`.
3. Optionally run `migrate_mutate` (if `alien-pit` is installed) and harden tests against any `survived_mutants`.

## Phase 5: Measure, Coalesce, Package, and Render

1. Run `migrate_bench` with interleaved rounds (`min`, `median`, `p95`, `CV%`).
2. If `alien_cv_pct > 10%`, increase `--rounds` / `--inner` before trusting medians.
3. If speedup `< 3.0x` on a coarse slice or host call reduction `< 50%`, coalesce further across the FFI boundary and repeat.
4. Run `migrate_scorecard` (with optional `svg_dir` for paired `390px` dark and light SVGs), `migrate_pack` for zero-C `.whl` or npm distribution, and `migrate_render` for read-only team review.

## Long Migrations: Use the Ledger

When the migration won't finish in one session, the ledger is the state, and
you shouldn't reconstruct it from notes. Run `migrate_plan` once and commit
`migration.sexp`, take work from `migrate_next`, and record it with
`migrate_accept`, which only accepts verify and bench receipts bound to the
current build. Start each later session with `migrate_status`, because drift
under an accepted slice means its proof is stale. See
`docs/migration-ledger.md` for the limits, starting with the scanner's
25-row cap.
