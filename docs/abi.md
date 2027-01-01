# The Generated Kernel ABI

This page covers what a kernel can receive and return through the generated
Python, Node, and Wasm bridges, with no hand-written `custom-als` code. Two
real Markdown libraries chose the newest pieces. Their text transforms sat
behind a remaining-source string, a flat token or options object, and a regex
that callers are allowed to replace, so v0.8.0 adds substring ranges, flat
records, and a match tape for exactly those shapes.

## Supported Scope: Data Boundaries, Not Host Objects

The new types move a snapshot of declared data, and that's the whole claim.
A substring is a range of text, a record is the fields the manifest names, a
list of records is those fields repeated, and a match is what one host regex
run already found. The kernel works on bytes the wrapper made for this call,
so nothing it does reaches back into the host.

- **No identity.** Two fields that held the same host string or object don't
  stay the same thing, a record that appears twice in a list becomes two
  records, and a kernel can't ask whether a regex rule is the default one.
  Results don't preserve identity either: Python gets plain `dict`, `list`,
  and `str` values, while Node and Wasm get plain objects and arrays.
- **No cycles.** A manifest schema has a fixed depth, and the encoder reads
  only that depth, so a token that points at itself through an undeclared
  field loses that link instead of looping. A declared link back to the same
  object is read again as data at each declared level and it isn't rejoined
  on the way out.
- **No getters or prototypes across the boundary.** An accessor may supply a
  declared field on the way in, and the wrapper reads that field once, but
  the accessor itself doesn't cross. Returned records have no class, no
  prototype beyond the ordinary one, and no methods, and a Python `str` or
  `dict` subclass doesn't come back as one.
- **No mutation visible to the host.** Inputs are snapshots taken before the
  kernel runs, so editing a token or an options object during the call isn't
  something the kernel can see or cause. A kernel that conceptually updates
  a record returns a new one, and the shim decides whether to assign it.
- **No callbacks into the host.** A kernel can't call `parseInline`, a
  renderer hook, an extension processor, or a regex. Work that needs one of
  those keeps its loop in the host and calls a kernel once per coarse piece.
- **No element trees.** There's still no `etree.Element`, DOM node, or handle
  to one, because a handle without a protocol for parents, children, text,
  and mutation wouldn't express the nodes that want one.

### What that means for the repositories we measured

Python-Markdown's blocker log counted 204 unmigrated Wave-0 and Wave-1
nodes, and most of them stay where they are. The 78-node object group is
mostly element trees, constructors, and `handleMatch` methods that build an
element, so a match tape can carry the text computation inside a shim for
some of them without moving the node itself. Mutable receivers (34 nodes),
registry dispatch (22), and the host's own work don't move at all. Flat
config fields can cross as a record, but config values typed `Any`, stash
dicts holding elements, and caches the body mutates still block most of the
13 dict and set nodes. Substring ranges make the eight codepoint-index nodes
tractable only where the body is really text plus indices; delegating to the
standard library's `HTMLParser` or caching by string identity remains host
work.

Marked has the same shape in different proportions. Flat token fields, a
token-or-nothing return, and plain options can now cross when the token
carries no nested `tokens` list and the body doesn't call back through
`this`, which covers part of its 43-node token and options group and leaves
the renderers that call `parseInline` in TypeScript. The 15 regex nodes
improve only at the consumer end, since the host still owns rules plumbing,
identity checks, and every `exec` or `test` call. `WeakMap` lexer state,
extension hooks, promises, and in-place token-array mutation don't become
expressible, and we aren't counting any node as unlocked by a type alone.

## What Stays Unsupported

The gaps below are deliberate, and the parser or wrapper says so instead of
guessing. A node that needs one of them belongs in the host, behind a shim,
or in a hand-written `custom-als` materializer.

- **Host objects and element trees.** There's no object or handle type, and
  the supported scope above explains why a handle alone wouldn't help.
- **Regular expressions as values.** A kernel can't receive a compiled
  pattern, return one, run it again, or ask whether it's the default by
  identity. It can't ask for Unicode case folding either, since no Unicode
  database crosses. Patterns that callers may replace stay host-side.
- **Mutable receivers and shared state.** The ABI has no `self` or `this`, no
  module state, and no identity-keyed caches. A shim may extract declared
  fields as a record, but constructors and resets stay put.
- **Promises, callbacks, and functions.** Every generated call is synchronous
  and returns a value. Async functions, extension hooks, dispatch through
  data, generators, and iterators don't cross.
