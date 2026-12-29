# alien-migrate Design Document

## 1. Status and Goals

`alien-migrate` is a 100% zero-C, multi-target tool for piecemeal migration of
existing codebases into [Alien](https://github.com/alienlang/alien), governed by
the mandatory
[Zero-C Rule](https://github.com/alienlang/alien/blob/main/AGENTS.md#zero-c-rule).

Core design goals:

- **Multi-target architecture (Python `abi3` and Node.js Node-API v8 implemented):**
  Every CLI command and manifest carries an explicit host target (`(target python)` /
  `--target python`, `(target node)` / `--target node` with aliases `js` and `ts`).
  Additional targets (Go, Rust, Swift, Kotlin) plug into the exact same manifest
  and CLI pipeline.
- **100% zero-C native bridges:** Every native extension (`_<slice>_alien.abi3.so`
  for Python, `_<slice>_alien.node` for Node.js), including custom structured
  object-graph adapters such as `tomli` Slice 2 (`(als-extra ...)` /
  `(custom-als ...)`), is compiled from Pure Typed Alien-S `.als` under
  `--allow-extern-c --allow-static-mut` and linked directly with bare `ld`.
  Zero `.c` files are generated, `cc` is never invoked, and neither `Python.h`
  nor `node_api.h` is required. Legacy `(c-extra ...)` / `(custom-c ...)` clauses
  fail closed at manifest parse time.
- **Piecemeal adoption without caller churn:** Teams migrate one hot function,
  submodule, or pipeline stage at a time behind a generated drop-in wrapper
  (`.py`/`.pyi` or `.js`/`.d.ts`) and environment-variable rollback toggle
  (`ALIEN_MIGRATE_FALLBACK=1`).
- **Honest end-to-end measurement:** Every gain is reported across the real
  host FFI boundary with interleaved `A,B / B,A` timing rounds, host call-count
  reduction, and peak host heap delta (`tracemalloc` on Python, V8 `heapUsed`
  on Node.js).
- **Read-only target-language views for reviewers:** Reviewers unfamiliar with
  S-expressions can inspect migrated `.aln` and `.als` slices rendered in
  Python or JavaScript while keeping `.aln`/`.als` as the single source of truth.

## 2. Five-Stage Migration Pipeline

- **Stage 1: Profile-Guided Seam Discovery (`src/am_scan.aln`):**
  - Python target: walks the target repository's AST and profiles a workload via
    `cProfile`, grading seams `[A]` through `[D]` and flagging chatty leaves.
  - Node.js target: uses Node.js's built-in V8 `inspector.Session` CPU profiler
    (zero npm dependencies) to rank hot JS functions by self CPU share.
- **Stage 2: Declarative Slice Manifest (`src/am_spec.aln`):**
  - Each migrated slice is described by a `migrate.sexp` file naming `target`
    (`python` or `node`), `mode` (`alien-s` zero-GC `.als` or `alien-lib` hosted
    `.aln`), Alien source path, optional `(als-extra "<file>.als")`, optimization
    level, `--verify-ir` setting, rollback env var, and typed `exports` (including
    optional `(custom-als "<sym>")` and `(py-sig ...)` / `(ts-sig ...)`).
  - Validates identifiers fail-closed and rejects legacy `(c-extra ...)` /
    `(custom-c ...)` under the Zero-C Rule.
- **Stage 3: Zero-C Native Bridge Generation and Build (`src/am_py_als_bridge.aln`, `src/am_node_als_bridge.aln`, `src/am_abi_check.aln`, `src/am_build.aln`):**
  - Supports **two Alien compilation modes** across Linux `x86-64`, Linux
    `aarch64`, and macOS Apple Silicon (`aarch64-apple-darwin`):
    - **`alien-s` (Typed Alien-S `.als`):** Compiles with
      `alien --alien-s --target <host-target> -O2 --hidden --header-size-t --verify-ir`
      (plus `--allow-fp-simd` when enabled). Zero GC, zero libc, `1-12 KB` `.o` objects.
    - **`alien-lib` (Hosted Pure Alien `.aln`):** Compiles with
      `alien --lib --target <host-target> --strict-c-abi --hidden --lib-prefix <name>_`
      (adding `--lib-tc=r15` on `x86-64-linux`). Automatic idempotent
      `<pfx>alien_lib_init()` and `<pfx>alien_last_error()` propagation.
  - **Two-object trust boundary and compile-time header ABI verification:** Pure
    computational kernels stay `--verify-ir`-certified in their own `.o` object,
    while generated host bridges and optional `(als-extra ...)` adapters compile
    separately under `--allow-extern-c --allow-static-mut`. Before linking,
    `src/am_abi_check.aln` parses `<slice>.h` and verifies symbol ownership,
    expanded C arity, exact parameter/return types, and reserved CPython `abi3`
    or Node-API symbol collisions (handling structs, function-pointer returns,
    callback parameters, and comma-separated globals).
  - **Python `abi3` target (`src/am_py_als_bridge.aln`, `src/am_py_bridge.aln`):**
    - Emits `<slice>_pybridge.als` targeting CPython 3.11+ Stable Limited API
      (`PYTHON_ABI_VERSION = 3`, `_<slice>_alien.abi3.so`) and links directly via
      `ld -shared` (Linux) or `ld -dylib -arch arm64 -platform_version macos 14.0 <sdk-ver> -syslibroot <sdk> -undefined dynamic_lookup -lSystem` (macOS).
    - Strict GIL-enabled LP64 `.abi3.so` gating (fails closed on free-threaded builds).
    - Zero-copy `PyObject_GetBuffer` with strict 1D C-contiguity, format, and
      8-byte alignment checks, nested LIFO `PyBuffer_Release`, exact
      `PyUnicode_Type`/`PyType_IsSubtype` parameter-named `TypeError` checks, and
      exact `PyBytes_Type` GIL-release guards.
    - Stages and smoke-imports in a private directory under the output path's
      nearest existing writable ancestor, preflights destination directory/package
      (`__init__.*`) conflicts and bytecode cache writability (covering both local
      `__pycache__` and `PYTHONPYCACHEPREFIX` across symlinked paths), publishes via
      temporary copies and `os.replace`, unlinks stale `.pyc` and sibling `.so`/`.dylib`
      files cleanly, and re-verifies destination import resolution.
  - **Node.js Node-API v8 target (`src/am_node_als_bridge.aln`, `src/am_node_bridge.aln`):**
    - Emits `<slice>_nodebridge.als` exporting `node_api_module_get_api_version_v1 -> 8`
      and `napi_register_module_v1(env, exports)` (requiring zero static constructors),
      verifies declared `(custom-als ...)` symbols exist in `als-extra.o` before linking,
      and links directly via bare `ld` (`-z now` on Linux) into `_<slice>_alien.node`.
    - Supports zero-copy `Buffer`/`Uint8Array`/`Int8Array` (`bytes`, rejecting
      `DataView`/`Uint16Array`/`Float64Array`), `Float64Array` (`f64-slice`), and
      `BigInt64Array` (`i64-slice`), strict exact arity checking, exact safe-integer
      `number`/`bigint` input validation (`RangeError` on fractions, `NaN`, `Inf`, or
      out-of-range values), lossless `i64` returns (`number` within
      `+/-Number.MAX_SAFE_INTEGER`, `bigint` outside), and `(als-extra ...)` /
      `(custom-als ...)` custom N-API entrypoints.
    - Preflights ESM (`"type": "module"`) package boundaries before touching `out-dir`,
      uses exclusive randomized temp files with rollback on failure, emits `<mod>.js`,
      `<mod>.d.ts`, `<mod>.render.js`, and `build_receipt.json`, and validates syntax
      with `node --check` and live `require()` smoke imports.
- **Stage 4: Target-Language Readability Views (`src/am_render.aln`):**
  - Renders `.aln` and `.als` files to Python (`compile()`-verified) or JavaScript
    (`alien-render --lang js`, `node --check`-verified) as read-only review views.
- **Stage 5: Differential Verification and Gains Scorecards (`src/am_verify.aln`, `src/am_bench.aln`):**
  - Differential fuzzers for both Python and Node.js check edge cases, NaN bit
    parity, mutable buffer mutations, and exact exception parity.
  - Interleaved `A,B / B,A` benchmarks emit unified receipt JSON combined by `scorecard`.

## 3. Honest Non-Goals and Current Scope

- **Not a blind AST transpiler:** Slices are selected via `scan` and authored
  idiomatically in `.aln` or `.als`.
- **Chatty per-item FFI does not win:** Crossing Python or V8 N-API thousands
  of times for short strings or tiny helpers yields modest gains (`1.10x` on
  `tomli` Slice 1, `0.68x-0.96x` on short V8 strings where N-API copies UTF-16).
  Coalescing whole loops or operating on zero-copy `Py_buffer`/`TypedArray` views
  or coarse documents (`2.21x-109.78x` across migrated Python targets vs
  pure-Python baselines -- `10.24x-10.90x` on `tomli` Slice 2 and up to
  `109.78x` on `math_stats` -- and `1.79x-1.99x` on 64 KB HTML and `Buffer`
  workloads in Node.js) is where large wins materialize.
- **CI coverage:** GitHub Actions CI is configured to run the full test suite with
  `CC=/nonexistent/cc` across Linux `x86-64`, Linux `aarch64`, and macOS Apple
  Silicon (`aarch64-apple-darwin`). Windows COFF `abi3`/N-API linking and
  `pyproject.toml`/npm wheel packaging remain future extensions.
