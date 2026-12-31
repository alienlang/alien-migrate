# The Generated Kernel ABI

This page covers what a kernel can receive and return through the generated
Python, Node, and Wasm bridges, with no hand-written `custom-als` code. Two
real Markdown libraries chose the newest pieces, because their useful text
transforms sat behind a list of strings and a second return value.

## What Stays Unsupported

The gaps below are deliberate, and the tool says so instead of guessing. A
node that needs one of them belongs in the host, behind a shim, or in a
hand-written `custom-als` materializer.

- **Host objects.** There's no object or handle type, and a handle alone
  wouldn't unlock the nodes that want one. An element tree or a token needs a
  protocol for reading and mutating the object behind the handle, so token
  producers, tree walkers, and match-object consumers stay in the host.
- **Regular expressions as values.** A kernel can't receive a compiled
  pattern, return one, or ask whether it's the default by identity. Patterns
  that callers may replace therefore stay host-side, along with the rules
  objects that carry them.
- **Mutable receivers and shared state.** The ABI has no `self` or `this`, no
  module state, and no identity-keyed caches. Constructors and resets stay
  put, and a shim may extract scalar fields before it calls a kernel.
- **Promises, callbacks, and functions.** Every generated call is synchronous
  and returns a value. Async functions, extension hooks, dispatch through
  data, generators, and iterators don't cross.
- **Dicts, sets, and nested containers.** The one container is a flat list of
  strings. There's no `dict[str, str]`, no set, no list of lists or tuples,
  no tuple input in Python, and no variable-length numeric list return.
- **Three or more returns, and narrow pairs.** A pair holds exactly two
  values drawn from `str-out`, `i64`, and `bool`. Floats, byte buffers,
  lists, and nullable components aren't pair components, and the parser
  names the limit when a manifest asks for more.
- **Nullable and untyped values.** There's no `str | None`, no optional or
  union type, and no `object`. A kernel that would return `None` for an index
  usually returns -1 instead, and the shim decides what that means.
- **Codepoint and Unicode semantics.** Strings arrive as UTF-8 bytes, so an
  index in a kernel counts bytes rather than Python codepoints or JavaScript
  code units. The bridge doesn't carry a Unicode database either, which
  leaves case folding and normalization to the host.
- **Rich errors.** The error channel carries a negative code and a fixed
  exception type. It can't format a message, name a class, or attach a
  position, so a shim still raises anything that needs detail.
- **Mutable input with an output buffer.** `mut-*` slices can't combine with
  `bytes-out`, `str-out`, `str-list-out`, or `pair`, because growing the
  buffer runs the kernel a second time. Variadic arguments and keyword
  arguments are out as well.

## The Types a Manifest May Declare

Parameters are `i64`, `int`, `u64`, `i32`, `u32`, `f32`, `f64`, `bool`,
`bytes`, `mut-bytes`, `str`, `str-list`, and the typed slices `f32-slice`,
`f64-slice`, and `i64-slice` with their `mut-` forms. Returns are those
scalars plus `void`, `err-i64`, `bytes-out`, `str-out`, `str-list-out`, and
`(pair A B)`. The buffer returns share one protocol, which the sections below
describe once.

```lisp
(fn "normalize_lines" (c-name "normalize_lines")
  (params (lines str-list)) (return str-list-out))
(fn "detab" (c-name "detab")
  (params (text str) (length i64)) (return (pair str-out str-out)))
(fn "escape_html" (c-name "escape_html")
  (params (src str)) (return str-out) (unchanged-from src))
```

`str-list` means `list[str]` in Python and `string[]` in Node and Wasm, and
the generated `.pyi` and `.d.ts` stubs say exactly that. A pair becomes a
Python tuple and a two-element JavaScript array, so `detab` can hand back its
prefix and remainder without a shim inventing an encoding.

## String Lists Cross as a Tape and Offsets

A `str-list` parameter reaches the kernel as two ordinary arguments: one
`(slice u8)` holding every string's UTF-8 bytes back to back, then UTF-8
offsets as `(ptr i64)` plus their count. The offsets always hold one more
entry than the list has strings, including for an empty list. String `i`
therefore runs from `offsets[i]` to `offsets[i+1]` in the tape, and the count
is one less than the offsets count.

```lisp
(def normalize_lines ((tape (slice u8)) (offs (ptr i64)) (noffs i64)
                      (out (slice u8 mut))) -> i64
  ;; count is (- noffs 1); line i is tape[(ptr-load-i64 offs i) .. (ptr-load-i64 offs (+ i 1)))
  ...)
```

