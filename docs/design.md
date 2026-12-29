# alien-migrate Design Document

## 1. Status and Goals

`alien-migrate` is a multi-target tool for piecemeal migration of
existing codebases into [Alien](https://github.com/alienlang/alien).

Core design goals:

- **Multi-target architecture, Python first:** Every CLI command and manifest
  carries an explicit host target (`(target python)` / `--target python`).
  Python is the first implemented target because it combines very high
  pure-code speedup headroom (`10x-70x+`) with clean C-API extension loading.
  Future targets (TypeScript/Node N-API, Go cgo, Rust/C++ C-ABI, Swift/Kotlin)
  can add target-specific bridge/scan/bench modules without changing the
  manifest model or workflow.
- **Piecemeal adoption without caller churn:** Teams migrate one hot function,
  submodule, or pipeline stage at a time behind a generated drop-in module
  wrapper, type stub, and environment-variable rollback toggle
  (`ALIEN_MIGRATE_FALLBACK=1`).
- **Honest end-to-end measurement:** Every gain is reported across the real
  host FFI boundary with interleaved `A,B / B,A` timing rounds, host call-count
  reduction, and peak host heap delta.
- **Read-only target-language views for reviewers:** Reviewers unfamiliar with
  S-expressions can inspect migrated `.aln` and `.als` slices rendered in
  familiar target syntax while keeping `.aln`/`.als` as the single source of
  truth.

## 2. Five-Stage Migration Pipeline

- **Stage 1: Profile-Guided Seam Discovery (`src/am_scan.aln`):**
  - Walks the target repository's AST to collect function LOC, loop presence,
    parameter counts, annotations, and dynamic/async/generator flags.
  - Profiles a real workload via `cProfile`, separating pure host time inside
    the repo from external/native C extension time.
  - Assigns each hot function a seam grade (`[A]` coarse loop, `[B]` simple
    leaf, `[C]` chatty leaf with `>= 200` calls and `< 4.0 us/call` CPU time,
    `[D]` async/generator/dynamic) and ranks coarse coalescing seams separately.
- **Stage 2: Declarative Slice Manifest (`src/am_spec.aln`):**
  - Each migrated slice is described by a small `migrate.sexp` file naming
    `target`, compilation `mode` (`alien-s` zero-GC `.als` vs `alien-lib`
    hosted `.aln`), Alien source path, optimization level, `--verify-ir`
    setting, rollback env var, and typed `exports`.
  - Validates identifiers fail-closed (rejecting leading underscores, duplicate
    parameters, unsupported types, and unimplemented targets).
- **Stage 3: Native Bridge Generation and Build (`src/am_py_als_bridge.aln`, `src/am_py_bridge.aln`, `src/am_build.aln`):**
  - Supports **two Alien compilation modes** from one toolchain:
    - **`alien-s` (Typed Alien-S `.als`):** Compiles for the detected host target (`x86-64-linux`, `aarch64-linux`, or `aarch64-apple-darwin`) with
      `alien --alien-s --target <host-target> -O2 --hidden --header-size-t --verify-ir`
      (plus `--allow-fp-simd` when enabled). Zero GC, zero libc, zero lifecycle
      init, `1-12 KB` `.o` objects.
    - **`alien-lib` (Hosted Pure Alien `.aln`):** Compiles for the detected host target with
      `alien --lib --target <host-target> --strict-c-abi --hidden --lib-prefix <name>_`
      (adding `--lib-tc=r15` on `x86-64-linux`).
      Full Alien stdlib, `export-c`, zero-copy `c-bytes-view` / `c-mut-bytes`,
      automatic idempotent `<pfx>alien_lib_init()` in `PyInit_<mod>`, and
      `<pfx>alien_last_error()` propagation to Python `RuntimeError`.
  - **Zero-C Pure Typed Alien-S `abi3` Bridge (Default for all standard slices):**
    - Emits `<slice>_pybridge.als` targeting CPython's Stable Limited API (`PYTHON_ABI_VERSION = 3`, `_<slice>_alien.abi3.so`), compiles it with `alien --alien-s --allow-extern-c --allow-static-mut` into `<slice>_pybridge.o`, and links `<slice>.o` + `<slice>_pybridge.o` directly with `ld -shared` (Linux) or `ld -dylib -arch arm64 -platform_version macos 14.0 <sdk-ver> -syslibroot <sdk> -undefined dynamic_lookup -lSystem` (macOS Apple Silicon) with **zero `.c` files, zero `cc`, and zero `Python.h`**.
    - **Two-object trust boundary and compile-time header ABI verification:** Pure computational kernels remain `--verify-ir`-certified `.o` objects, while host CPython `abi3` shims compile separately under `--allow-extern-c --allow-static-mut`. Before linking, `src/am_abi_check.aln` parses the compiler-emitted `<slice>.h` header and verifies every manifest export's symbol ownership, expanded C parameter count, exact C parameter types (including `const` vs writable `mut-*` and element widths), and exact return type (for `alien-s`, `bool` maps to 64-bit `int64_t` with `!= 0` truthiness; for `alien-lib`, `bool` matches C `bool`).
    - Zero-copy `PyObject_GetBuffer` with strict 1D C-contiguity (`PyBuffer_IsContiguous`), native format (`d` for float64, `q`/`l` for int64, `B`/`b`/`c` for bytes, reading NUL-terminated format bytes without over-reads), and 8-byte pointer alignment checks, plus structured nested `alloca-fixed` LIFO `PyBuffer_Release` cleanup on every path. Builds stage and smoke-import in an isolated temporary directory under the output path's nearest existing writable ancestor, preflight destination conflicts and module shadowing, publish files via temporary copies and `os.replace` (invalidating stale `__pycache__` entries), remove stale sibling `_<slice>_alien.*.so` / `.dylib` binaries last, and verify destination import resolution.
    - Stable `abi3` UTF-8 extraction via `PyUnicode_AsUTF8AndSize` for `str`.
    - Strict ABI fail-closed gating: the zero-C `abi3` bridge requires GIL-enabled 64-bit CPython 3.11+ with `.abi3.so` support and fails closed before creating output directories on unsupported ABIs (such as free-threaded `Py_GIL_DISABLED` builds).
    - Opt-in GIL release (`(gil-release t)`, default `nil`) rejected for writable `mut-*` parameters and dynamically guarded by exact `ob_type == &PyBytes_Type` checks (via `extern-data` PIC GOT load) before calling `PyEval_SaveThread`/`PyEval_RestoreThread`.
    - Portable `static-data :ro (c-struct ...)` init pointer tables (`static-addr` + `leaf-addr`) populating writable `static-buf` `PyModuleDef`/`PyMethodDef` tables inside `PyInit__<slice>_alien` (working identically on ELF64 x86-64/AArch64 and Apple Mach-O64).
    - Optional `(c-extra ...)` and `(custom-c ...)` escape hatch (`src/am_py_bridge.aln`) retained for coalesced structured event-tape slices (such as `examples/tomli_pilot/slice2.sexp`) where Alien-S parses an entire document in one GIL-free call and a custom C materializer constructs host objects via `Python.h` + `cc`.
  - Emits `<mod>.py` (with co-located `.so` loading and `ALIEN_MIGRATE_FALLBACK=1` rollback), `<mod>.pyi`
    (PEP 484 positional-only `/` type stub), `<mod>.render.py`, and `build_receipt.json`, then
    checks syntax with `compile(..., 'exec')` and smoke-imports the compiled `.so`.
- **Stage 4: Target-Language Readability Views (`src/am_render.aln`):**
  - For `.aln` files: invokes `alien-render --lang <target>` directly across
    Alien's supported languages (`py`, `ts`, `js`, `rust`, `go`, `cpp`,
    `swift`, `kotlin`, `erl`).
  - For Typed Alien-S `.als` files with `--target python`: parses `.als` forms
    directly and emits clean, `compile(..., 'exec')`-verified Python 3.12+ views mapping
    `let*`, `while`, `if`/`cond`, `set!`, `put!`, `load-f64`, `put-f64!`, and
    `call-leaf` into idiomatic Python statements.
  - **Single-source-of-truth invariant:** Rendered views are strictly
    read-only review artifacts. Developers who want editable non-S-expression
    Alien syntax should use bidirectional Alien-H (`alien-surface`).
  - **Upstreaming note:** General `.als` rendering support (3-element typed
    `let*` bindings, `while`, `set!`, `return`, `call-leaf`) belongs upstream
    in `alienlang/alien`'s `tools/render/` once stabilized across targets.
