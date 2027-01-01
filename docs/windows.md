# Native Windows status

## At a Glance

- Native Windows `.pyd` and `.node` builds do not ship yet, and the tool keeps failing closed for them. The pinned Alien compiler can cross-compile the kernel and several important bridge pieces to Win64 COFF, but it can't compile the generated Python or Node bridge as a whole. Upstream `main` at `7d86d29b43caa6daca13fdb2e2cfc35e7d191ab3` doesn't change that answer.
- This isn't a linker problem that a `windows-latest` job could settle today. The bridge never becomes an object, so there's no `.pyd` or `.node` for Windows CI to load.
- `--target wasm` and `pack --matrix` remain the supported paths for Windows users. The matrix path produces a verified Win64 COFF kernel object, not a loadable extension.

The probe below used `alienlang/alien` at `4060d65450e1b006b1444548b70c2ed17afd9962`, which is the revision in `ALIEN_REV`. I built `examples/math_stats` and `examples/node_math` normally on Linux x86-64 first, because that gave me the exact generated bridges a user would get, then I compiled the kernel and each bridge for `x86-64-pc-windows-msvc` with the same compiler flags the build uses. Smaller probes then isolated each blocker that the first compiler error would otherwise have hidden. No Windows binary ran during this work, and nothing here claims otherwise.

## Rechecked against upstream main

I repeated the probe with a compiler built from `alienlang/alien` `main` at `7d86d29b43caa6daca13fdb2e2cfc35e7d191ab3`, rather than reading a feature list and hoping. The method was the one below: build `examples/math_stats` and `examples/node_math` normally on Linux x86-64 with the pinned toolchain, take the generated bridges a user actually gets, then compile the kernel and each bridge for `x86-64-pc-windows-msvc` with main's compiler and the flags `src/am_build.aln` uses. Smaller modules then isolated every blocker the first error would have hidden, and I ran each one against both compilers so the comparison didn't rely on memory.

Nothing moved. Main refuses the Python bridge on the typed `PyBuffer` pointer in `PyObject_GetBuffer` and the Node bridge on the `u8` argument to `napi_create_boolean`, with the same messages the pinned compiler prints. Behind those first errors, `alloca-fixed`, a `:borrowed` parameter, static storage beside `extern-c`, `leaf-addr` as a value, and a mutable output pointer that isn't a `local-buf` all still refuse, and a second module still can't write through an `extern-data` address. The pieces that worked still work, and they didn't drift either: the kernel without `--hidden`, the `text_codec` library, a statics-only pointer table, a `__imp_` data load, and a `local-buf` output pointer each came out byte for byte identical to the pinned compiler's object. The generated bridges also kept the shape counted below, so this wasn't a smaller bridge passing a test the real one would fail.

I repeated the bridge half of that check after integration, because the recheck above ran on bridges generated before the data ABI existed. That tree built `examples/math_stats` and `examples/node_math` with exactly the counts below, plus one data-tape error string and the helper that reads a substring range's two host words, and their receipts then carried ABI fingerprint v5 rather than v4. Both compilers refused both bridges with the messages above. A slice that actually uses a substring range and a record list doesn't do better: its kernel cross-compiles to the same 588-byte COFF object under either compiler, its word helper compiles on its own, and its Python and Node bridges stop on the same `PyBuffer` pointer and the same `u8` argument. Tuples and bytes fields by themselves didn't touch the native bridge emitters, so that check didn't rerun either compiler for them. Their move to fingerprint v6 didn't change the bridge shape, although the native codec that followed did, which is why it got a check of its own.

The native data codec did touch those emitters, so I checked the first blocker again with the pinned compiler. The example bridges keep the counts below and no longer carry the dead range-header helper, while a data slice with ranges, records, tuples, bytes, optionals, and matches, including Node shapes on both sides of its codec split, still stops on the same `PyBuffer` pointer in Python and the same `u8` argument in Node. I didn't peel back the blockers behind those first errors, because the generated bridge still never becomes an object. Data hasn't made Windows closer. COFF support is a compiler question rather than a contract one.

