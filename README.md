# alien-migrate

`alien-migrate` is a 100% zero-C, multi-target piecemeal codebase migration tool
for [Alien](https://github.com/alienlang/alien). It implements **Python
(`--target python`, CPython 3.11+ `abi3`)** and **Node.js (`--target node`,
aliases `js`/`ts`, Node-API v8 `.node`)** end to end on one shared manifest and
CLI workflow, following the mandatory
[Zero-C Rule](https://github.com/alienlang/alien/blob/main/AGENTS.md#zero-c-rule)
(zero generated `.c` files, zero `cc`, zero `Python.h`, zero `node_api.h`, zero
`node-gyp`).

`alien-migrate` helps engineering teams migrate hot modules out of an existing
codebase one slice at a time without rewriting callers, while proving behavioral
equivalence, measuring honest end-to-end gains across the host FFI boundary,
and generating read-only target-language views (via `alien-render`) so reviewers
can read migrated code in familiar syntax.

## At a Glance

![Alien zero-C aggregate savings across Python abi3 and Node.js Node-API migrated targets](docs/assets/aggregate-savings.svg)

All numbers below are live interleaved A/B medians measured end to end across
real host boundaries on one Linux x86-64 host (Python 3.14, Node.js v22, Alien
`-O2`, 100% zero-C Pure Typed Alien-S bridges linked directly with `ld`,
`CC=/nonexistent/cc`):

- **Aggregate Savings Across All 6 Migrated Targets (18 live workloads; uncoalesced `tomli` Slice 1 negative control excluded):**
  - **Combined (Python + Node.js, 18 workloads):** **89.4% less total wall time** (`9.46x` aggregate / `4.64x` geomean, `23.83 ms` -> `2.52 ms`; two long workloads, `tomli` 400-section and `text_codec` 72 KB hash, account for `76%` of total baseline time), with `0` C files, `0` `cc` invocations, `--verify-ir` certified Typed Alien-S (`.als`) kernels (`text_codec` is hosted `.aln` with `--strict-c-abi`), and 100% test parity.
  - **Python (`--target python`, 4 targets, 11 workloads: `tomli`, `markupsafe`, `math_stats`, `text_codec`):** **90.9% less total wall time** (`10.97x` aggregate / `11.29x` geomean, `23.29 ms` -> `2.12 ms`), **99.6% fewer Python function calls** (`125,992` -> `447`), and **32.4% lower aggregate peak heap** (`1,687 KB` -> `1,140 KB` via `tracemalloc`; heap savings come from `tomli` Slice 2, while the other 9 Python workloads use ~`5%` more peak heap in aggregate).
  - **Node.js (`--target node`, 2 targets, 7 workloads: `escape-html`, `node_math`):** **27.3% less total wall time** across all 7 workloads (`1.38x` aggregate / `1.15x` geomean, `0.545 ms` -> `0.396 ms`, including the short-string N-API copy cliff), **38.6% less wall time** across the 5 coalesced/zero-copy workloads (`1.63x` aggregate / `1.33x` geomean, `0.431 ms` -> `0.265 ms`, up to `1.99x` on 64 KB `Buffer` and `1.79x` on 64 KB HTML), and **81.7% lower sum of 7 per-workload single-call net V8 `heapUsed` deltas** (`1,379 KB` -> `253 KB`; JS heap only, does not measure native heap).

![alien-migrate end-to-end zero-C speedup across all Python abi3 and Node-API migrated targets](docs/assets/perf-speedups.svg)

### Real Python OSS Pilot #1: [`hukkin/tomli`](https://github.com/hukkin/tomli) (`--target python`, 100% Zero-C `abi3`)

![hukkin/tomli piecemeal migration: Slice 1 chatty leaves vs Slice 2 coalesced zero-C event-tape parser](docs/assets/tomli-efficiency.svg)

- **10.24x faster end to end** (`90.2%` less wall time, `0.38 ms` -> `0.04 ms`) on `tomli`'s official `benchmark/data.toml` after Slice 2 coalesces `loads()` into a `--verify-ir`-certified Typed Alien-S event-tape parser (`tomli_tape.als`) plus a zero-C Pure Alien-S `abi3` tape materializer (`tomli_materializer.als`, `11.2 KB` `.o`, `57.5 KB` `.abi3.so`, zero `cc`, zero `Python.h`, zero `datetime.h`).
- **99.8% fewer Python function calls** (`2,753` -> `5` calls/parse) and **39.8% lower peak Python heap** (`19,029 B` -> `11,447 B` via `tracemalloc`).
- **10.90x faster end to end** (`90.8%` less wall time, `11.89 ms` -> `1.09 ms`, `39.1%` lower peak heap `1,412,220 B` -> `859,700 B`) on a reproducible 400-section TOML document.
- **1.10x end-to-end** (`0.38 ms` -> `0.35 ms`) on Slice 1 alone (drop-in leaf scanners, `2.2 KB` `.o`), empirically confirming `alien-migrate scan`'s chatty-boundary warning.
- **100% test-suite parity:** `17` passed, `1` skipped (`18` discovered `unittest` cases); BurntSushi corpus audit runs **228/228 valid files** on the native Alien fast path (`0` fallbacks) and rejects **505/505 decodable invalid files** via fallback (`0` false accepts). See [docs/pilot-tomli.md](docs/pilot-tomli.md).

### Real Python OSS Pilot #2: [`pallets/markupsafe`](https://github.com/pallets/markupsafe) (`--target python`, 100% Zero-C `abi3`)

![pallets/markupsafe zero-C Python abi3 migration: wall time, Python call reduction, and binary footprint](docs/assets/markupsafe-efficiency.svg)

- Replaces `_native._escape_inner` (and `_speedups.c`) with a `--verify-ir`-certified branchless lookup-table Typed Alien-S kernel (`html_escape.als`, `5.5 KB` `.o`, `25.4 KB` `.abi3.so`).
- **3.14x faster** on HTML snippets (`200 x 95 B`, `0.087 ms` -> `0.028 ms`, `83.1%` fewer Python calls `1,204` -> `204`), **3.01x faster** on a 64 KB HTML page (`0.185 ms` -> `0.061 ms`, `50.0%` fewer calls), and **2.33x faster** on clean ASCII text (`200 x 240 B`, `0.040 ms` -> `0.017 ms`, zero-copy `Py_IncRef` fast path; clean non-ASCII text still caches CPython's internal UTF-8 view on first access) against MarkupSafe's `_native._escape_inner` (which chains five CPython `str.replace` calls).
- **26 parity assertions plus 1 bounded 20,000-iteration `tracemalloc` growth check (27 total) passed** (empty, ASCII, 2-byte CJK, 4-byte emoji, proxy classes, `str` subclasses including clean lone-surrogate subclass identity, and core `Markup` ops).

### Real Node.js OSS Pilot: [`component/escape-html`](https://github.com/component/escape-html) (`--target node`, 100% Zero-C Node-API v8)

![component/escape-html zero-C Node-API v8 migration: wall time coalescing cliff, V8 heap reduction, and shared kernel](docs/assets/escape-html-efficiency.svg)

- Reuses the **exact same `--verify-ir`-certified `html_escape.als` kernel** (operating on UTF-16 code units to preserve lone surrogates and matching exact JS `'' + value` coercion) compiled into a zero-C `_escape_html_alien.node` addon (`5.5 KB` `.o`, `24.8 KB` `.node`, zero C, zero `node_api.h`, zero `node-gyp`).
- **1.79x faster than V8 JIT** on a 64 KB HTML page (`44.3%` less wall time, `0.31 ms` -> `0.17 ms`, `80.7%` lower single-call net V8 `heapUsed` delta `1,079 KB` -> `208 KB`); on short per-call inputs, N-API UTF-16 string copying makes HTML snippets parity (`0.96x`, `85.9%` lower net V8 `heapUsed` delta) and clean text slower (`0.68x`) than V8's inline regex loop, reinforcing the coalescing rule that native bridges win on coarse documents or zero-copy buffers.
- **30/30 upstream `component/escape-html` test cases plus 3 extra cases (2 long-string and 1 Unicode case) passed** (lone-surrogate and `valueOf`/default-hint coercion checks are covered in the offline test suite).

### Bundled Self-Contained Examples (Verified on Linux x86-64, Linux AArch64, and macOS Apple Silicon)

- **`examples/math_stats` (Python, Typed Alien-S `.als`, `--allow-fp-simd`, `1.7 KB` `.o` / `20.3 KB` `.abi3.so`):** Measured against pure-Python loops over zero-copy PEP 3118 buffers: **109.78x faster** on 16K `float64` `saxpy_inplace` (`99.1%` less wall time, `1.24 ms` -> `0.01 ms`), **63.76x faster** on 16K `dot_f64` (`98.4%` less wall time, `0.72 ms` -> `0.01 ms`, `100.0%` fewer calls `16,389` -> `4`, `59.3%` lower peak heap `728 B` -> `296 B`), **40.82x faster** on 64 KB `sum_bytes`, and **15.68x faster** on 64 KB `count_byte`. Against CPython C built-ins, Alien still leads `sum()` and `math.sumprod` on `sum_bytes` and `dot_f64`, while C-level `bytes.count` outperforms the scalar `count_byte` loop.

![examples/math_stats zero-C Python abi3 Typed Alien-S efficiency across 4 numeric and byte-buffer kernels](docs/assets/math-stats-efficiency.svg)

- **`examples/text_codec` (Python, Hosted Pure Alien `.aln` `--lib --strict-c-abi`, `90.7 KB` `.o` / `101.0 KB` `.abi3.so`):** Measured against pure-Python loops: **15.66x faster** (`93.6%` less wall time, `6.23 ms` -> `0.40 ms`) on 72 KB `hash_bytes_view` and **2.21x faster** (`54.8%` less wall time, `0.88 ms` -> `0.40 ms`; C-level `bytes.count` outperforms scalar `count_lines_view`) on 72 KB `count_lines_view`, with GIL release and native `alien-render --lang py` review output.

![examples/text_codec zero-C Python abi3 Hosted Pure-Alien library efficiency](docs/assets/text-codec-efficiency.svg)

- **`examples/node_math` (Node.js, shared Typed Alien-S `stats_s.als` -> zero-C `.node`, `1.7 KB` `.o` / `20.2 KB` `.node`):** **1.99x faster than V8 JIT** on 64 KB `Buffer` `sum_bytes` (`49.7%` less wall time, `0.045 ms` -> `0.022 ms`), **1.11x faster** on 64 KB `count_byte`, and parity (`1.01x`-`1.02x`) on 16K `Float64Array` `dot_f64`/`saxpy_inplace` while cutting single-call net V8 `heapUsed` delta by **91.9%-92.4%** (`3,160 B` -> `240 B` on `sum_bytes`/`count_byte`/`saxpy_inplace`, `3,176 B` -> `256 B` on `dot_f64`), with generated `.js` wrapper, `.d.ts` declarations, and `.render.js` view.

![examples/node_math zero-C Node-API v8 efficiency across Float64Array and Buffer kernels](docs/assets/node-math-efficiency.svg)

## How Piecemeal Migration Works

1. **`scan` (Profile-Guided Seam Discovery):** Runs `cProfile` + Python AST analysis (`--target python`) or Node.js built-in V8 `inspector.Session` CPU profiling (`--target node`), separates repo host time from external JS/runtime/native time, grades candidate seams (`[A]` through `[D]`), warns on chatty FFI leaves, and recommends coarse coalescing seams.
2. **`build` (100% Zero-C Native Bridge Generation):** Compiles either a zero-GC Typed Alien-S `.als` slice (`--alien-s --out-obj --verify-ir`) or a hosted Pure-Alien `.aln` slice (`--lib --strict-c-abi`, with `--lib-tc=r15` on Linux x86-64), verifies the emitted `<slice>.h` ABI and reserved host symbols (`src/am_abi_check.aln`), emits a Pure Typed Alien-S bridge (`<slice>_pybridge.als` for Python `abi3` or `<slice>_nodebridge.als` for Node-API v8, plus optional `(als-extra "<file>.als")` custom host adapters), links directly with `ld` (zero `.c` files, zero `cc`, zero `Python.h`, zero `node_api.h`, zero `node-gyp`), and generates drop-in wrappers (`.py`/`.pyi`/`.render.py` or `.js`/`.d.ts`/`.render.js`) with an `ALIEN_MIGRATE_FALLBACK=1` rollback toggle.
3. **`render` (Target-Language Readability Views):** Renders `.aln` and `.als` slices into syntax-checked Python (`compile()`) or JavaScript (`node --check`) review views, with optional side-by-side comparison against the original source.
4. **`verify` (Differential Equivalence and Semantic Cliffs):** Fuzzes the Alien-backed drop-in against the pure-Python or pure-JS reference across empty inputs, integer widths, float `NaN`/`-0.0`/`Inf`, UTF-8 edge cases, mutable buffers, and exact exception parity.
5. **`bench` and `scorecard` (Honest Cumulative Gains):** Runs interleaved `A,B / B,A` timing rounds across Python or Node.js, reports wall time (plus Python call-count reduction and `tracemalloc` peak heap on Python, or signed net V8 `heapUsed` delta on Node.js), and combines multi-slice JSON receipts into one cumulative scorecard.

## Installation

Prerequisites:

- [Alien](https://github.com/alienlang/alien) toolchain (`alien`, `alien-compiler`, `alien-run`, `alien-fmt`, `alien-render`, `alien-ir-verify`) built from the commit pinned in `ALIEN_REV` and either placed on `PATH` or pointed to via `ALIEN_DIR`.
- System linker `ld` (plus `nm` when using `(custom-als ...)` symbol verification), Python 3.11+ (for `--target python`), and/or Node.js 16+ with N-API v8+ (for `--target node`). **No C compiler (`cc`), no `python3-dev` / `Python.h`, and no `node-gyp` / `node_api.h` are required.**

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

When `ALIEN_DIR` is omitted, `make` uses a sibling `../alien` checkout if present and otherwise discovers `alien` from `PATH`. `alien-migrate` discovers `alien`, `alien-render`, and the Alien stdlib automatically from `PATH` or via `--alien-dir` / `ALIEN_DIR`.

## Quick Start

```sh
# 1. Scan a Python or Node.js repo to rank migration seams
alien-migrate scan --target python --repo /path/to/repo/src --pythonpath /path/to/repo/src --workload "import mypkg; mypkg.run()"
alien-migrate scan --target node --repo /path/to/repo --workload "require('/path/to/repo').run()"

# 2. Build a zero-C Python abi3 slice or Node.js N-API .node slice
alien-migrate build --spec examples/math_stats/migrate.sexp --out /tmp/out-py-math
alien-migrate build --spec examples/node_math/migrate.sexp --out /tmp/out-node-math

# 3. Render any .aln or .als slice to readable Python or JavaScript
alien-migrate render --file examples/tomli_pilot/tomli_scanners.als --target python
alien-migrate render --file examples/math_stats/stats_s.als --target node
```

Run the repo gate and full Pure-Alien test suite (verified with `CC=/nonexistent/cc`):

```sh
make ALIEN_DIR=../alien install-hooks
make ALIEN_DIR=../alien CC=/nonexistent/cc check test
```

Reproduce any of the three live OSS pilots:

```sh
# hukkin/tomli (Python, 100% zero-C abi3)
git clone --depth 1 https://github.com/hukkin/tomli.git /tmp/tomli
"$ALIEN_DIR/build/alien-run" --lib-dir "$ALIEN_DIR/lib" --lib-dir src \
  examples/tomli_pilot/run_pilot.aln --tomli-dir /tmp/tomli --out /tmp/out-tomli --alien-dir "$ALIEN_DIR"

# pallets/markupsafe (Python, 100% zero-C abi3)
git clone --depth 1 https://github.com/pallets/markupsafe.git /tmp/markupsafe
"$ALIEN_DIR/build/alien-run" --lib-dir "$ALIEN_DIR/lib" --lib-dir src \
  examples/markupsafe_pilot/run_pilot.aln --markupsafe-dir /tmp/markupsafe --out /tmp/out-ms --alien-dir "$ALIEN_DIR"

# component/escape-html (Node.js, 100% zero-C Node-API v8)
git clone --depth 1 https://github.com/component/escape-html.git /tmp/escape-html
"$ALIEN_DIR/build/alien-run" --lib-dir "$ALIEN_DIR/lib" --lib-dir src \
  examples/escape_html_pilot/run_pilot.aln --escape-html-dir /tmp/escape-html --out /tmp/out-eh --alien-dir "$ALIEN_DIR"
```

## Repository Layout

- `src/`: Pure-Alien `alien-migrate` implementation (`cli.aln`, `am_spec.aln`, `am_abi_check.aln`, `am_py_als_bridge.aln`, `am_py_bridge.aln`, `am_node_als_bridge.aln`, `am_node_bridge.aln`, `am_render.aln`, `am_build.aln`, `am_scan.aln`, `am_verify.aln`, `am_bench.aln`).
- `examples/math_stats/` and `examples/node_math/`: Zero-GC Typed Alien-S (`.als`) numeric and byte-buffer slice examples for Python `abi3` and Node.js N-API.
- `examples/text_codec/`: Hosted Pure-Alien (`.aln` `--lib`) `c-bytes-view` slice example.
- `examples/tomli_pilot/`: Two-slice zero-C piecemeal migration pilot for `hukkin/tomli` (`tomli_scanners.als`, `tomli_tape.als`, `tomli_materializer.als`, `run_pilot.aln`).
- `examples/markupsafe_pilot/` and `examples/escape_html_pilot/`: Cross-language zero-C HTML escaping pilots sharing one `--verify-ir`-certified `html_escape.als` kernel across Python (`pallets/markupsafe`) and Node.js (`component/escape-html`).
- `tests/run_tests.aln`: Full offline Pure-Alien test suite (verified on Linux x86-64 with `CC=/nonexistent/cc`; `.github/workflows/ci.yml` defines CI jobs for Linux x86-64, Linux AArch64, and macOS Apple Silicon).
- `docs/`: Architecture design ([docs/design.md](docs/design.md)), `hukkin/tomli` pilot report ([docs/pilot-tomli.md](docs/pilot-tomli.md)), and benchmark SVG charts (`docs/assets/`).
