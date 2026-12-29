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

![alien-migrate end-to-end zero-C speedup across Python abi3 and Node-API boundaries](docs/assets/perf-speedups.svg)

All numbers below are live interleaved A/B medians measured end to end across
real host boundaries on Linux x86-64 (Python 3.14 / Node.js v22, Alien `-O2`,
100% zero-C Pure Typed Alien-S bridges linked directly with `ld`):

- **Real Python OSS Pilot #1: [`hukkin/tomli`](https://github.com/hukkin/tomli) (938 LOC pure-Python TOML parser, MIT; 100% zero-C `abi3`):**
  - **10.32x faster end to end** (`90.3%` less wall time, `0.39 ms` -> `0.04 ms`) on `tomli`'s official `benchmark/data.toml` after Slice 2 coalesces `loads()` into a `--verify-ir`-certified Typed Alien-S event-tape parser (`tomli_tape.als`) plus a zero-C Pure Alien-S `abi3` tape materializer (`tomli_materializer.als`, `11.2 KB` `.o`, `62.1 KB` `.abi3.so`, zero `cc`, zero `Python.h`, zero `datetime.h`).
  - **99.8% fewer Python function calls** (`2,753` -> `5` calls/parse) and **40.6% lower peak Python heap** (`19,029 B` -> `11,304 B` via `tracemalloc`).
  - **10.68x faster end to end** (`90.6%` less wall time, `11.62 ms` -> `1.09 ms`, `39.1%` lower peak heap `1,412,220 B` -> `859,418 B`) on a reproducible 400-section TOML document.
  - **1.11x end-to-end** (`0.39 ms` -> `0.35 ms`) on Slice 1 alone (drop-in leaf scanners, `2.2 KB` `.o`), empirically confirming `alien-migrate scan`'s chatty-boundary warning.
  - **100% test-suite parity:** `17` passed, `1` skipped (`18` discovered `unittest` cases); BurntSushi corpus audit runs **228/228 valid files** on the native Alien fast path (`0` fallbacks) and rejects **505/505 decodable invalid files** via fallback (`0` false accepts). See [docs/pilot-tomli.md](docs/pilot-tomli.md).
- **Real Python OSS Pilot #2: [`pallets/markupsafe`](https://github.com/pallets/markupsafe) (Flask/Jinja2 HTML escaper, BSD; 100% zero-C `abi3`):**
  - Replaces `_native._escape_inner` (and `_speedups.c`) with a `--verify-ir`-certified branchless lookup-table Typed Alien-S kernel (`html_escape.als`, `5.5 KB` `.o`, `25.4 KB` `.abi3.so`).
  - **3.12x faster** on HTML snippets (`200 x 95 B`, `0.09 ms` -> `0.03 ms`, `83.1%` fewer Python calls), **2.94x faster** on a 64 KB HTML page (`0.19 ms` -> `0.06 ms`), and **2.35x faster** on clean ASCII text (`200 x 240 B`, zero-copy `Py_IncRef` fast path; clean non-ASCII text still caches CPython's internal UTF-8 view on first access) against CPython's built-in C `str.replace`.
  - **27 parity assertions and `tracemalloc` zero-leak verification passed** (empty, ASCII, 2-byte CJK, 4-byte emoji, proxy classes, `str` subclasses including clean lone-surrogate subclass identity, core `Markup` ops, and 20,000-iteration `tracemalloc` leak check).
- **Real Node.js OSS Pilot: [`component/escape-html`](https://github.com/component/escape-html) (Express.js HTML escaper, MIT; 100% zero-C Node-API v8):**
  - Reuses the **exact same `--verify-ir`-certified `html_escape.als` kernel** (operating on UTF-16 code units to preserve lone surrogates and matching exact JS `'' + value` coercion) compiled into a zero-C `_escape_html_alien.node` addon (`5.5 KB` `.o`, `24.8 KB` `.node`, zero C, zero `node_api.h`, zero `node-gyp`).
  - **1.84x faster than V8 JIT** on a 64 KB HTML page (`45.7%` less wall time, `0.33 ms` -> `0.18 ms`, `80.7%` lower net V8 `heapUsed` delta); on short per-call inputs, N-API UTF-16 string copying makes HTML snippets parity (`1.00x`, `85.9%` lower net V8 `heapUsed` delta) and clean text slower (`0.70x`) than V8's inline regex loop, reinforcing the coalescing rule that native bridges win on coarse documents or zero-copy buffers.
  - **30/30 upstream `component/escape-html` test cases plus 3 extra cases (2 long-string and 1 Unicode case) passed** (lone-surrogate and `valueOf`/default-hint coercion checks are covered in the offline test suite).
- **Bundled Self-Contained Examples (tested by CI across Linux x86-64, Linux AArch64, and macOS Apple Silicon):**
  - **`examples/math_stats` (Python, Typed Alien-S `.als`, `--allow-fp-simd`, `1.7 KB` `.o`):** **71.91x faster** (`98.6%` less wall time, `0.81 ms` -> `0.01 ms`) on a 16K-element `float64` dot product over zero-copy `array('d')`.
  - **`examples/text_codec` (Python, Hosted Pure Alien `.aln` `--lib --strict-c-abi`):** **14.91x faster** (`93.3%` less wall time, `5.68 ms` -> `0.38 ms`) on a 72 KB byte-buffer hash, rendered directly via `alien-render --lang py`.
  - **`examples/node_math` (Node.js, Typed Alien-S `.als` -> zero-C `.node`):** Zero-copy `Buffer`/`Uint8Array`/`Float64Array` numeric and byte-buffer kernels with generated `.js` wrapper, `.d.ts` declarations, and `.render.js` view.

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
