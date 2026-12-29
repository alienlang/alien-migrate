# Multi-Level Axis Evaluation of `alien-migrate`

All scores below were measured live on macOS Apple Silicon (`aarch64-apple-darwin`,
Python 3.13.18 standalone, Alien `-O2`, 100% zero-C with `CC=/nonexistent/cc`)
via `tools/axis_eval.aln` (`make ALIEN_DIR=../alien eval-axes`).

## Overall Summary

- Current (v0.2.0 zero-C base + MCP server + Agent Skill + `alien-pit` mutation gate): **2079.00 / 2400** (`86.6%`, Grade **A**)
  - Note: combining with the zero-`eval` / `p95` / `CV%` benchmark rigor upgrade raises `L3.3` from `68.0` to `88.0` (**2099.00 / 2400**, `87.5%`).
- Live measured speedups (zero-C abi3 builds):
  - `examples/math_stats` `dot_f64` (16K float64, zero-GC `.als`): **41.87x** (`1,368 B` `.o`)
  - `examples/text_codec` `hash_bytes_view` (72 KB bytes, hosted `.aln --lib`): **17.22x** (`121,224 B` `.so`)
  - `hukkin/tomli` Slice 2 (4 KB official `data.toml`): **17.88x** (`8,736 B` `.o`, `-99.8%` host calls, `-41.5%` peak heap)
- Live `alien-pit` mutation gate (`make ALIEN_DIR=../alien test-pit`): `2/2` killed (`100.00%` / `10000 bps`, `0` survived, `0` unviable) on `examples/math_stats/stats_s.als` (`sum_bytes`, `boundary,cond_neg`), and `2/2` killed (`100.00%`) on Pure-Alien `.aln` in `tests/run_tests.aln`.

## Level Breakdown (6 Levels x 4 Axes, 400 pts per Level)

- **L1 Seam Discovery & Profiling: 344.00 / 400 (86.0%, Grade A)**
  - `L1.1` AST + cProfile/V8 seam accuracy: `78.0 / 100` (gap: no call-graph edges or per-function `tracemalloc` yet)
  - `L1.2` Chatty-leaf & coalescing detection: `90.0 / 100`
  - `L1.3` Optimization advisor (`src/am_advise.aln`): `92.0 / 100`
  - `L1.4` Workload isolation & target breadth: `84.0 / 100` (Python `cProfile` + Node.js V8 inspector)
- **L2 Build, Portability & Bridge Codegen: 352.00 / 400 (88.0%, Grade A)**
  - `L2.1` Cross-platform zero-C host support: `92.0 / 100` (100% zero-C abi3 + N-API across Linux x86-64, Linux ARM64, Darwin ARM64; gap: Windows COFF)
  - `L2.2` Object compactness & build readiness: `90.0 / 100` (`math_stats .o=1,368 B`, `text_codec .so=121,224 B`; gap: no incremental cache)
  - `L2.3` ABI safety & type expressiveness: `78.0 / 100` (zero-C abi3/N-API + header ABI check + GIL guard; gap: no `f32-slice`/`i32-slice` or struct returns)
  - `L2.4` Fail-closed manifest validation: `92.0 / 100`
- **L3 Runtime Speedup, Memory & FFI Efficiency: 360.00 / 400 (90.0%, Grade S)**
  - `L3.1` Micro-kernel speedup (`dot_16k=41.87x`, `hash_72k=17.22x`): `100.0 / 100`
  - `L3.2` Real OSS pilot speedup (`tomli S2=17.88x`): `100.0 / 100`
  - `L3.3` Bench rigor & statistical stability: `68.0 / 100` (`88.0 / 100` with zero-`eval` callable loop + p95/CV%; gap: no native RSS tracking)
  - `L3.4` Scorecard integrity & consistency: `92.0 / 100`
- **L4 Verification, Semantic Cliffs & Repo Hygiene: 374.00 / 400 (93.5%, Grade S)**
  - `L4.1` Diff cliff fuzzing & suite parity CLI/MCP wiring: `92.0 / 100`
  - `L4.2` Formal `--verify-ir` coverage: `90.0 / 100`
  - `L4.3` Repo gate hygiene (ASCII/FMT/LOC): `94.0 / 100`
  - `L4.4` Mutation testing & negative controls (`run_tests.aln` + `test_mcp.aln` + live `alien-pit` `.als` gate `2/2` killed, `10000 bps`): `98.0 / 100`
- **L5 Readability Views & Multi-Target Extensibility: 271.00 / 400 (67.8%, Grade C)**
  - `L5.1` Readability views (`.aln` + `.als`): `86.0 / 100` (gap: `.als` render is Python-only)
  - `L5.2` Multi-target implementation depth: `50.0 / 100` (2 of 8 planned targets implemented: Python abi3 + Node.js N-API; headroom: Go/Rust/WASM)
  - `L5.3` Packaging & wheel distribution: `45.0 / 100` (native CLI `make install` + 3-platform releases ready; gap: no PEP 517 `pyproject.toml` backend)
  - `L5.4` Docs & pilot reproducibility: `90.0 / 100`
- **L6 Agent / LLM Convert + Optimize Readiness: 378.00 / 400 (94.5%, Grade S)**
  - `L6.1` Pure-Alien MCP server (`alien-migrate mcp`, 10 tools incl. `migrate_mutate`, `6,836` schema chars): `96.0 / 100`
  - `L6.2` Agent Skill template (`skills/alien-migrate-optimize/SKILL.md` incl. Phase 4.5 mutation gate) & 2 MCP prompts: `96.0 / 100`
  - `L6.3` Automated optimizer advisor (`migrate_advise` + `migrate_playbook`): `90.0 / 100`
  - `L6.4` Closed-loop agent workflow (`scan -> advise -> build -> verify -> parity -> mutate -> bench -> coalesce -> scorecard -> render`): `96.0 / 100`

## Prioritized Next Improvement Opportunities

1. **Multi-target expansion (`L5.2`, `50 -> 85+`):** Add Go cgo, Rust FFI, and WASM targets sharing `am_spec` and the `scan`/`advise`/`build`/`verify`/`mutate`/`bench` workflow.
2. **PEP 517 wheel packaging (`L5.3`, `45 -> 85+`):** Add a thin build backend / `pyproject.toml` generator so migrated Python slices can be distributed as standard wheels without requiring end users to install Alien.
3. **Bridge type expressiveness (`L2.3`, `78 -> 95`):** Support `f32-slice`, `i32-slice`, `bytes` return values, and flat struct returns in `src/am_spec.aln` and `src/am_py_als_bridge.aln`.
4. **Scanner call-graph & allocation profiling (`L1.1`, `78 -> 95`):** Capture `cProfile` parent-child edges to auto-suggest exact coalescing groups and add per-function `tracemalloc` snapshots.
5. **Native RSS & incremental build cache (`L3.3` & `L2.2`):** Record process RSS delta (`resource.getrusage`) alongside `tracemalloc` in `am_bench.aln` and hash spec+source+toolchain to skip redundant rebuilds.
6. **Upstream `.als` multi-target rendering & Windows COFF (`L5.1` & `L2.1`):** Upstream Typed Alien-S `.als` rendering into `alienlang/alien` `tools/render/` and add Windows x86-64 COFF support in `src/am_build.aln`.
