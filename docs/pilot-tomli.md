# Pilot Report: Piecemeal Migration of `hukkin/tomli` (100% Zero-C)

This report documents the end-to-end public open-source pilot of `alien-migrate`
(`--target python`, 100% zero-C Pure Typed Alien-S `abi3`) on
[`hukkin/tomli`](https://github.com/hukkin/tomli) (commit `43a86ade`, MIT
license, `938` LOC across 4 pure-Python files, `18` `unittest` cases including
all `744` BurntSushi `toml-test` valid and invalid files).

Both Slice 1 and Slice 2 build with `CC=/nonexistent/cc`: zero `.c` files, zero
`cc`, zero `Python.h`, and zero `datetime.h`, linked directly with bare `ld`
into CPython `.abi3.so` extensions that target the 3.11+ stable API.
Nobody has run this pilot on 3.11, though, and the configured host-version
matrix hasn't run live yet, so the measurements below speak for 3.14 alone.

## At a Glance

<p align="center">
  <picture><source media="(prefers-color-scheme: dark)" srcset="assets/tomli-efficiency-dark.svg"><source media="(prefers-color-scheme: light)" srcset="assets/tomli-efficiency-light.svg"><img src="assets/tomli-efficiency-light.svg" alt="hukkin/tomli Python abi3 efficiency" width="390"></picture>
</p>

All timings are live interleaved A/B medians measured end to end across the
real CPython 3.14 `abi3` boundary (`9` interleaved rounds on `hukkin/tomli`'s
official `benchmark/data.toml`, `3,893` bytes; Alien `-O2`, `--verify-ir`
certified `v128` SIMD kernel, 100% zero-C Pure Alien-S `abi3` bridge):

- **Slice 1 (Drop-in Leaf Scanners, `tomli_scanners.als`, `2,168 B` `.o`, `20,680 B` `.abi3.so`):**
  - **1.10x end-to-end speedup** (`9.4%` less wall time: `0.38 ms` -> `0.35 ms`).
  - **38.5% more Python calls** (`2,753` -> `3,814` calls/parse due to thin Python dispatch wrappers).
  - **100% test parity:** `17` passed, `1` skipped (`18` discovered `unittest` cases on Python 3.14).
- **Slice 2 (Coalesced Whole-Document Event-Tape Parser, `v128` SIMD `tomli_tape.als` + `tomli_materializer.als`, `12,264 B` `.o`, `61,600 B` `.abi3.so`):**
  - **10.51x end-to-end speedup** (`90.5%` less wall time: `0.383 ms` -> `0.036 ms`).
  - **99.9% fewer Python calls** (`2,751` -> `4` calls/parse).
  - **41.1% lower peak Python heap** (`18,861 B` -> `11,117 B` via `tracemalloc`).
  - **9.81x end-to-end speedup** (`89.8%` less wall time: `7.115 ms` -> `0.725 ms`, `99.99%` fewer calls `68,409` -> `4`, `34.1%` lower peak heap `912,144 B` -> `600,924 B`) on a reproducible 400-section TOML document.
  - **Shared cross-language kernel:** `examples/toml_node_pilot/` reuses the exact same `tomli_tape.als` over zero-C Node-API v8 (`2.00x`-`2.01x` faster than V8 JIT `smol-toml`, `711/711` BurntSushi parity).
  - **100% test parity with audited fast-path counts:** `17` passed, `1` skipped (`18` discovered `unittest` cases on Python 3.14); Slice 2 BurntSushi corpus audit confirmed **228/228 valid files** run 100% on the native Alien-S fast path (`0` fallbacks), **505/505 decodable invalid files** route to fallback and are rejected there (`0` false accepts), and `11` non-UTF-8 invalid files are skipped before UTF-8 decoding.

## Step 1: What `alien-migrate scan` Predicted Before Porting

Running `alien-migrate scan` against `hukkin/tomli` on `benchmark/data.toml`
(30 iterations, `90,611` profiled calls, `32.63 ms` pure-Python repo self time):