That settles the release question, and it doesn't earn a Windows-only emitter. I didn't recheck the link line, the import libraries, or a Windows runner, because there's still no bridge object for any of them to act on. The sections below describe the pinned probe, and its counts still match this tree. Both compilers gave the same messages on the bridges that existed for the recheck, while the native-codec data slice above was checked with the pinned compiler, so I won't claim upstream `main` saw that exact bridge. The dates and package versions they name stand as they were when that probe checked them, and no Windows binary has run since.

## What already works statically

Upstream has landed more than the current diagnostics suggest. These pieces compiled and, where it mattered, I checked the object with `objdump`:

- The `math_stats` kernel compiles to a 2,940-byte `pe-x86-64` object with `--verify-ir` once `--hidden` comes off the command line. Its four exports are external symbols, and a DLL link controls visibility through `/EXPORT`, so dropping `--hidden` for COFF is a small local change rather than an upstream blocker.
- Direct `extern-c` calls emit `IMAGE_REL_AMD64_REL32`, including `i32`, `u32`, `i64`, `u64`, `f32`, and `f64` arguments, arguments that spill to stack slots, read-only pointers, and mutable output pointers that point at a `local-buf`.
- `extern-data` also emits a RIP-relative `IMAGE_REL_AMD64_REL32`. A `__imp_` name gives the address of the import address table slot, which matters below.
- A statics-only module can hold strings, writable buffers, and a pointer table whose `static-addr` and `leaf-addr` entries become `.rdata` `IMAGE_REL_AMD64_ADDR64` relocations. Exported `static-buf` storage lands in `.bss`, and a function in that module can fill the tables.
- `const-cstr` works beside `extern-c`, `link-name` can spell `PyInit__math_stats_alien` exactly, and `--export-dll` writes the matching `/EXPORT:` directive into `.drectve`.
- The `text_codec` `.aln` library also cross-compiles in `alien-lib` mode without `--hidden`. The resulting object imports 21 Windows symbols, mostly from `kernel32` with a few socket calls, so linking it would need the Windows SDK import libraries. Nobody has linked or loaded it here.

## Why the generated bridges stop

The generated bridges combine features that upstream currently supports only in separate modules, plus a few features it doesn't support on COFF at all. I regenerated both bridges rather than carrying the v0.6.0 counts forward, and the codec check above found the example counts unchanged:

```sh
CC=/nonexistent/cc ./build/alien-migrate build --spec examples/math_stats/migrate.sexp --out /tmp/math-stats-out --alien-dir "$ALIEN_DIR"
CC=/nonexistent/cc ./build/alien-migrate build --spec examples/node_math/migrate.sexp --out /tmp/node-math-out --alien-dir "$ALIEN_DIR"
```

Counting declarations and forms in the generated `math_stats_pybridge.als` and `node_math_nodebridge.als` files gives the current shape. The Python bridge for `math_stats` has 36 `extern-c` declarations, 9 `extern-data` declarations, 14 static declarations (11 `static-data` and 3 `static-buf`), one `leaf-addr` table, 9 `:borrowed` helpers, and 9 `alloca-fixed` objects. The Node bridge is similar, with 37 `extern-c` declarations, 16 `:borrowed` parameters, and 52 `alloca-fixed` objects. The bridges have only grown since v0.6.0. These examples don't use the data boundary, so the native codec doesn't move any count above, and the data-slice check above is what covers that code.

### The kernel flags need a COFF branch

Compiling the kernel exactly as `src/am_build.aln` does today fails before code generation:

```text
xa_cli: error: --hidden is only supported on ELF64 and Mach-O64 targets; got x86-64-pc-windows-msvc
```

That's the easy one. `alien-s-argv` and `alien-lib-argv` should omit `--hidden` for COFF when the rest of the path exists.

### Typed host structures and C `bool` don't cross `extern-c`

The Python bridge stops on `PyObject_GetBuffer`, because the bridge passes a typed `PyBuffer` view rather than an untyped address:

```text
LispError: freestanding: extern-c py_get_buf: type (ptr pybuffer t) (supported types are i64/u64, i32/u32, f32/f64, c-ptr, (ptr T [mut]) for T in u8/u16/u32/u64/i32/i64/f32/f64, and (ptr void); use a pointer and an explicit length instead of a slice) is not supported on Windows COFF targets
```