- **General dicts, sets, and nested containers.** A record has fields the
  manifest names, so an arbitrary `dict[str, str]`, a set, a list inside a
  record, nested token lists, and variable-length numeric lists stay out.
  There's no `object`, and the only union is an optional around one stated
  type. Record fields don't include `bytes` either, and an optional can't
  wrap another optional or a record list.
- **Python tuples and attribute objects as records.** A Python record is a
  `dict`, and a returned record is a new plain `dict`. A tuple, a named
  tuple, and an object whose fields live in attributes don't become records
  because their shape is fixed, so libraries whose records are
  `(operation, text)` tuples can't hand those lists to a kernel as they
  stand. Converting every tuple in a shim is a container walk with its own
  cost, not the generated boundary this page describes, and a pilot that
  needs the tuple form should say so before it writes kernels.
- **Three or more pair returns.** A pair holds exactly two values drawn from
  `str-out`, `i64`, and `bool`. A flat record return covers named results,
  but anonymous tuples and lists inside records aren't pair components.
- **Rich errors.** The kernel error channel carries a negative code and a
  fixed exception type. It can't format a message, name a class, or attach a
  position, so a shim still raises anything that needs detail.
- **Host services inside the kernel.** There's no clock, so a deadline a
  loop checks as it runs can't move with the loop, and there's no Unicode
  database, so alphanumeric and whitespace classes, normalization, and case
  folding stay where the interpreter's tables are. Generating tables from
  whichever interpreter built a slice isn't a substitute, since they'd
  drift from the interpreter that runs it.
- **Mutable input with an output buffer, and other combinations.** `mut-*`
  slices can't combine with any output-buffer return, records included,
  because growing the buffer runs the kernel a second time. Data types
  require `(mode alien-s)` and can't combine with `custom-als`, whose bridge
  owns its host arguments. Variadic and keyword arguments are out as well.

## The Types a Manifest May Declare

Parameters are `i64`, `int`, `u64`, `i32`, `u32`, `f32`, `f64`, `bool`,
`bytes`, `mut-bytes`, `str`, `str-list`, `substr`, `match`, a data form, and
the typed slices with their `mut-` forms. Returns are those scalars plus
`void`, `err-i64`, `bytes-out`, `str-out`, `str-list-out`, `(pair A B)`, and
a record, record-list, or optional form. The buffer returns share one
protocol, which the sections below describe once.

```lisp
(fn "first_line" (params (src substr)) (return str-out))
(fn "render"
  (params (tok (record Token (type str) (raw str) (depth i64)
                 (text (optional str))
                 (span (record Span (lo i64) (hi i64)))))
          (opts (record Options (breaks bool) (gfm bool))))
  (return str-out))
(fn "space" (params (src substr))
  (return (optional (record Token (type str) (raw str)))))
(fn "handle" (params (m match) (data substr)) (return (optional str)))
```

Record and field names are symbols, and the manifest reader folds symbol
case, so quote a mixed-case field to keep it: `("baseUrl" (optional str))`.
Quoting is also how a keyword field such as `class` keeps its spelling,
although it would parse either way. The parser refuses `__proto__`, duplicate
fields, more than 64 fields, and nesting past four record levels.

## Substring Ranges, and What Their Offsets Mean

A `substr` parameter named `src` takes three host arguments, `src`,
`src_start`, and `src_end`. The wrapper hands the kernel the range's UTF-8
bytes as a `(slice u8)`, then the range's start and its length in host units
as two `i64` values. It doesn't send the document, and it doesn't tell the
kernel the document's length.

Offsets at the host boundary are never bytes:

- **Python** counts codepoints, exactly as `len(s)` and `s[a:b]` do. A
  boundary can't split a codepoint, although it can split a combining
  sequence, because codepoints aren't graphemes.
- **Node and Wasm** count UTF-16 code units, exactly as `s.length` and
  `s.slice(a, b)` do. A boundary between the halves of a surrogate pair
  raises `RangeError`, including for an empty range at that position.
- **The kernel** sees UTF-8 bytes plus the start and length in the host's
  units. Leading UTF-8 bytes count codepoints, and a four-byte sequence
  counts as two UTF-16 units, so an index kernel can answer in the units its
  own host uses. A kernel is built for one slice, and the manifest doesn't
  pretend its index arithmetic is portable between hosts.