- Flagged the top self-CPU leaves as **Grade `[C]` chatty boundaries**:
  - `skip_chars` (`tomli/_parser.py:333`): `13.5%` self CPU across `19,410` calls (`226.6 ns/call`). Guidance: `chatty leaf: coalesce with caller loop`.
  - `key_value_rule` (`tomli/_parser.py:428`): `13.5%` self CPU across `2,190` calls (`2,010.8 ns/call`).
  - `parse_value`, `parse_key_value_pair`, `parse_key`, `skip_comments_and_array_ws`, `skip_comment`: all Grade `[C]` chatty leaves.
- Ranked **`loads` (`tomli/_parser.py:164`)** as **Grade `[A]` and the #1 Recommended Coarse Coalescing Seam**: `38.30 ms` inclusive across `30` calls (`1.28 ms/call`).

## Step 2: Slice 1 (Leaf Scanners) vs. Slice 2 (Coalesced Zero-C Seam)

- **Slice 1 (`examples/tomli_pilot/tomli_scanners.als`):**
  - Ported 7 pure character-scanning helpers (`skip_ws`, `skip_ws_nl`,
    `skip_bare_key`, `skip_comment`, `skip_comments_and_array_ws`,
    `scan_literal_str`, `scan_basic_str_plain`) to zero-GC Typed Alien-S.
  - Because `tomli._parser` uses Unicode codepoint indices while Alien slices
    are UTF-8 byte-indexed, Slice 1 takes the zero-copy Alien path whenever
    `src.isascii()` is true and falls back cleanly on non-ASCII strings.
  - Result: 100% behavioral parity, but only `1.10x` end-to-end gain because
    Python still crosses the FFI boundary hundreds of times per document.
- **Slice 2 (`examples/tomli_pilot/tomli_tape.als` + `tomli_materializer.als`):**
  - Coalesced the entire TOML 1.0/1.1 document scan into one GIL-released call
    to `lex_toml_tape(src, tape, stk)`.
  - Typed Alien-S scans the full UTF-8 document iteratively (explicit stack
    buffer up to `MAX_INLINE_NESTING = 400`, zero recursion, zero GC, zero
    libc, `--verify-ir` certified) and emits compact 16-byte events into a
    stack-resident 8 KiB tape buffer.
  - `examples/tomli_pilot/tomli_materializer.als` (100% Pure Typed Alien-S
    compiled with `--allow-extern-c --allow-static-mut`, declared via
    `(als-extra "tomli_materializer.als")` and `(custom-als "am_pyfn_loads_fast")`)
    walks the event tape in native code with stack-first `FlagMap` and `KeyBuf`
    structures, single-key / flat-array / flat-inline-table fast paths, 8-byte
    SWAR `\r` scanning, and CPython `abi3` calls aimed at the declared 3.11+ floor (zero `cc`,
    zero `Python.h`, zero `datetime.h`).
  - On negative lexer return codes, syntax/semantic errors, lone surrogates, or
    custom `parse_float` callbacks, the bridge delegates cleanly to upstream
    `tomli` so exact `TOMLDecodeError` messages, `lineno`, `colno`, callback side
    effects, and `RecursionError` semantics remain identical to upstream `tomli`.

## Step 3: Readability via Rendered Python Views

`alien-migrate build` automatically writes `tomli_scanners.render.py` and
`tomli_tape.render.py` (both verified with `python3` `compile(..., 'exec')`) so
Python maintainers can review every migrated branch, bounds check, and state
transition in plain typed Python while `.als` remains the single compiled
source of truth.

## Reproducing Locally

```sh
git clone --depth 1 https://github.com/hukkin/tomli.git /tmp/tomli
CC=/nonexistent/cc "$ALIEN_DIR/build/alien-run" \
  --lib-dir "$ALIEN_DIR/lib" --lib-dir src \
  examples/tomli_pilot/run_pilot.aln \
  --tomli-dir /tmp/tomli \
  --out /tmp/tomli-pilot-out \
  --alien-dir "$ALIEN_DIR"
```
