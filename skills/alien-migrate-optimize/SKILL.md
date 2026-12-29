---
name: alien-migrate-optimize
description: Convert hot Python and Node.js modules to Alien slices and iteratively optimize them with profile-guided coalescing, differential verification, and interleaved A/B benchmarking via alien-migrate MCP tools or CLI.
---

# Alien Migrate and Optimize Playbook

Use this skill whenever migrating code to Alien or optimizing an existing
`alien-migrate` slice. Always pair conversion with measurement-driven
optimization: never port blindly, never skip differential verification, and
never claim a speedup without an interleaved A/B JSON receipt.

## Tool Mapping (MCP or CLI)

- Scan: MCP `migrate_scan` or `alien-migrate scan --repo <dir> --workload <code> --json scan.json`
- Advise: MCP `migrate_advise` or `alien-migrate advise --scan scan.json [--bench bench.json]`
- Build: MCP `migrate_build` or `alien-migrate build --spec migrate.sexp --out <out>`
- Verify: MCP `migrate_verify` or `alien-migrate verify --spec migrate.sexp --out <out> --ref <mod>`
- Suite parity: MCP `migrate_suite_parity` or `alien-migrate parity --dir <repo> --fallback-env ALIEN_MIGRATE_FALLBACK --cmd "<test>"`
- Mutate: MCP `migrate_mutate` or `alien-migrate mutate --target <file.als|file.aln> --test-cmd "<test>" [--build-cmd "<build>"] [--kinds boundary,cond_neg] [--min-score 8000]`
- Bench: MCP `migrate_bench` or `alien-migrate bench --setup <s> --baseline-stmt <b> --alien-stmt <a> --json bench.json`
- Scorecard: MCP `migrate_scorecard` or `alien-migrate scorecard --inputs a.json,b.json`
- Render review view: MCP `migrate_render` or `alien-migrate render --file <src.als|src.aln> --target python`
- Playbook lookup: MCP `migrate_playbook` (topics: `overview`, `manifest`, `alien-s`, `alien-lib`, `event-tape`, `optimize-loop`)

## Phase 1: Profile and Discover Seams

1. Run `migrate_scan` on a real, representative workload (avoid toy 1-call snippets).
2. Read the JSON receipt:
   - Grade `[A]`: coarse loop seam (strongest slice candidate).
   - Grade `[B]`: simple non-loop leaf.
   - Grade `[C]`: chatty leaf (`>= 200` calls and `< 4.0 us/call` self CPU). Do NOT port as an isolated host-to-Alien call.
   - Grade `[D]`: async, generator, or dynamic (`eval`/`exec`/`getattr`/`setattr`). Keep in host runtime.
3. Run `migrate_advise` on `scan.json` to get the recommended seam, strategy, optimization levers, and starter `migrate.sexp` template.

## Phase 2: Choose Architecture and Mode

- Use **`alien-s`** (Typed Alien-S `.als`, zero GC, zero libc, zero C compiler, `1-12 KB` `.o`) by default for scanners, parsers, codecs, and numeric loops.
- Use **`alien-lib`** (hosted Pure-Alien `.aln --lib`) only when you need full Alien stdlib modules (`str`, `sjson`, maps/vectors, `c-bytes-view`).
- Pick the coarsest seam from `coalesce_seams[0]`:
  - **Parser / lexer / codec with chatty leaves:** use the **coalesced event-tape** pattern (one GIL-free Alien-S call writing fixed-width records into a tape buffer, materialized once in Typed Alien-S via `als-extra` + `custom-als`).
  - **Numeric / vector loop:** use zero-copy `f64-slice` / `i64-slice` over `array('d')` / `array('q')` / NumPy / TypedArray buffers with `(allow-fp-simd t)`.
  - **General coarse loop:** hoist the full enclosing loop across the FFI boundary.

## Phase 3: Implement and Build

1. Write `migrate.sexp` with:
   - Explicit `(target python)` or `(target node)`, `(mode alien-s|alien-lib)`, `(opt "-O2")`, `(verify-ir t)`.
   - `(fallback-env "ALIEN_MIGRATE_FALLBACK")` so rollback always works.
   - `(gil-release t)` only on pure functions with immutable buffers (rejected automatically on `mut-*` buffers).
   - Non-underscore ASCII identifiers that avoid host and C keywords.