There's no clamping and no negative indexing. Offsets must be integers with
`0 <= start <= end <= length`, and anything else raises `IndexError` in
Python or `RangeError` in Node and Wasm, with the units named in the message.
A lone surrogate inside the range also refuses loudly, through
`UnicodeEncodeError` in Python and `RangeError` in JavaScript, while one
outside the range isn't looked at. Invalid text never becomes replacement
characters. This is the codepoint-aware boundary Python-Markdown's index
nodes needed: a shim passes `data`, the codepoint start it already has, and
the end, and the kernel doesn't decode the document to find its place.

## Flat Records, Optionals, and Lists of Records

Fields are `i64`, `bool`, `f64`, `str`, `substr` on input, `(optional T)`, or
a nested flat `(record ...)`. A top-level optional may wrap a scalar, a
string, or a record, and a record-list is a count followed by that many
records. Records are `dict` values in Python and plain objects in Node and
Wasm, and the TypeScript declarations spell out every field. Python stubs say
`dict[str, object]`, because a generated stub can't name a `TypedDict` it
didn't declare, and we didn't invent one per schema.

The tape is sequential and unaligned, beside the string list rather than
inside it. Every word is little-endian:

- `i64`, `bool` (0 or 1, strictly), and `f64` bits each take eight bytes.
- A string is an `i64` byte length and then its UTF-8. A substring field adds
  its base and host length before that length, and its host value is a
  `(string, start, end)` tuple or `[string, start, end]` array.
- An optional is a tag word, 0 or 1, and then the value when it's present.
- Records write their fields in declaration order, nested records inline.
- A record-list writes an `i64` count and then each record in order.

Python reads each declared key of a `dict` once, and JavaScript reads each
declared property once, with list lengths snapshotted and elements read once
each. A getter that changes its answer therefore can't show validation one
value and encoding another, which is the trick round 2 of v0.7.0 found in
string lists. Extra fields aren't read at all. A missing optional field is
absent, and so are `None` in Python and both `null` and `undefined` in
JavaScript. Absent always comes back as `None` or `null`, with the field
present, so a library that distinguishes missing from `null` needs its shim
to keep that distinction. Types are checked as declared: a `bool` isn't an
`i64` in Python, `1` isn't a boolean, and JavaScript `i64` fields accept a
safe integer or a bigint and answer under the usual number-or-bigint rule.

Returned tapes get validated whole before any host value is built. The
wrapper walks the entire layout first, checking tags, booleans, counts,
lengths against the remaining buffer, each string's UTF-8, and that the walk
ends exactly at the end, and only then does it walk again to build values. A
malformed tape raises `RuntimeError` in Python or `Error` in Node and Wasm,
and invalid UTF-8 raises `UnicodeDecodeError` in Python. Input tapes share
the caps the rest of the ABI already has: 256 MiB, and 16,777,216 records in
a list.

## A Match Tape, With the Regex Staying on the Host

The shim runs the host's own regex first, including a rule a caller replaced,
and passes the result as `match`. Python accepts an `re.Match` or `None`.
Node and Wasm accept a `RegExp` exec result or `null`, and the regex needs
the `d` flag, because without its `indices` there are no group spans to send.

The tape starts with a present tag. A present match then carries the subject
range, the group count including group 0, and each group in order: its start
and end in host units, its name as a string, and its text length and text,
with -1 where a group didn't participate. Python takes the subject range
from `pos` and `endpos` and names every group, unmatched ones included.
JavaScript's exec result doesn't record `lastIndex`, so its subject range is
the whole input, and an unmatched named group arrives unnamed rather than
guessed, since only a matched group's span array can be tied back to its
name. Group text comes from the snapshotted input and span, not from a second
read of the result, so accessors can't disagree with themselves.

The subject text itself doesn't cross, because that would copy the document
the range types exist to avoid. A kernel that needs context takes a `substr`
beside the match. It also can't ask whether the rule is the default, run the
pattern again on new text, recompile a changed rule, or fold Unicode case.
Marked's identity checks and Markdown's configurable processors therefore
keep their loops in the host, while the group computation inside a
`handleMatch` shim can finally cross.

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
a receiver or Unicode case folding as well, and a named record return now
covers the flat ones, so arbitrary tuples still didn't earn their place.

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
a string list plus a separator, or a substring plus a record, and the compiler
rightly refuses to put a stack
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

## What the Copies Cost, Measured

There's no free way to hand host data to native code, and these two halves
didn't come out the same way.