Node stops even earlier in spirit, on the `bool` argument to `napi_create_boolean`:

```text
LispError: freestanding: extern-c np_mk_bool: type u8 (supported types are i64/u64, i32/u32, f32/f64, c-ptr, (ptr T [mut]) for T in u8/u16/u32/u64/i32/i64/f32/f64, and (ptr void); use a pointer and an explicit length instead of a slice) is not supported on Windows COFF targets
```

The same `u8` refusal hits a `bool` parameter in `alien-lib` mode. Upstream needs typed struct pointers in Win64 `extern-c` signatures and 8-bit scalar arguments, or it needs a documented typed equivalent that doesn't ask generated code to erase the ABI into `i64`.

### Stack objects and borrowed helpers aren't available

Retyping `PyBuffer` wouldn't finish the job. Bridges allocate `Py_buffer` views, Node argument arrays, result slots, error text, and 2 KiB output buffers with `alloca-fixed`, and helpers receive some of those objects through `:borrowed` parameters:

```text
LispError: freestanding: alloca-fixed is not supported on Windows COFF targets
LispError: freestanding: a :borrowed parameter is not supported on Windows COFF targets
```

A `local-buf` can stand in for some of these objects, and a probe that gives `PyObject_GetBuffer` a `local-buf` and then reads `PyBuffer.len` with an explicit offset does compile. The generated nesting doesn't map over mechanically, though, because `alloca-fixed` owns a scoped body, carries alignment and zero-initialization, and keeps host buffers released in reverse order. Upstream `alloca-fixed` and `:borrowed` support would let one bridge serve every platform.

### Statics, callbacks, and host calls can't share a module

This is the central structural blocker. A Python module definition and method table are writable statics, method names and docstrings are read-only statics, and the pointer table takes the address of each generated callback. `PyInit` then fills those tables and calls `PyModule_Create2`:

```text
LispError: freestanding: static storage in a module with extern-c (split the host bridge from the module that owns the statics) is not supported on Windows COFF targets
LispError: freestanding: leaf-addr is not supported on Windows COFF targets
```

The second message is for `leaf-addr` as a value. A statics-only pointer table can contain `leaf-addr`, as noted above, but the functions in that table then need to live in the statics module, and those callbacks are exactly the functions that call Python or Node.

Splitting the bridge sounds attractive until the writable tables enter the picture. A second module can name an exported table with `extern-data`, but it can't write through the resulting address:

```text
LispError: Alien-S: slice-from-addr requires a read-only slice binding
LispError: Alien-S: requires a (slice u8 mut) binding
```

There's a conceivable three-module workaround, and it's worth being precise about it. A statics module could own table-filling functions, a bridge module could export every callback by name, and a small initializer module could pass callback addresses from `extern-data` into the table fillers. Individual probes for the statics and initializer modules do compile. Turning that sketch into a product would still mean a Windows-only emitter, exported internal symbols, untyped host structures, and new rules for `custom-als` code, all before anyone had loaded the result. The release condition for Windows was that upstream had landed what the bridge needs. It hasn't, so this isn't the time to fork the bridge.

### Mutable pointers can only point at a `local-buf`

Win64 `extern-c` accepts a mutable output pointer only when it points at a `local-buf` or is null:

```text
LispError: Alien-S: a Windows extern-c output pointer must be a local-buf or null; passing on a parameter, a constant, static storage or another pointer is not supported
```

The bridge needs the other cases in normal operation. It passes writable static storage to `PyModule_Create2`, and the `bytes-out` and `str-out` retry path passes a heap buffer from `PyMem_Calloc` or `calloc` to the kernel before freeing it. Node also allocates heap storage for strings. Host buffers that a kernel mutates already travel as `i64` addresses in the generated kernel declaration, so they don't trip this particular check, but that erasure isn't a good reason to erase the remaining typed pointers too.

### Imported data needs one more load on Windows

