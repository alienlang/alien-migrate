# Changelog

All notable changes to `alien-migrate` are documented in this file by date (`America/Los_Angeles`, matching `alienlang/alien/docs/changelog/`).

## Unreleased

## 2026-12-30

- **v0.6.0 -- Static leaf-first gradual wholesale migration waves, generated zero-C `bytes-out`/`str-out` return ABI, `codec_simd_pilot`, Python wheelhouse assembly, and `doctor` preflight:**
  - Upgraded `scan` and MCP `migrate_scan` to default to zero-execution static bottom-up leaf-first call-graph analysis (`--static`, or whenever `--workload` is omitted) across Python (`ast`) and Node/JS/TS, computing Tarjan SCC mutual-recursion cycles and bottom-up topological migration waves (`Wave 0` pure leaves first), integrated with `advise` (`leaf-first-wholesale-wave` strategy).
  - Added generated zero-C `bytes-out` and `str-out` variable-length return ABI across `migrate.sexp`, compile-time header ABI verification, CPython `abi3` (`PyBytes_FromStringAndSize` / `PyUnicode_FromStringAndSize` + `PyMem_Calloc` retry), Node-API v8 (`napi_create_buffer_copy` / `napi_create_string_utf8` with RFC 3629 UTF-8 validation and `calloc` retry), and Wasm32 (`TextDecoder(..., { fatal: true, ignoreBOM: true })`), eliminating hand-written `custom-als` bridges for string/byte kernels.
  - Shipped single-source 3-target `v128` SIMD Base64 + RFC 3986 percent-encoding pilot (`examples/codec_simd_pilot/` with **zero `custom-als` bridge code**): **6.03x** over Python `urllib.parse.quote_from_bytes` (`-72.0%` peak heap), **3.14x** over V8 JS (`-96.7%` V8 heapUsed), and **1.17x** in WebAssembly (`4.2 KiB` standalone `.wasm`, `-96.6%` V8 heapUsed), plus paired dark/light SVGs.
  - Added `alien-migrate pack --assemble-py <w1,w2,...>` (CLI + MCP `migrate_pack` `assemble_py`) verifying ZIP structure/CRCs, `WHEEL`/`METADATA` schemas, `RECORD` SHA-256/sizes, embedded `.dist-info/alien_migrate_receipt.json`, ELF/Mach-O/PE binary headers, and cryptographic `.py`/`.pyi` wrapper parity without executing wheel code while emitting `wheelhouse_receipt.json` and static PEP 503 `index.html`; wired into `.github/workflows/reusable-pack.yml` plus live `reusable-pack-smoke.yml`.
  - Bumped `ALIEN_REV` to `4060d65450e1b006b1444548b70c2ed17afd9962` with static Win64 COFF `extern-c` + `--export-dll` verification, added `alien-migrate doctor` (CLI + 13th MCP tool `migrate_doctor`), and modularized `src/am_build.aln` into `src/am_build.aln` + `src/am_build_link.aln` (`223` offline zero-C tests). Note: manifests now reject duplicate non-custom `c-name` values, as a new restriction that keeps generated kernels distinct; `custom-als` entrypoints may still alias a kernel.