- **A small range over a large document wins where the copy was the problem.**
  Taking the first 74-character line of a 185,000-character document through
  Node took 4.3 microseconds as a range against 146 microseconds as a plain
  `str`, about 34x, because the plain string copies the whole document to
  UTF-8 and the range doesn't. A sweep of 834 `firstLine`-shaped calls at
  increasing positions took 61.5 ms when each call sliced a suffix in the host
  and crossed with it, and 3.5 ms with ranges.
- **Python depends on what the shim was doing.** A warm plain `str` is
  zero-copy, since CPython hands over its cached UTF-8, so the same first line
  took 0.25 microseconds that way and 1.7 microseconds as a range, which pays
  for a slice and an encode of its own. The sweep is the realistic shim,
  though: slicing a suffix per call copies it, and 834 of those took 28.3 ms
  against 1.4 ms with ranges. A range also gives the kernel codepoint
  offsets, which the zero-copy bytes never did.
- **Records buy expressibility, not speed, on trivial work.** Raising the
  depth of 1,000 marked-shaped tokens took 9.5 ms through Python and 2.4 ms
  through Node or Wasm, while the host loop that does only that took 0.21 ms
  and 0.031 ms. One token round trip was about 11 microseconds in Python and
  8 in Node, and a match group was about 6 and 5. The wrapper walks every
  declared field in the host, and the decoder walks the tape twice, so a
  record boundary pays only when the kernel does real work per record or one
  coarse crossing replaces thousands of chatty ones.
- **Wasm came almost free to implement and isn't free to run.** It shares the
  JavaScript data runtime, then copies tapes into linear memory and results
  back out. Its range and token numbers landed close to Node's on this
  workload, but a plain `str` still pays an encode plus a linear-memory copy.

Those are medians of nine rounds on one Linux x86-64 machine, with a synthetic
document of 74-character non-ASCII lines and deliberately trivial kernels.
They measure the boundary, and they aren't a re-run of either library, whose
kernels would do more work per crossing and whose shims we didn't rewrite.
Small inputs can still lose to a host builtin plus the crossing, which the
pilots measured rather than guessed.

The older list costs haven't changed. Python copies list elements into a tape
with offsets, Node copies every string to UTF-8, and returned strings get
copied again to become host objects. The unchanged signal is still the one
path that skips that entirely.

## Limits and Errors

- **Argument and output-buffer caps:** a `str-list` or record-list argument may
  hold at most 16,777,216 items, and any tape may hold at most 256 MiB. A kernel may also ask for an output
  buffer of at most 256 MiB when it needs a retry. Either cap raises
  `OverflowError` in Python and `RangeError` in Node and Wasm.
- **Malformed returned headers:** a returned list still faces the 16,777,216
  count cap, but the bridge treats an excessive count as a malformed layout
  rather than as a cap the caller exceeded. The same goes for a truncated
  header, offsets that don't start at zero or don't cover the tape exactly,
  and a pair whose string lengths don't add up. Python raises `RuntimeError`
  for `kernel returned a malformed str-list-out/pair buffer`, while Node and
  Wasm throw a plain `Error` with that message. A data tape that doesn't add
  up gets `kernel returned a malformed data tape` the same way.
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

`verify` fuzzes the shapes it can draw honestly. Its drivers build ranges,
records, record-lists, and optionals from the manifest schema, and they
compare dicts and objects field by field with types intact, which keeps
`True` from passing as `1`. It refuses a `match` export by name, because it
doesn't know the caller's regex, so that node needs a domain harness that runs
the real pattern. The contract drafter follows the same line: stated Python
optionals and matches and inline TypeScript object types draft, while named
tokens, dicts, elements, regexes, and a returned `undefined` stay TODOs with
the reason attached.

## Where the Kernel Signature Is Checked

The header check expands `str-list` to `const uint8_t *`, its length,
`const int64_t *`, and the offsets count. A `substr` expands to the range
bytes, their length, the base, and the host length; records, record-lists,
optionals, and matches expand to one tape and its length; and the check appends
the output buffer to every buffer return. A kernel whose signature drifts from
the manifest fails the build with the parameter that doesn't match.

The ABI fingerprint covers every data schema as well, so a packaged slice can't
quietly reuse a receipt from a different contract. The host-version probe
asserts that both its ledger bridge and its data slice carry `v5|`, although
that assertion only becomes old-host evidence when the live CI matrix runs.
Adding those fields moved the fingerprint from v4 to v5. A build, verify,
or bench receipt that still
carries v3 or v4 is stale, and the ledger says exactly which receipt it was,
which fingerprint it carries, and that this build writes v5. It doesn't call
the receipt a contract mismatch and leave you to work out why.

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
