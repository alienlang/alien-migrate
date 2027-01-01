# alien-migrate Design Document

## 1. Status and Goals

`alien-migrate` is a 100% zero-C, multi-target tool for piecemeal migration of
existing codebases into [Alien](https://github.com/alienlang/alien), governed by
the mandatory
[Zero-C Rule](https://github.com/alienlang/alien/blob/main/AGENTS.md#zero-c-rule).

Core design goals:

- **Multi-target architecture (Python `abi3`, Node.js Node-API v8, and WebAssembly `wasm32-none` implemented):**
  Every CLI command and manifest carries an explicit host target (`(target python)` /
  `--target python`, `(target node)` / `--target node` with aliases `js` and `ts`,
  or `(target wasm)` / `--target wasm` with alias `wasm32`).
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

- **Stage 1: Static Leaf-First Call-Graph & Optional Profiled Seam Discovery (`src/am_scan.aln`):**
  - Default mode (`--static`, or whenever `--workload` is omitted): runs isolated zero-execution static call-graph analysis (`python -I` AST for Python; linear-time JS/TS lexer for Node/Wasm) and returns the whole graph in `nodes`, plus edges, actionable units, diagnostics with overrides, and import and call coverage. `call_wave` separates confirmed call depth from the conservative `wave`, and `wave_reason` says which nodes are unknowns to verify. `alien-migrate.sexp` declares aliases and excludes, and MCP returns a bounded summary with the graph in a `json_out` file.
  - The ledger (`src/am_ledger.aln`) freezes that graph into committable plain text, orders work by call wave, drafts contracts from annotations that state a boundary, and records a node only against verify and bench receipts bound to the current build. It refuses a truncated graph or a stale receipt by name.
  - Static limits live in `docs/support.md`, which is the scope contract for users and review alike. The scanner fails closed on calls it cannot confirm, but alias setups in build scripts that never mention a bundler by name can escape it, and property access and operator methods are not calls it tracks, so a property or operator can hide in-repo work behind an apparent leaf. Verify Wave-0 code for properties and operators before porting it.
  - Optional profiled mode (`--workload`): profiles Python via `cProfile` or Node.js via built-in V8 `inspector.Session` CPU profiling, grading seams `[A]` through `[D]` and flagging chatty leaves.
- **Stage 2: Declarative Slice Manifest (`src/am_spec.aln`):**
  - Each migrated slice is described by a `migrate.sexp` file naming `target`
    (`python`, `node`, or `wasm`), `mode` (`alien-s` zero-GC `.als` for all targets,
    or `alien-lib` hosted `.aln` for `python`/`node`; `wasm` requires `alien-s`),
    Alien source path, optional `(als-extra "<file>.als")` (`python`/`node`),
    optional `(esm t)` (`node`), optimization level, `--verify-ir` setting,
    rollback env var, and typed `exports` (including optional `(custom-als "<sym>")`
    and `(py-sig ...)` / `(ts-sig ...)`). Generated exports can carry string
    lists across either mode, while substring ranges, flat records and
    tuples, bytes fields, optionals, lists of either, and matches from a
    regex the host ran need `(mode alien-s)`. Returns cover those data forms
    beside pairs and unchanged strings, but a range and a match are inputs
    only, and `verify` refuses a match export because it doesn't know the
    caller's pattern. A tuple and its record twin write the same tape, so the
    kernel doesn't care whether Python handed it tuples, JavaScript handed it
    arrays, or either host used names. Python records still carry a
    deliberately bland `dict[str, object]` stub, where tuple stubs and
    TypeScript declarations spell out their fields.
    Python's bridge carries the whole per-schema codec in generated Alien-S.
    Node routes optional leaves and flat tuples to the addon and the rest to
    JavaScript, from the manifest, while Wasm keeps the generated JavaScript
    codec for want of a native bridge.
    `docs/abi.md` starts with the supported scope, because data boundaries
    aren't host objects.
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
    - Preflights ESM (`"type": "module"`) package boundaries before touching `out-dir`
      for default CommonJS builds; when `(esm t)` is declared in `migrate.sexp`, builds
      directly inside ESM packages emitting `<mod>.mjs` via `createRequire(import.meta.url)`
      and live ESM `import()` smoke checks. Default CJS builds also emit a companion
      `<mod>.mjs` for dual-package compatibility alongside `<mod>.js`, `<mod>.d.ts`,
      `<mod>.render.js`, and `build_receipt.json`.
  - **WebAssembly target (`src/am_wasm_link.aln`, `src/am_wasm_bridge.aln`):**
    - Compiles freestanding Typed Alien-S `.als` modules with `--target wasm32-none`
      and `--verify-ir` (`--allow-fp-simd` enables portable Wasm32 SIMD128).
    - Links the relocatable `.o` directly in Pure Alien (`src/am_wasm_link.aln`, zero
      `wasm-ld`, zero C) into a standalone zero-import `<slice>.wasm` exporting
      `memory`, `__heap_base`, and all public functions with `.rodata` and `reloc.CODE`
      relocations resolved (linear memory reserves a fixed `64 KiB` downward-growing
      stack with `__stack_pointer = 65536`, places `.rodata` from `65536` upward, and
      resolves linker-defined `__heap_base` to the 16-byte-aligned end of data for the
      host bridge arena; kernels needing more than `64 KiB` of live stack frames should
      pass buffers through linear memory slices rather than large nested `local-buf`
      allocations), then post-verifies the linked module with
      `alien-ir-verify --target wasm32-none --strict-unpriv --verify-wasm-fs --wasm-kind linked`.
    - Emits `<mod>.mjs` (Node.js ESM and fetch-capable runtimes, supporting lazy
      `instantiate(WebAssembly.Module)` even without a co-located `.wasm` file),
      synchronous Node.js `<mod>.cjs`, `<mod>.d.ts`, `<mod>.render.js`, and
      `build_receipt.json`.
- **Stage 4: Target-Language Readability Views, Scaffolding, Packaging, and Mobile SVGs (`src/am_render.aln`, `src/am_init.aln`, `src/am_pack.aln`, `src/am_svg.aln`):**
  - Renders `.aln` and `.als` files to Python (`compile()`-verified) or JavaScript
    (`alien-render --lang js`, `node --check`-verified) as read-only review views.
  - `init` consumes optional `scan` JSON reports to scaffold starter `migrate.sexp`
    and `.als` slices; `pack` produces zero-C PEP 427 `cp311-abi3` Python wheels (`.whl`),
    dual CJS+ESM Node.js npm packages, and universal Wasm npm packages; `scorecard --svg-dir`
    emits paired dark+light mobile-friendly `390px` SVG cards directly from benchmark receipts.
- **Stage 5: Differential Verification and Gains Scorecards (`src/am_verify.aln`, `src/am_bench.aln`):**
  - Differential fuzzers for Python, Node.js, and WebAssembly check edge cases, NaN bit
    parity, mutable buffer mutations, and exact exception parity.
  - Interleaved `A,B / B,A` benchmarks emit unified receipt JSON combined by `scorecard`.

## 3. Honest Non-Goals and Current Scope

- **Not a blind AST transpiler:** Slices are selected via `scan` and authored
  idiomatically in `.aln` or `.als`.
- **Ordinary libraries don't become fast just because their leaves move:** the expressible Wave-0 and Wave-1 nodes of Python-Markdown ran at `0.98x` overall, and marked ran at `0.50x`, with exact parity in both cases. Tokens, regexes, and host objects stayed put while string helpers crossed the boundary thousands of times. A coarse `NormalizeWhitespace.run` through the `str-list` ABI ran at `1.10x` through Python, which shows where the boundary pays and doesn't rescue the chatty nodes. Substring ranges, flat records and tuples, bytes fields, optionals, and host-run matches have since joined the ABI. Python-Markdown's rerun on the shipped native codec reached `1.00x` on the core converter and `1.02x` with extensions at its coarse stage, while a match tape per tiny call still lost money. Marked's shipped-codec rerun reached `0.59x` for ranges but only `0.22x` once thousands of tiny tokens and matches crossed. The synthetic record measurement in `docs/abi.md` had already said why: records buy expressibility rather than speed on trivial work. Diff-match-patch doesn't contradict any of that, because the criteria chose it for computation behind a coarse boundary. Its collapsed cycle ran upstream's speed test `23.22x` to `23.49x` faster, which isn't representative, and the default timeout isn't a ratio at all: upstream gave up after its second where the migrated seam finished the diff.
- **Chatty per-item FFI and tiny linear-memory copies do not win:** Crossing Python
  or V8 N-API thousands of times for short strings (`1.10x` on `tomli` Slice 1,
  `0.44x-0.68x` on 200x short V8 strings), or copying 64 KiB into Wasm linear memory
  for a 5.8 us loop (`0.60x-0.63x` on 8K `Float64Array`), does not beat inline host code.
  Coalescing whole loops or operating on zero-copy `Py_buffer`/`TypedArray` views
  or coarse documents (`2.13x-275.26x` across migrated Python targets vs pure-Python
  loops, `2.40x` vs CPython C `bytes.count` and `60.57x` vs `sum(buf)`, `1.82x-1.90x`
  on Node TOML vs `smol-toml`, `13.06x-19.96x` on Node 64 KiB byte buffers, and
  `5.46x-8.03x` on Wasm32 SIMD128 64 KiB byte scans) is where large wins materialize.
- **CI coverage:** For code changes, GitHub Actions is configured to run
  `CC=/nonexistent/cc` across Linux `x86-64`, Linux `aarch64`, and macOS Apple
  Silicon (`aarch64-apple-darwin`), with the full suite pinned to Node 22.18
  or a later 22 because erasable TypeScript needs type stripping by default.
  A separate Linux x86-64 matrix is configured for Node 18, 20, and 22 and
  Python 3.11 through 3.14, and each leg runs the ledger proof path on a small
  bytes bridge plus a directly called data slice under fingerprint v6.
  Configuring that matrix isn't testing those hosts, though, so the older
  floors stay unproven until it runs green live, and even a green run wouldn't
  cover later majors, other architectures, or packaging. Documentation-only
  commits take a fast docs and SVG check path that runs none of it. Native
  Windows doesn't ship: the pinned compiler cross-compiles kernels but refuses
  both generated bridges, a data slice on both sides of Node's codec split included, so there's
  nothing to link yet. See `docs/windows.md` for the exact compiler messages
  and what a Windows job would have to prove.