- **v0.5.0 -- Extended zero-copy numeric/SIMD ABI, `vec_f32_simd_pilot`, multi-platform npm bundle assembly, and parity test scaffolding:**
  - Added `i32`, `u32`, `f32`, `f32-slice`, and `mut-f32-slice` across `migrate.sexp`, compile-time header ABI verification, all three zero-C bridges (CPython `abi3`, Node-API v8, Wasm32), and differential fuzzing, with strict range/type/overlap checks.
  - Added single-source 3-target `v128` `f32x4` SIMD embedding pilot (`examples/vec_f32_simd_pilot/`: `cosine_sim_f32`, `saxpy_f32`, `quantize_u8_f32`): **355.40x** over pure Python `array('f')`, **5.19x** over V8 `Float32Array` (`91.4%` less V8 heapUsed), and **2.87x** in WebAssembly (`2.9 KiB` `.wasm`), plus Win64 COFF `--export-dll` verification and paired dark/light SVGs.
  - Added `alien-migrate pack --assemble-npm <d1,d2,...>` (and MCP `migrate_pack` `assemble_npm`) to assemble verified per-platform Node prebuild directories into a publish-ready multi-platform npm bundle with real `optionalDependencies` and SHA-256 `assembly_receipt.json`, plus `.github/workflows/reusable-pack.yml`.
  - Added `alien-migrate init --with-tests` (and MCP `migrate_init` `with_tests`) scaffolding runnable `unittest`/`pytest` and `node:test` parity suites across Python, Node CJS/ESM, and Wasm, plus stdout-error regression tests and live `alien-pit` stub gate tests (`184` offline zero-C tests).

## 2026-12-29

- **v0.4.0 -- Windows host portability, MCP server, seam advisor, mutation gate, 3-target SIMD CSV pilot, and 5-target `pack --matrix`:**
  - Added Windows path/`PATH`/`.exe`/`.pyd`/`win_amd64` portability helpers with fail-closed native Windows `python`/`node` build guard while supporting `--target wasm` and Win64 COFF kernel cross-compilation via `pack --matrix`.
  - Added precompiled zero-eval Python benchmark loop with `min`/`p95`/`CV%` stability stats, 12-tool Pure-Alien stdio JSON-RPC 2.0 MCP server (`src/am_mcp.aln`), deterministic seam advisor (`src/am_advise.aln`), Agent Skill (`skills/alien-migrate-optimize/SKILL.md`), and optional `alien-pit` mutation gate (`src/am_mutate.aln`).
  - Shipped single-source 3-target `v128` SIMD RFC-4180 CSV pilot (`examples/csv_simd_pilot/`: **9.12x** Python, **6.95x** Node, **4.88x** Wasm `3.4 KiB`), generated-wrapper mutable-buffer overlap rejection across all 3 targets, compiler-order transitive `.aln`/`.als` import hashing, and atomic 5-target `pack --matrix` with backup-preserving rollback.
- **v0.3.0 -- `v128` SIMD, zero-C WebAssembly target, Node TOML pilot, `init`, `pack`, and mobile SVGs:**
  - Added `--target wasm` with a Pure-Alien zero-C Wasm32 static linker (`src/am_wasm_link.aln`, zero `wasm-ld`) and `alien-ir-verify --verify-wasm-fs` certification.
  - Added `toml_node_alien` sharing `tomli_tape.als` with Python (`711/711` BurntSushi reference-filtered parity, `-92.7%` V8 heapUsed), `init` slice scaffolding, zero-C `pack` (`cp311-abi3` wheels + dual CJS/ESM Node + Wasm npm packages), and paired 390px dark/light SVG scorecards (`docs/assets/`).
- **v0.2.0 -- 100% Zero-C CPython `abi3` and Node-API v8 bridges:**
  - Replaced C compiler shims with Pure Typed Alien-S CPython `abi3` (`src/am_py_als_bridge.aln`) and Node-API v8 (`src/am_node_als_bridge.aln`) bridges linked directly via `ld` (`CC=/nonexistent/cc`), plus `pallets/markupsafe` and `component/escape-html` pilots.

## 2026-12-27

- Initial `alien-migrate` prototype: profile-guided Python seam discovery (`scan`), manifest validation (`migrate.sexp`), differential equivalence fuzzing (`verify`), interleaved A/B benchmarking (`bench`), cumulative scorecards (`scorecard`), and the `hukkin/tomli` Python migration pilot (**10.51x** speedup, `99.9%` fewer Python calls).
- Added visual SVG performance summary charts, `Makefile` `build`/`install` targets compiling `src/cli.aln` to a standalone native binary (`build/alien-migrate`), and symlink-aware `PATH`/FHS toolchain auto-detection.