The current Python bridge declares `PyExc_TypeError` and friends by their plain names and expects `extern-addr` to produce the symbol's address, as it does through the GOT on ELF and Mach-O. On COFF, `extern-addr` is a RIP-relative `lea`. Naming `__imp_PyExc_TypeError` therefore produces the address of the import slot, and generated code must load that slot before it has the address of `PyExc_TypeError`; raising the exception then needs a second load for the `PyObject*` value. Type symbols such as `PyBytes_Type` and `_Py_NoneStruct` need the first load, since their address is the value the bridge compares or returns.

This part is understood and a double-dereference probe compiles. It still needs a platform branch in the emitter, and it needs a live exception test, because an object dump can show the two loads but can't show that Python sees the right exception.

## Linking and CI, once the bridge compiles

No PE link was attempted here, for two separate reasons. There was no bridge object to link, and this Linux host has neither `link.exe` nor `lld-link`. The repository's Windows linker branch isn't a working link line yet either: it finds `lld-link` or `link` and supplies `/DLL /NOLOGO`, but the shared code still appends `-o <path>`, and nothing supplies `/OUT:`, an export, `/NOENTRY` or an entry point, `/NODEFAULTLIB`, or any import library.

An external linker doesn't break the zero-C rule. `AGENTS.md` already says to link directly with `ld`, and `resolve-ld-bin` in `src/am_build_link.aln` already treats `lld-link` and `link` as the Windows members of that same category. What the rule forbids is generated C, a C compiler, and headers such as `Python.h` or `node_api.h`. Linking Alien objects against a host's import library doesn't introduce any of those.

The import libraries are obtainable in CI without vendoring binaries:

- CPython's official NuGet package contains `tools/libs/python3.lib` beside `tools/python3.dll`. I checked the 3.12.9 package listing and confirmed that `python3.lib` carries the bridge's functions and data, including `__imp__Py_NoneStruct`, `__imp_PyBytes_Type`, and `__imp_PyExc_TypeError`. CI should pin the version and verify a checksum it records at adoption time.
- Node publishes `node.lib` for each release, for example under `https://nodejs.org/dist/v22.14.0/win-x64/node.lib`, and a request for that file returned `200` with a 2,674,128-byte body. Node's bridge also calls `malloc`, `calloc`, and `free`, so the link still needs a C runtime import library from the Windows SDK, and CI needs to prove that the chosen runtime initializes correctly in a DLL with no CRT entry point.
- Upstream's own `windows-host` workflow shows the runner shape: cross-build objects on Ubuntu, then use `vcvars64.bat` on `windows-latest` to get `link.exe`, `lld-link.exe`, the Windows SDK libraries, and `dumpbin`. That workflow links Alien executables with `/nodefaultlib` and an explicit entry point. A `.pyd` or `.node` is a DLL with no `DllMain` of ours, so the equivalent flags need their own live proof.

A Windows CI job becomes worth adding when the bridge objects exist. It would have to prove all of the following, because none of it follows from a clean object dump:

1. The link succeeds with only the pinned import libraries, and `dumpbin` shows the expected export, imports, base relocations for the `.rdata` pointer tables, and no unexpected CRT dependency.
2. CPython loads the `.pyd` from the exact output directory, calls every example export, raises each documented exception, mutates a buffer in place, and exercises both the stack and heap output paths.
3. Node loads the `.node`, registers every export, and passes the same value, buffer, and error checks the Linux and macOS suites run.
4. The native product path works too, not just a hand-assembled cross link. That means a Windows `alien-migrate` plus the Alien tools the build shells out to, including `alien-render` and `alien-ir-verify`, which aren't part of upstream's current Windows host bundle of `alien`, `alien-run`, `alien-fmt`, and `alien-compiler`.

## What would unblock this

Upstream support for the bridge as generated is the clean path. In practical terms that means `alloca-fixed`, `:borrowed`, typed struct pointers and `u8` scalars in Win64 `extern-c`, static storage and callback addresses in a module that also calls the host, and mutable pointers to static and heap storage. Some of those could arrive as one documented host-bridge capability rather than five separate features.

Once a pinned compiler accepts the generated bridges, the local work is comparatively small: omit `--hidden` for COFF, use `__imp_` data names with the extra load, write a real PE link line, find the Python and Node import libraries, and add the `windows-latest` job described above. Until then, failing closed is the honest behavior. A `.pyd` that nobody has loaded wouldn't be Windows support.
