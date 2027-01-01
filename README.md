# alien-migrate

`alien-migrate` is a 100% zero-C, multi-target piecemeal codebase migration tool
for [Alien](https://github.com/alienlang/alien). It implements **Python
(`--target python`, CPython 3.11+ `abi3`)**, **Node.js (`--target node`,
aliases `js`/`ts`, Node-API v8 `.node` with CJS and ESM wrappers)**, and
**WebAssembly (`--target wasm`, freestanding `wasm32-none` standalone `.wasm`
with zero `wasm-ld`)** end to end on one shared manifest and CLI workflow,
following the mandatory
[Zero-C Rule](https://github.com/alienlang/alien/blob/main/AGENTS.md#zero-c-rule)
(zero generated `.c` files, zero `cc`, zero `Python.h`, zero `node_api.h`, zero
`node-gyp`, zero Emscripten, zero `wasm-ld`).

`alien-migrate` helps engineering teams migrate hot modules out of an existing
codebase one slice at a time without rewriting callers, while proving behavioral
equivalence, measuring honest end-to-end gains across host FFI/Wasm boundaries,
packaging zero-C wheels and npm packages, and generating read-only target-language
views (via `alien-render`) plus mobile-friendly benchmark cards.

## At a Glance

<p align="center">
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/assets/aggregate-savings-dark.svg"><source media="(prefers-color-scheme: light)" srcset="docs/assets/aggregate-savings-light.svg"><img src="docs/assets/aggregate-savings-light.svg" alt="Alien zero-C aggregate savings across Python abi3, Node-API v8, and WebAssembly migrated targets" width="390"></picture>
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/assets/perf-speedups-dark.svg"><source media="(prefers-color-scheme: light)" srcset="docs/assets/perf-speedups-light.svg"><img src="docs/assets/perf-speedups-light.svg" alt="Alien zero-C speedups across all 9 migrated targets" width="390"></picture>
</p>

The pilot and aggregate numbers below came from the releases that introduced
each pilot, and integrating the current tree didn't rerun them, so they aren't
v0.8.0 results and their binary sizes belong to those builds. When they were
measured, they were live interleaved A/B medians end to end across real host
boundaries on one Linux x86-64 host (Python 3.14, Node.js v22, Alien `-O2`,
portable `v128` SIMD Typed Alien-S kernels, 100% zero-C bridges linked directly
with `ld` or the Pure-Alien Wasm32 linker, `CC=/nonexistent/cc`; all binary
memory sizes use `KiB` = `1,024` bytes). The current measurements are the synthetic
boundary costs in [docs/abi.md](docs/abi.md), and it says so:

- **Real repositories, before the fast kernels:** migrating the expressible Wave-0 and Wave-1 nodes of two ordinary libraries did not make either library faster. Python-Markdown ran at **0.98x** end to end (134.7 ms to 136.8 ms on its own documentation, 26 of 230 nodes at the time), and marked ran at **0.50x** on a 79 KB document (5.512 ms to 11.002 ms, 14 of 99 nodes), because the generated ABI could express chatty string helpers while tokens, regexes, and host objects stayed put. Both kept exact parity and passed unmodified upstream tests. Read [docs/pilot-markdown.md](docs/pilot-markdown.md) and [docs/pilot-marked.md](docs/pilot-marked.md) before you assume a whole codebase will behave like the coarse kernels below; neither pilot is inside the 27-workload aggregate.
  - **What this unreleased tree adds, and what it doesn't prove yet:** substring ranges in the host's own offsets, flat records and tuples, lists of either, bytes fields, optionals, and a tape for a regex match the host ran now cross all three targets under `(mode alien-s)`. Python reads and builds those values in the generated native bridge per schema. Node routes each shape at generation time to whichever codec measured faster, because records fell to 0.24x in the addon while optional strings improved 4.80x, and Wasm keeps the JavaScript codec because it has no native bridge. Raising 1,000 tokens through Python improved 3.65x to 0.78 ms (the host loop that does only that still takes 0.22 ms), while Node's mixed build kept tokens at the old JavaScript speed, which [docs/abi.md](docs/abi.md) states with both sets of pilot numbers. Python stubs still say `dict[str, object]` for records, although tuples get every position spelled out, as TypeScript declarations do for both forms. Marked has been rerun on the shipped combination at **0.22x** for its data stage and **0.59x** for ranges, beside **0.10x** and **0.44x** in the dated first-codec run ([docs/pilot-marked.md](docs/pilot-marked.md)), while Markdown hasn't had its end-to-end rerun yet. The host-version CI that would test Node 18 and Python 3.11 hasn't run live yet, and the computation pilot is a conditional pick whose tuple diffs now fit the boundary while its clock and Unicode questions still don't ([docs/compute-pilot-selection-evidence.md](docs/compute-pilot-selection-evidence.md)).
  - **What v0.7.0 did about that evidence:** static scan now returns the whole graph with diagnostics, aliases, excludes, and `call_wave` beside `wave_reason`, so Wave 1 no longer passes itself off as a work queue. A committable ledger (`plan`, `next`, `accept`, `status`) carries a long migration across sessions. String lists, pair returns, and unchanged results joined the generated ABI, and `NormalizeWhitespace.run` then ran at **1.10x** end to end through Python (3.857 ms to 3.497 ms) on Markdown's 68 documentation files. The converter still isn't faster overall.
- **Aggregate Savings Across All 9 Migrated Targets (27 primary live workloads; uncoalesced `tomli` Slice 1 negative control and the 2 extra CPython builtin comparison rows on `math_stats` are excluded from the 27-workload totals):**
  - **Combined (Python + Node.js + WebAssembly, 27 workloads):** **84.7% less total wall time** (`6.54x` aggregate / `5.02x` geomean, `18.78 ms` -> `2.87 ms`), with `0` C files, `0` `cc` calls, `0` `wasm-ld` calls, `--verify-ir` certified Typed Alien-S (`.als`) kernels (`text_codec` is hosted `.aln` with `--strict-c-abi`), and 100% test parity.
  - **Python (`--target python`, 4 targets, 11 workloads: `tomli`, `markupsafe`, `math_stats`, `text_codec`):** **90.6% less total wall time** (`10.66x` aggregate / `17.68x` geomean, `16.53 ms` -> `1.55 ms`), **99.4% fewer Python function calls** (`73,593` -> `433`), and **26.9% lower aggregate peak heap** (`1,139 KiB` -> `832 KiB` via `tracemalloc`, driven by `tomli` Slice 2).
  - **Node.js (`--target node`, 3 targets, 9 workloads: `toml_node_alien`, `escape-html`, `node_math`):** **45.8% less total wall time** (`1.85x` aggregate / `2.03x` geomean, `1.90 ms` -> `1.03 ms`, including the short-string N-API copy cliff) and **89.4% lower sum of 9 per-workload single-call net V8 `heapUsed` deltas** (`2,596 KiB` -> `275 KiB`; JS heap only, does not measure native heap).
  - **WebAssembly (`--target wasm`, 2 targets, 7 workloads: `wasm_math`, `wasm_escape`):** **18.3% less total wall time** (`1.22x` aggregate / `2.23x` geomean, `0.359 ms` -> `0.294 ms`, including copy-heavy write/float cliffs), up to **`8.03x`** on 64 KiB `count_byte` (`2,166 B` `.wasm`) and **`5.57x`** on 64 KiB `html_escape_len` (`8,142 B` `.wasm`), double-verified with `alien-ir-verify --verify-wasm-fs` on both `.o` and linked `.wasm`.

## Per-Target Efficiency Cards

### Python Pilots and Examples (`--target python`, 100% Zero-C `abi3`)

<p align="center">
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/assets/tomli-efficiency-dark.svg"><source media="(prefers-color-scheme: light)" srcset="docs/assets/tomli-efficiency-light.svg"><img src="docs/assets/tomli-efficiency-light.svg" alt="hukkin/tomli Python abi3 efficiency" width="390"></picture>
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/assets/markupsafe-efficiency-dark.svg"><source media="(prefers-color-scheme: light)" srcset="docs/assets/markupsafe-efficiency-light.svg"><img src="docs/assets/markupsafe-efficiency-light.svg" alt="pallets/markupsafe Python abi3 efficiency" width="390"></picture>
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/assets/math-stats-efficiency-dark.svg"><source media="(prefers-color-scheme: light)" srcset="docs/assets/math-stats-efficiency-light.svg"><img src="docs/assets/math-stats-efficiency-light.svg" alt="examples/math_stats Python abi3 v128 SIMD efficiency" width="390"></picture>
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/assets/text-codec-efficiency-dark.svg"><source media="(prefers-color-scheme: light)" srcset="docs/assets/text-codec-efficiency-light.svg"><img src="docs/assets/text-codec-efficiency-light.svg" alt="examples/text_codec hosted .aln Python efficiency" width="390"></picture>
</p>

- **Python OSS Pilot #1: [`hukkin/tomli`](https://github.com/hukkin/tomli)** (`tomli_tape.als` with 16-byte `v128` SIMD string/comment scanning + zero-C `tomli_materializer.als`, `12.0 KiB` `.o` / `60.2 KiB` `.abi3.so`): **10.51x faster** on `benchmark/data.toml` (`90.5%` less wall time, `0.38 ms` -> `0.036 ms`, `2,751` -> `4` Python calls, `-41.1%` peak heap) and **9.81x faster** on a 400-section TOML document (`89.8%` less wall time, `7.11 ms` -> `0.73 ms`, `68,409` -> `4` calls, `-34.1%` peak heap). Slice 1 chatty leaf scanners alone gave `1.10x`. Full upstream + BurntSushi parity. See [docs/pilot-tomli.md](docs/pilot-tomli.md).
- **Python OSS Pilot #2: [`pallets/markupsafe`](https://github.com/pallets/markupsafe)** (portable 16-byte `v128` SIMD `html_escape.als` + zero-C `markupsafe_bridge.als`, `7.9 KiB` `.o` / `24.8 KiB` `.abi3.so`): **3.41x faster** on `200x` clean strings, **3.11x faster** on `200x` HTML snippets (`-83.2%` Python calls `1,202` -> `202`), and **2.98x faster** on a 64 KiB HTML page (`0.166 ms` -> `0.056 ms`) against MarkupSafe's `_native._escape_inner` (five chained `str.replace` calls), with exact lone-surrogate and `str`-subclass identity parity.
- **`examples/math_stats`** (portable `v128` SIMD `stats_s.als`, `3.3 KiB` `.o` / `19.8 KiB` `.abi3.so`): **275.26x faster** on 64 KiB `count_byte`, **250.99x faster** on 64 KiB `sum_bytes`, **93.17x faster** on 8K `saxpy_inplace`, and **72.94x faster** on 8K `dot_f64` vs pure-Python loops. In two separate comparison rows (excluded from the 27-workload aggregate), Alien `v128` SIMD also runs **2.40x faster than CPython's C `bytes.count`** (`5.8 us` -> `2.4 us`) and **60.57x faster than `sum(buf)`** (`222.9 us` -> `3.7 us`, noting that CPython's `sum` boxes Python integers per byte), with 100% bit-exact IEEE-754 parity.
- **`examples/text_codec`** (hosted Pure Alien `.aln` `--lib --strict-c-abi`, `88.6 KiB` `.o` / `98.6 KiB` `.abi3.so`): **16.17x faster** (`93.8%` less wall time) on 64 KiB `hash_bytes_view` and **2.13x faster** (`53.1%` less wall time) on 64 KiB `count_lines_view` vs pure-Python loops, with GIL release and `alien-render --lang py` review output.

### Node.js Pilots and Examples (`--target node`, 100% Zero-C Node-API v8, CJS + ESM)

<p align="center">
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/assets/toml-node-efficiency-dark.svg"><source media="(prefers-color-scheme: light)" srcset="docs/assets/toml-node-efficiency-light.svg"><img src="docs/assets/toml-node-efficiency-light.svg" alt="toml_node_alien vs smol-toml Node-API v8 efficiency" width="390"></picture>
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/assets/escape-html-efficiency-dark.svg"><source media="(prefers-color-scheme: light)" srcset="docs/assets/escape-html-efficiency-light.svg"><img src="docs/assets/escape-html-efficiency-light.svg" alt="component/escape-html Node-API v8 efficiency" width="390"></picture>
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/assets/node-math-efficiency-dark.svg"><source media="(prefers-color-scheme: light)" srcset="docs/assets/node-math-efficiency-light.svg"><img src="docs/assets/node-math-efficiency-light.svg" alt="examples/node_math Node-API v8 v128 SIMD efficiency" width="390"></picture>
</p>

- **Node.js OSS Pilot #1: `toml_node_alien` vs [`smol-toml`](https://github.com/squirrelchat/smol-toml)** (`examples/toml_node_pilot/`, **sharing the exact same `--verify-ir`-certified `tomli_tape.als` kernel as Python's `hukkin/tomli` pilot**, `12.0 KiB` `.o` / `54.2 KiB` `.node`): **1.90x faster** on `data.toml` (`0.133 ms` -> `0.070 ms`, `-65.5%` V8 `heapUsed` delta `93` -> `32 KiB`) and **1.82x faster** on a 400-section TOML document (`1.333 ms` -> `0.731 ms`, **-92.7% V8 `heapUsed` delta** `1,830 KiB` -> `134 KiB`).
  - **Parity and wire contract:** On the 744-file BurntSushi corpus (`33` files excluded where `smol-toml` itself diverges from the corpus), the pilot wrapper achieves **711/711 reference-filtered parity**: **206/213 valid files** run natively in Alien-S (`7` delegate to `smol-toml` fallback for hex/octal/binary/CRLF/BigInt) and **498/498 invalid files** are rejected natively (`0` false native accepts, including full native calendar datetime validation). `tomlToJson(src)` returns plain JSON, or `0x01`-prefixed JSON when datetimes (`{"__am_d": "..."}`) or non-finite floats (`{"__am_f": 1|2|3}`) require host revival (shown in `examples/toml_node_pilot/run_pilot.aln`), or `null` to trigger JS fallback. Native scratch buffers are cached per env with a `1 MiB` post-parse retention cap, and byte inputs (`Uint8Array`/`Buffer` only) are snapshotted and RFC 3629 UTF-8 validated before lexing.
- **Node.js OSS Pilot #2: [`component/escape-html`](https://github.com/component/escape-html)** (**sharing `html_escape.als` with Python's `markupsafe`**, 8-lane UTF-16 `v128` SIMD, `7.9 KiB` `.o` / `24.2 KiB` `.node`): **2.29x faster than V8 JIT** on a 64 KiB HTML page (`0.266 ms` -> `0.116 ms`, `-83.6%` V8 `heapUsed` delta `511 KiB` -> `84 KiB`); short per-call strings (`200x`) still show the honest N-API UTF-16 copy cliff (`0.44x`-`0.68x`).
- **`examples/node_math`** (**sharing `stats_s.als`**, `3.3 KiB` `.o` / `19.7 KiB` `.node`): **19.96x faster than V8 JIT** on 64 KiB `Buffer` `count_byte` (`49.0 us` -> `2.5 us`) and **13.06x faster** on 64 KiB `sum_bytes` (`45.5 us` -> `3.5 us`), with parity (`0.97x`-`1.00x`, `5.8 us`) on 8K `Float64Array` `dot_f64`/`saxpy_inplace`. Emits both CJS (`.js`) and ESM (`.mjs`) wrappers plus `.d.ts` declarations.

### WebAssembly Examples (`--target wasm`, 100% Zero-C `wasm32-none`, Zero `wasm-ld`)

<p align="center">
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/assets/wasm-math-efficiency-dark.svg"><source media="(prefers-color-scheme: light)" srcset="docs/assets/wasm-math-efficiency-light.svg"><img src="docs/assets/wasm-math-efficiency-light.svg" alt="examples/wasm_math Wasm32 SIMD128 efficiency" width="390"></picture>
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/assets/wasm-escape-efficiency-dark.svg"><source media="(prefers-color-scheme: light)" srcset="docs/assets/wasm-escape-efficiency-light.svg"><img src="docs/assets/wasm-escape-efficiency-light.svg" alt="examples/wasm_escape Wasm32 SIMD128 efficiency" width="390"></picture>
</p>

- **`examples/wasm_math`** (**sharing `stats_s.als`**, `2,166 B` standalone zero-import `.wasm` linked by Pure-Alien `src/am_wasm_link.aln` and double-verified via `alien-ir-verify --verify-wasm-fs` on both `.o` and linked `.wasm`): **8.03x faster than V8 JS** on 64 KiB `count_byte` (`49.9 us` -> `6.2 us`, including linear-memory copy) and **6.77x faster** on 64 KiB `sum_bytes` (`45.6 us` -> `6.7 us`); 8K `Float64Array` (`0.60x`-`0.63x`) honestly shows the linear-memory copy cliff on tiny 5.8 us loops.
- **`examples/wasm_escape`** (**sharing `html_escape.als`**, `8,142 B` standalone `.wasm` with `.rodata` and `reloc.CODE` patched in Pure Alien): **5.57x faster than V8 JS** on 64 KiB HTML `html_escape_len` (`75.3 us` -> `13.5 us`) and **5.46x faster** on 64 KiB clean `html_escape_len` (`75.6 us` -> `13.9 us`); `html_escape_write` (`0.43x`) honestly shows the cost of copying 64 KiB in plus 78 KiB out of linear memory. Generated `.mjs`, `.cjs`, and `.d.ts` bindings run on Node.js (CJS and ESM), support `instantiate(WebAssembly.Module)` for precompiled module runtimes, guard against overlapping mutable TypedArray views (`RangeError`), and use unsigned 32-bit arena addressing.
### Single-Source 3-Target SIMD Pilots (Python `abi3` + Node-API v8 + WebAssembly)

<p align="center">
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/assets/codec-simd-efficiency-dark.svg"><source media="(prefers-color-scheme: light)" srcset="docs/assets/codec-simd-efficiency-light.svg"><img src="docs/assets/codec-simd-efficiency-light.svg" alt="examples/codec_simd_pilot 3-target zero-custom-bridge SIMD codec efficiency" width="390"></picture>
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/assets/vec-f32-simd-efficiency-dark.svg"><source media="(prefers-color-scheme: light)" srcset="docs/assets/vec-f32-simd-efficiency-light.svg"><img src="docs/assets/vec-f32-simd-efficiency-light.svg" alt="examples/vec_f32_simd_pilot 3-target f32x4 SIMD efficiency" width="390"></picture>
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/assets/csv-simd-efficiency-dark.svg"><source media="(prefers-color-scheme: light)" srcset="docs/assets/csv-simd-efficiency-light.svg"><img src="docs/assets/csv-simd-efficiency-light.svg" alt="examples/csv_simd_pilot 3-target u8x16 SIMD CSV efficiency" width="390"></picture>
</p>

- **Single-Source 3-Target Zero-Custom-Bridge `v128` SIMD Codec Pilot (`examples/codec_simd_pilot/`):** One 150-line Typed Alien-S kernel (`codec_simd.als`: `b64_encode`, `b64_decode`, `url_percent_encode` with 16-byte `v128` SIMD unreserved-chunk fast path) exercising the `v0.6.0` generated `(return str-out)` and `(return bytes-out)` ABI with **zero hand-written `custom-als` bridge code**, verified with `--verify-ir` across all 5 architectures to Python `abi3` (`20.4 KiB` `.abi3.so`), Node-API v8 (`24.5 KiB` `.node`), and standalone Wasm32 (`4.2 KiB` `.wasm`). Reproduce via `alien-run --lib-dir "$ALIEN_DIR/lib" examples/codec_simd_pilot/run_pilot.aln` (59.4 KiB RFC 3986 percent-encoding payload): **6.03x** over Python `urllib.parse.quote_from_bytes` (`1.03 -> 0.17 ms`, `-72.0%` peak heap, `CV=2.0%`), **3.14x** over V8 JS (`0.60 -> 0.19 ms`, `-96.7%` V8 heapUsed, `CV=1.4%`), and **1.17x** in WebAssembly (`0.58 -> 0.50 ms`, `-96.6%` V8 heapUsed, `CV=1.9%`).
- **Single-Source 3-Target `v128` SIMD `f32` Embedding Pilot (`examples/vec_f32_simd_pilot/`):** One 121-line Typed Alien-S `f32x4` SIMD kernel (`vec_f32.als`: `cosine_sim_f32`, `saxpy_f32`, `quantize_u8_f32`) exercising the `v0.5.0` zero-copy numeric ABI (`i32`, `u32`, `f32`, `f32-slice`, `mut-f32-slice`) compiles zero-C with `--verify-ir` across all 5 architectures (including Win64 COFF `--export-dll`) to Python `abi3` (`vec_f32_py`), Node-API v8 (`vec_f32_node`), and standalone Wasm32 (`vec_f32_wasm`, `2.9 KiB` `.wasm`). Reproduce via `alien-run --lib-dir "$ALIEN_DIR/lib" examples/vec_f32_simd_pilot/run_pilot.aln` (`N = 65,536` float32 embeddings): **355.40x** over pure Python `array('f')` (`4.47 -> 0.01 ms`, `CV=4.5%`), **5.19x** over V8 `Float32Array` (`0.06 -> 0.01 ms`, `CV=1.7%`, `91.4%` less V8 heapUsed), and **2.87x** in WebAssembly (`0.10 -> 0.03 ms`, `CV=3.9%`).
- **Single-Source 3-Target `v128` SIMD CSV Pilot (`examples/csv_simd_pilot/`):** One portable Typed Alien-S kernel (`csv_tape.als`) verified with `--verify-ir` across all 5 architectures (`x86-64-linux`, `aarch64-linux`, `aarch64-apple-darwin`, `x86-64-pc-windows-msvc`, `wasm32-none`) compiles zero-C to Python `abi3` (`csv_simd_py`), Node-API v8 (`csv_simd_node`), and standalone Wasm32 (`csv_simd_wasm`, `3.4 KiB` `.wasm`). Implements a strict RFC-4180 subset (explicit quote validation, separate status channel with checked 64-bit integer overflow and empty/missing/non-integer cell rejection, and generated-wrapper mutable-buffer overlap rejection across Python, Node, and Wasm). Reproduce all three targets via `alien-run --lib-dir "$ALIEN_DIR/lib" examples/csv_simd_pilot/run_pilot.aln` (5,000 quoted rows): **9.12x** over Python stdlib C `csv.reader` (`2.18 -> 0.24 ms`, `CV=2.3%`), **6.95x** over a character-scanning RFC-4180 JS parser on V8 (`1.72 -> 0.25 ms`, `CV=1.5%`), and **4.88x** in WebAssembly (`1.78 -> 0.36 ms`, `CV=1.2%`; faster `indexOf`-based JS parsers narrow the JS/Wasm ratio).
- **Multi-Platform Packaging & Reusable CI (`pack --assemble-npm`, `pack --assemble-py`, `reusable-pack.yml`):** Assemble verified per-platform Node.js prebuild directories into a multi-platform npm bundle with real `optionalDependencies` and `assembly_receipt.json`, or assemble verified per-platform `cp311-abi3` Python wheels into a PEP 503 static wheelhouse with `wheelhouse_receipt.json` (`alien-migrate pack --spec ... --assemble-py <w1,w2,...> --dist dist --version 0.7.0`), or call `.github/workflows/reusable-pack.yml` directly from downstream repositories.
- **One-Command Parity Test Scaffolding (`init --with-tests`) & Environment Preflight (`doctor`):** Pass `--with-tests` to `alien-migrate init` (or `with_tests: true` to MCP `migrate_init`) to emit runnable stdlib `unittest`/`pytest` or `node:test` parity and rollback-env tests, and run `alien-migrate doctor` (or MCP `migrate_doctor`) to verify pinned Alien tools, `alien-ir-verify`, host `ld`, Python `abi3`, Node N-API, `alien-pit`, and zero-C readiness.

## How Piecemeal Migration Works

1. **`scan`, the ledger, and `advise`:** Static scan is zero-execution AST or lexical analysis that returns every node, edge, actionable unit, and diagnostic, with a written [support contract](docs/support.md) for what it resolves, refuses, and doesn't claim. `call_wave` gives confirmed call depth and `wave_reason` says whether unresolved calls make that depth incomplete, while `alien-migrate.sexp` declares aliases and excludes. `plan` freezes the full graph into a committable `migration.sexp`, `next` hands out one packet in call-wave order, `accept` records only receipt-backed work, and `status` rescans for drift; see [docs/migration-ledger.md](docs/migration-ledger.md). MCP static scan returns a bounded summary and writes the graph to `json_out`, because webpack's graph is 93.4 MiB. Optional `--workload` profiling remains available, and `advise` turns scan and bench receipts into a strategy and starter manifest.
2. **`init` (Guided Slice Scaffolding):** Consumes an optional `scan` JSON report (or `--name`/`--target`/`--esm`/`--with-tests`) and scaffolds a validated `migrate.sexp` and typed `.als` kernel skeleton with no-clobber protection (pass `--force` to overwrite).
3. **`build` (100% Zero-C Native & Wasm Compilation):**
   - The generated ABI carries scalars, borrowed buffers and slices, and string lists across all three targets, plus pair and unchanged-string returns. Under `(mode alien-s)`, it also carries substring ranges with host offsets, flat records and tuples, bytes fields, optionals, lists of either, and matches from a regex the host ran, while `verify` refuses a match export because it doesn't know the caller's pattern. [docs/abi.md](docs/abi.md) starts with the supported scope and states the measured copy costs, including where records lose on trivial work and why a list still can't sit inside a record.
   - `--target python`: compiles `.als` (`--verify-ir`) or `.aln` (`--lib --strict-c-abi`), verifies `<slice>.h` ABI (including generated `bytes-out`/`str-out` output-buffer signatures), emits `<slice>_pybridge.als` (generated standard wrappers reject overlapping mutable buffers with `ValueError`, including aliased calls such as `saxpy_inplace(a, y, y)`; `custom-als` callbacks manage their own alias validation), links directly via `ld` into `_<slice>_alien.abi3.so` + `.py`/`.pyi`/`.render.py` + TOCTOU-free `abi_fingerprint` and `source_sha256` receipt (including transitive `.aln`/`.als` imports in compiler lookup order). Native Linux/macOS hosts are supported, and Windows hosts fail closed. The pinned Win64 COFF compiler handles kernels, direct `extern-c`, `extern-data`, and statics-only pointer tables, but it refuses the generated bridge: `alloca-fixed`, `:borrowed`, typed struct pointers and `u8` scalars in `extern-c`, statics beside host calls, and mutable pointers to static or heap storage. That list got longer as the probe peeled back each first error, and a recheck against upstream `main` at `7d86d29` didn't move any of it, so native Windows isn't close; see [docs/windows.md](docs/windows.md), and use `--target wasm` or `pack --matrix` for a verified Win64 COFF kernel object.
   - `--target node`: compiles `.als`/`.aln`, verifies `<slice>.h` ABI, emits `<slice>_nodebridge.als` (generated standard wrappers reject overlapping mutable buffers with `RangeError` and validate strict RFC 3629 UTF-8 on `str-out`; `custom-als` callbacks manage their own alias validation), links directly via `ld` into `_<slice>_alien.node` + `.js`/`.mjs`/`.d.ts`/`.render.js` (supporting `(esm t)` directly inside `"type": "module"` packages and global-safe ESM export aliasing).
   - `--target wasm`: compiles `.als` with `--target wasm32-none --verify-ir --emit-header`, verifies `<slice>.h` ABI, links via Pure-Alien `src/am_wasm_link.aln` (zero `wasm-ld`) into standalone zero-import `<slice>.wasm`, post-verifies with `alien-ir-verify --verify-wasm-fs --wasm-kind linked`, and transactionally publishes `.wasm`/`.mjs`/`.cjs`/`.d.ts`/`.render.js`.
4. **`pack`, `pack --matrix`, `pack --assemble-npm`, and `pack --assemble-py` (Zero-C Distribution Packaging):** Stages privately, verifies `abi_fingerprint` and `source_sha256`, smoke-verifies before publishing, and packages PEP 427 `cp311-abi3` Python wheels (`.whl` with SHA-256 `RECORD` and `.dist-info/alien_migrate_receipt.json`, zero `setuptools`/`wheel`), dual CJS+ESM Node.js npm packages (zero `node-gyp`), or Wasm npm packages. Adding `--matrix` preflights and stages verified cross-architecture kernel objects across all 5 freestanding targets (`x86-64-linux`, `aarch64-linux`, `aarch64-apple-darwin`, `x86-64-pc-windows-msvc`, `wasm32-none`) into `<pkg>-<ver>-obj-matrix/` alongside `matrix_receipt.json` before publishing the host package (failing closed if `alien-ir-verify` is missing under `(verify-ir t)`). Adding `--assemble-npm <dir1,dir2,...>` assembles pre-verified per-platform Node prebuild directories into a multi-platform npm bundle with real `optionalDependencies` and `assembly_receipt.json`; when `(fallback-module ...)` names a non-builtin npm package, it is recorded as an optional `peerDependency` so consumers who want runtime rollback or fallback on unsupported platforms should install that fallback package alongside the bundle. Adding `--assemble-py <whl1,whl2,...>` validates ZIP structure/CRCs, `WHEEL`/`METADATA` schemas, `RECORD` SHA-256/sizes, embedded receipts, ELF/Mach-O/PE binary structures, and cryptographic `.py`/`.pyi` wrapper parity without executing wheel code to publish an immutable PEP 503 wheelhouse directory (single-wheel `pack` runs the host smoke import at build time).
5. **`doctor`, `render`, `verify`, `parity`, `mutate`, `bench`, `scorecard --svg-dir`, and `mcp`:** Verifies zero-C toolchain readiness (`doctor`), generates syntax-checked target-language review views, fuzzes semantic cliffs with zero mismatches, checks suite parity under `fallback=1` vs `0`, runs optional `alien-pit` mutation gating (`mutate`), runs precompiled interleaved A/B benchmarks with `min`/`median`/`p95`/`CV%` stability telemetry, emits paired dark+light `390px` SVG cards, and exposes all 17 tools over a Pure-Alien stdio JSON-RPC 2.0 MCP server (`alien-migrate mcp`; see [docs/mcp-and-skill.md](docs/mcp-and-skill.md)).

## Installation

Prerequisites:

- [Alien](https://github.com/alienlang/alien) toolchain (`alien`, `alien-compiler`, `alien-run`, `alien-fmt`, `alien-render`, `alien-ir-verify`) built from the commit pinned in `ALIEN_REV` and placed on `PATH` or pointed to via `ALIEN_DIR`.
- System linker `ld` (for Python/Node native builds; Wasm builds need zero external linker), Python 3.11+ (for `--target python`), and/or Node.js 18+ (for `--target node|wasm`). **No C compiler (`cc`), no `Python.h`, no `node-gyp`, and no `wasm-ld` are required.**

Those are declared floors, and a configured CI job isn't evidence for them yet. The workflow now has a bounded Linux x86-64 probe (`tests/test_host_versions.aln`) for Node 18, 20, and 22 and Python 3.11 through 3.14, covering the real ledger proof path on a small bytes bridge plus a directly called data slice under fingerprint v6, but until that matrix runs green live, nobody here has watched Node 18 or Python 3.11 pass. The full suite pins Node 22.18 or a later 22, because erasable TypeScript can only be its own verify reference where Node strips types by default. [docs/migration-ledger.md](docs/migration-ledger.md) says exactly what the probe doesn't cover, later majors and packaging included.

Install via Homebrew (macOS Apple Silicon, Linux x86-64, Linux AArch64):

```sh
brew install alienlang/tap/alien-migrate
alien-migrate --version
```

Or build and install from source into `~/.local/bin` (override `PREFIX=/usr/local`):

```sh
git clone https://github.com/alienlang/alien-migrate.git
cd alien-migrate
make ALIEN_DIR=/path/to/alien install
```

## Quick Start

```sh
# 1. Scan the whole graph, then freeze it when the migration will take a while
alien-migrate scan --repo /path/to/repo --target python --json /tmp/scan.json
alien-migrate plan --repo /path/to/repo --target python
alien-migrate next --repo /path/to/repo
alien-migrate init --out /tmp/my-slice --scan /tmp/scan.json

# 2. Build zero-C Python abi3, Node-API v8, or standalone Wasm32 slices
alien-migrate build --spec examples/math_stats/migrate.sexp --out /tmp/out-py
alien-migrate build --spec examples/node_math/migrate.sexp --out /tmp/out-node
alien-migrate build --spec examples/wasm_math/migrate.sexp --out /tmp/out-wasm

# 3. Package as zero-C PEP 427 wheel or npm package
alien-migrate pack --spec examples/math_stats/migrate.sexp --out /tmp/out-py --dist /tmp/dist --version 0.3.0
alien-migrate pack --spec examples/wasm_math/migrate.sexp --out /tmp/out-wasm --dist /tmp/dist --version 0.3.0

# 4. Generate mobile-friendly dark+light scorecard SVGs from benchmark receipts
alien-migrate scorecard --inputs /tmp/r1.json,/tmp/r2.json --svg-dir /tmp/svgs
```

Run the repo gate and full Pure-Alien test suite (verified with `CC=/nonexistent/cc`):

```sh
make ALIEN_DIR=../alien install-hooks
make ALIEN_DIR=../alien CC=/nonexistent/cc test
```

## Repository Layout

- `src/`: Pure-Alien `alien-migrate` implementation (`cli.aln`, `am_spec.aln`, `am_abi_check.aln`, `am_py_als_bridge.aln`, `am_py_bridge.aln`, `am_node_als_bridge.aln`, `am_node_bridge.aln`, `am_wasm_link.aln`, `am_wasm_bridge.aln`, `am_pack.aln`, `am_init.aln`, `am_svg.aln`, `am_render.aln`, `am_build.aln`, `am_build_link.aln`, `am_data_bridge.aln`, `am_doctor.aln`, `am_scan.aln`, `am_verify.aln`, `am_bench.aln`, `am_advise.aln`, `am_mutate.aln`, `am_mcp.aln`, `am_ledger.aln`, `am_ledger_contract.aln`).
- `skills/alien-migrate-optimize/SKILL.md`: Reusable Agent Skill playbook for closed-loop MCP/CLI migrations.
- `examples/codec_simd_pilot/`: Single-source zero-custom-bridge `v128` SIMD RFC 4648 Base64 + RFC 3986 percent-encoding pilot (`codec_simd.als`) using generated `(return str-out)` / `(return bytes-out)` wrappers across Python `abi3`, Node-API v8, and WebAssembly.
- `examples/vec_f32_simd_pilot/`: Single-source `v128` `f32x4` SIMD embedding pilot (`vec_f32.als`) across Python `abi3`, Node-API v8, and WebAssembly.
- `examples/csv_simd_pilot/`: Single-source portable `v128` SIMD RFC-4180 CSV parser (`csv_tape.als`) compiled zero-C to Python `abi3`, Node-API v8, and WebAssembly (`wasm32-none`).
- `examples/math_stats/`, `examples/node_math/`, `examples/wasm_math/`: Shared `v128` SIMD `stats_s.als` across Python `abi3`, Node-API v8, and standalone `wasm32-none`.
- `examples/text_codec/`: Hosted Pure-Alien (`.aln` `--lib`) `c-bytes-view` slice example.
- `examples/tomli_pilot/` and `examples/toml_node_pilot/`: Cross-language zero-C TOML 1.0/1.1 pilots sharing one `--verify-ir`-certified `tomli_tape.als` across Python (`hukkin/tomli`) and Node.js (`smol-toml`).
- `examples/markdown_pilot/`: Wave-0 and Wave-1 migration of a pinned Python-Markdown checkout through the generated Python ABI only, with a seam collapse, unmodified upstream tests, and a blocker log for every node that didn't move ([docs/pilot-markdown.md](docs/pilot-markdown.md)).
- `examples/markupsafe_pilot/`, `examples/escape_html_pilot/`, `examples/wasm_escape/`: Cross-language zero-C HTML escaping sharing one `--verify-ir`-certified `v128` SIMD `html_escape.als` across Python (`pallets/markupsafe`), Node.js (`component/escape-html`), and WebAssembly.
- `examples/marked_pilot/`: a real TypeScript library, `markedjs/marked` at a pinned commit, through the generated Node-API ABI in six stages that end with substring ranges, flat tokens, and host-run matches. It keeps unmodified upstream tests and publishes the loss, at **0.22x** on a 79 KB document for the shipped codec with the dated **0.10x** first-codec run beside it, beside the node-by-node log of what still can't cross (see [docs/pilot-marked.md](docs/pilot-marked.md)).
- `tests/`: Full offline Pure-Alien test suite (`tests/run_tests.aln` + `tests/test_mcp.aln`: `263` checks (217 main and 46 MCP) run with `CC=/nonexistent/cc` on the integrated tree, with the bounded host-version probe in `tests/test_host_versions.aln` counted separately because it needs the hosts a CI leg hands it. For code changes, GitHub Actions is configured to run the full suite across Linux x86-64, Linux AArch64, and macOS Apple Silicon, plus that probe on Linux x86-64; a documentation-only change takes a faster check path instead.
- `docs/`: Static scan support contract ([docs/support.md](docs/support.md)), migration ledger ([docs/migration-ledger.md](docs/migration-ledger.md)), the generated kernel ABI ([docs/abi.md](docs/abi.md): substring ranges, flat records and tuples, bytes fields, optionals, match tapes, string lists, pairs, measured copy costs, and what stays unsupported), architecture design ([docs/design.md](docs/design.md)), MCP server and Agent Skill guide ([docs/mcp-and-skill.md](docs/mcp-and-skill.md)), `hukkin/tomli` pilot report ([docs/pilot-tomli.md](docs/pilot-tomli.md)), real-repository Python-Markdown ([docs/pilot-markdown.md](docs/pilot-markdown.md), with [its blocker log](docs/pilot-markdown-blockers.md)) and marked ([docs/pilot-marked.md](docs/pilot-marked.md)) pilot reports, native Windows status ([docs/windows.md](docs/windows.md)), the pre-registered computation pilot selection ([docs/compute-pilot-selection-criteria.md](docs/compute-pilot-selection-criteria.md) and [its evidence](docs/compute-pilot-selection-evidence.md)), and paired mobile-friendly dark+light SVG cards (`docs/assets/`).