- **Stage 5: Differential Verification and Gains Scorecards (`src/am_verify.aln`, `src/am_bench.aln`):**
  - Runs edge-case plus randomized differential fuzzing against the original
    reference module across the five common Python-to-Alien semantic cliffs:
    - Integer width (61-bit Alien fixnum vs 64-bit C ABI vs unbounded Python `int`, raising `OverflowError` instead of silent truncation).
    - Truthiness (`0`, `False`, `""`, `b""` vs Alien `nil`-only falsiness).
    - UTF-8 byte length vs Unicode codepoint length (non-ASCII Latin, CJK, 4-byte emoji, control bytes).
    - Floating-point `NaN`, `-0.0`, `Inf`, `-Inf`, and mutable-buffer elementwise parity.
    - Exact exception-class parity (`ValueError`, `RuntimeError`, `OverflowError`).
  - Benchmarks run interleaved `A,B / B,A` rounds after verifying identical
    return values, measuring median wall time, `tracemalloc` peak memory, and
    `cProfile` call counts, and combining slice receipts via `scorecard`.

## 3. Honest Non-Goals and Current Limitations

- **Not a blind AST transpiler:** Arbitrary dynamic Python (metaclasses,
  monkey-patching, ORM/framework callbacks) is not mechanically transpiled.
  Slices are chosen via `scan` and written idiomatically in `.aln` or `.als`.
- **Chatty per-item FFI does not win:** Crossing any native boundary thousands
  of times for 200 ns of work yields modest gains (`1.10x` in `tomli` Slice 1).
  Coalescing adjacent slices into coarse seams (`18.65x` in `tomli` Slice 2)
  is where large wins materialize.
- **Current host platform scope:** `alien-migrate` auto-detects Linux `x86_64`, Linux `aarch64`, and macOS Apple Silicon (`aarch64-apple-darwin`) for zero-C `abi3` extensions (`ld` only, no `cc` or `Python.h` needed for standard slices). Linux `x86_64` is verified end-to-end (compile, link, import, and CI); Linux `aarch64` and macOS `aarch64-apple-darwin` object emission are cross-compiled in tests while Darwin SDK linker flags (`xcrun --show-sdk-path`, `-arch arm64`, `-platform_version macos 14.0 <sdk-ver>`) are wired for macOS hosts. Packaging wheels (`pyproject.toml` build backend) and Windows COFF `abi3` linking remain natural next steps.
- **Upstream compiler observation:** In Typed Alien-S on `x86-64-none`,
  variable-indexed reads on a stack `(local-buf ...)` inside a framed function
  that issues `call-leaf` currently trip `alien-ir-verify`'s R4 frame-SIB
  check; passing a caller-owned scratch slice avoids the issue cleanly and
  should be tracked upstream in `alienlang/alien`.