2. Keep `.als` / `.aln` as the single canonical source of truth.
3. Build with `migrate_build`. Fix any `--verify-ir` or header ABI check errors before proceeding.
   - Known compiler note: avoid variable-indexed reads on `(local-buf ...)` inside framed Typed Alien-S functions that call `call-leaf`; pass a caller-owned scratch slice instead.
   - Use an explicit iterative stack buffer for deeply nested parsers to stay safe on 1 MiB worker threads.

## Phase 4: Differential Equivalence and Suite Parity

1. Run `migrate_verify` with at least 200 fuzz cases (unless the slice uses `custom-als`, in which case run a domain corpus harness covering valid + invalid inputs).
2. Require **0 mismatches** across all semantic cliffs:
   - Integer widths (61-bit fixnum in `alien-lib`, 64-bit C ABI, `OverflowError` for out-of-range Python ints).
   - Truthiness (`0`, `""`, `b""` vs Alien `nil`).
   - UTF-8 bytes vs Unicode codepoints (ASCII fast path + non-ASCII fallback).
   - Float `NaN`, `-0.0`, `Inf`, `-Inf`, and in-place mutable buffers.
   - Exact exception types (`ValueError`, `RuntimeError`, `OverflowError`).
3. Run `migrate_suite_parity` with the repository's real test command and require exit code 0 under both `ALIEN_MIGRATE_FALLBACK=1` and `ALIEN_MIGRATE_FALLBACK=0`.

## Phase 4.5: Mutation Gate (`alien-pit`)

1. After `migrate_verify` and `migrate_suite_parity` pass, run `migrate_mutate` (or `alien-migrate mutate`) on the migrated `.als` or `.aln` slice to verify test strength and uncover redundant or dead logic:
   - For Typed Alien-S (`.als`): pass `--build-cmd` (rebuilding the slice with `alien-migrate build`) and `--test-cmd` (running the slice's verification tests), without `--schemata`. Use `--kinds boundary,cond_neg` for the fast gate (or add `arith` for deeper numeric coverage).
   - For hosted Pure-Alien (`.aln`): pass `--test-cmd` (and `--build-cmd` when compiled); `--schemata` is auto-enabled when requested or supported via `pit-active-id`.
   - Enforce a mutation threshold such as `min_score: 8000` (80.00% bps) and require `meets_threshold == true`.
2. Inspect every entry in `survived_mutants` (`fn`, `line`, `orig -> repl`, `repro_hint`):
   - **Missing test coverage:** add targeted edge-case tests (boundary lengths, empty inputs, unequal slices, error branches) and re-run `migrate_mutate` with the mutant's `repro_hint` (`--lines L --kinds K`) until killed.
   - **Dead or redundant branch in the slice:** simplify the `.als`/`.aln` code so the hot loop stays lean, then re-verify (`migrate_verify` + `migrate_suite_parity`) and re-run `migrate_mutate`.
   - **Genuine equivalent mutant:** document or annotate with `; pit:ignore[<kind>]` only when mathematically invariant.

## Phase 5: Benchmark and Iterative Optimize Loop

1. Run `migrate_bench` (minimum 7 rounds, 50 inner iterations; increase for sub-millisecond slices) and save `bench.json`.
2. Call `migrate_advise` with both `scan.json` and `bench.json`.
3. Check the acceptance gates:
   - `verify_mismatches == 0`
   - `suite_parity_required == true`
   - `speedup_x >= 3.0` for coarse seams (and `call_reduction_pct >= 50.0`)
   - `alien_cv_pct <= 10.0` (if higher, increase `rounds`/`inner` before trusting medians)
4. If below target, apply the top lever and loop back to Phase 3:
   - Low `call_reduction_pct`: coalesce chatty leaves with their caller loop.
   - Low `mem_reduction_pct`: move intermediate host dicts/lists/strings into Alien scratch slices or a flat event tape.
   - Numeric loop slower than expected: confirm zero-copy `array('d')`/`memoryview`, `(allow-fp-simd t)`, and `(opt "-O2")`.
   - Contended multi-threaded Python caller: enable `(gil-release t)` on immutable inputs.

## Phase 6: Scorecard and Readability Review

1. Run `migrate_scorecard` across all slice receipts (optionally enforcing `min_speedup`).
2. Run `migrate_render` on every `.als` and `.aln` slice to produce read-only review views verified by host syntax checks.
3. Report relative gains first (`Nx faster`, `% less wall time`, `% fewer calls`, `% lower peak heap`), plus test parity counts and any remaining fallback paths.