The bridge checks the container and every element before the kernel runs. A
tuple, a set, a number inside the list, or a `None` raises a `TypeError`
naming the parameter, while list and string subclasses work in Python. The
JavaScript bridges snapshot the array length and read each element once, so an
accessor can't hand validation one value and encoding another. The result is
always a plain list of plain strings, since a subclass that crossed the
boundary doesn't come back as one.

A `str-list-out` return uses the same tape idea inside the one output buffer.
The kernel writes a little-endian `i64` count, then count-plus-one `i64`
offsets relative to the tape, and then the tape itself. `put-u64!` writes those
words, and an empty list is just 16 bytes. The bridge validates the count, the
monotonic offsets, and the exact total before it builds anything, so a
malformed buffer raises rather than reading out of bounds. Node and Wasm check
each string's UTF-8 on its own, because a tape can look valid as a whole while
two neighboring strings aren't.

## A Pair Holds Two Values, and No More

`(return (pair A B))` covers the tuple shapes the pilots actually found. Two
strings handle `detab` and the attribute helpers, a string and an `i64` handle
a remaining line plus its indent, two `i64` values handle code-span indexes,
and `bool` is there for a flag. The three-tuples in the blocker logs also need
a receiver, a config dict, or Unicode case folding, which is why this release
didn't build arbitrary tuples for them.

The layout is a 16-byte header followed by any string bytes in component
order. Each header word is little-endian. A `str-out` component stores its byte
length there, an `i64` stores itself, and a `bool` stores zero or nonzero. The
kernel returns 16 plus the string lengths, or the size it needs when the
buffer is too small. As with lists, the bridge checks the lengths against the
returned size and refuses a buffer that doesn't add up. Node and Wasm return an
`i64` component under the usual rule, as a number when it's safe and a bigint
when it isn't.

## Clean Strings Can Say "Unchanged"

`(unchanged-from src)` lets a `str-out` kernel return -1 to say that its result
is exactly the `str` parameter it names. The bridge then returns the original
host object, so Python callers see the same object by identity, subclass and
all, instead of a copy. That's the case that made a clean 60,000-character
escape run at 0.08x in the pilot, since the host's own scan returned its input
while `str-out` always copied.

The clause is opt-in, because -1 stops being an error code once it's present.
Other negative values still raise, and the parser insists that the clause name
a real `str` parameter on a `str-out` function. Naming the parameter matters
once a kernel takes several strings, since "unchanged" alone wouldn't say
which one it meant. The signal skips the output copy and the buffer growth, but
it doesn't make the kernel's own scan free, and Node and Wasm have already
copied the input by the time the kernel answers.

## Output Buffers, Spilled Arguments, and Retries

Every buffer return gets a 2,048-byte buffer first in Python and Node, or
4,096 bytes in Wasm. A kernel that needs more returns the exact size, and the
bridge allocates that much and calls it once more, up to a 256 MiB cap. Kernels
should therefore size their output before they write it. One that computes the
whole transform just to learn the length will do that work twice on large
input, which no bridge can undo for it.

Signatures that use six or more integer-register words before the output
buffer now build and run. Three `str` parameters already reach six words, as do
a string list plus a separator, and the compiler rightly refuses to put a stack
object in a stack-spilled call slot. The bridge counts the words, ignoring
floating-point parameters, and takes the first buffer from the heap for those
signatures. Everything else keeps the stack buffer, so ordinary escapers don't
pay for an allocation they never needed.

## Lone Surrogates Are Refused, Never Replaced

A lone surrogate doesn't survive a UTF-8 crossing, so the bridges refuse one
loudly instead of letting it become U+FFFD. Python raises
`UnicodeEncodeError` from the Unicode API itself, for plain strings and for
list elements alike. Node throws a `RangeError`: the bridge looks for U+FFFD in
the copied bytes with `memchr`, and it reads the UTF-16 code units only when it
finds one, which keeps the common path to a single library scan. Wasm asks
`isWellFormed` when the engine offers it. A real U+FFFD crosses untouched in
all three, and well-formed astral characters were never a problem.

If a migration has to preserve lone surrogates exactly, it needs a UTF-16 lane
of its own, the way the escape-html pilot does. The generated UTF-8 ABI won't
pretend to carry them.

## What the Copies Cost

There's no free way to hand a host list to native code, so the costs are worth
stating plainly. The win is one crossing for a whole document, not zero copies.

- **Python in:** a single `str` is zero-copy, since CPython hands over its
  cached UTF-8. A list can't be, because the strings live in separate objects,
  so the bridge copies each one into the tape and allocates the tape and the
  offsets. That's one copy of the bytes plus a few API calls per string.
- **Node in:** every string is copied to UTF-8, list elements included, though
  the elements go straight into the tape rather than through a buffer each. A
  list also allocates offsets and a temporary array of element handles.
- **Wasm in:** `TextEncoder` produces bytes and the wrapper copies them into
  linear memory, which is two copies per string. Wasm came almost free to
  implement, since its wrapper is plain JavaScript, but it isn't free to run.
- **Coming back:** the kernel writes strings into the output buffer, and the
  host copies each one again to build its own string objects. A list return
  also builds the list itself. The unchanged signal is the one path that skips
  this entirely.

Small inputs can still lose. A kernel that touches a dozen characters has to
beat a host builtin plus the crossing, and often it won't, which the pilots
measured rather than guessed. Lists help precisely because they move the
boundary from once per line to once per document.

## Limits and Errors

- **Argument and output-buffer caps:** a `str-list` argument may hold at most
  16,777,216 strings and 256 MiB of UTF-8. A kernel may also ask for an output
  buffer of at most 256 MiB when it needs a retry. Either cap raises
  `OverflowError` in Python and `RangeError` in Node and Wasm.
- **Malformed returned headers:** a returned list still faces the 16,777,216
  count cap, but the bridge treats an excessive count as a malformed layout
  rather than as a cap the caller exceeded. The same goes for a truncated
  header, offsets that don't start at zero or don't cover the tape exactly,
  and a pair whose string lengths don't add up. Python raises `RuntimeError`
  for `kernel returned a malformed str-list-out/pair buffer`, while Node and
  Wasm throw a plain `Error` with that message.
- **Kernel errors:** a negative return raises the manifest's `err-exc` type
  with the code, except for -1 on a function that declared
  `(unchanged-from ...)`. A retry that asks for still more room raises
  `RuntimeError` in Python and a plain `Error` in Node and Wasm.
- **Invalid UTF-8 out:** Node and Wasm validate returned strings and throw.
  Python raises `UnicodeDecodeError` from the Unicode API. Invalid bytes never
  turn into replacement characters.
- **Allocation:** a failed allocation raises `MemoryError` in Python and an
  out-of-memory error in Node. The bridge frees the tape, the offsets, and any
  output buffer on every path it owns.

`verify` understands the new shapes, so it doesn't need a special harness for
them. Its fuzzer draws empty, single, non-ASCII, and multi-line lists, and it
compares lists, tuples, and pair arrays element by element with types intact,
which keeps `True` from passing as `1`.

## Where the Kernel Signature Is Checked

The header check expands `str-list` to `const uint8_t *`, its length,
`const int64_t *`, and the offsets count, and it appends the output buffer to
every buffer return. A kernel whose signature drifts from the manifest fails
the build with the parameter that doesn't match. The ABI fingerprint covers the
pair components and the unchanged parameter too, so a packaged slice can't
quietly reuse a receipt from a different contract. Adding those fields moved
the fingerprint from v3 to v4. A build, verify, or bench receipt that still
carries v3 is stale, and the ledger says exactly that and asks for a rebuild,
rather than calling it a contract mismatch and leaving you to work out why.

## One Real Node, Re-Run

The Markdown pilot now carries `NormalizeWhitespace.run`, the clearest node its
blocker log named for `list[str]`. The shim extracts `md.tab_length`, which is
the only instance state the body reads, and the kernel does the rest in one
document crossing. It drops the placeholder bytes, rewrites carriage returns,
expands tabs by codepoint column, and empties later all-space lines while
keeping spaces on the very first one, because the upstream regex needs a
preceding newline.

- **1.10x end to end through Python** on upstream's 68 documentation files
  (7,989 lines, 312,396 characters): 3.857 ms to 3.497 ms medians over 15
  interleaved rounds, shim and both list copies included.
- **Parity held.** The pilot compares that node on 2,074 documents at five tab
  lengths, including every documentation file, and the unmodified upstream
  suite still has 1,238 tests passed and 52 skipped, out of 1,290 total.
- **The converter didn't become fast.** Its core documentation run measured
  136.945 ms against 134.586 ms upstream, so the migration remains slower
  overall. Normalizing whitespace was worth about 0.4 ms of a 135 ms run, while
  the chatty escapers had already cost more than that.

That split is the useful part. A coarse document node wins modestly against
several CPython C builtins and a regex, even with a sizing pass and a buffer
retry on larger files. It doesn't rescue nodes that cross the boundary
thousands of times.
