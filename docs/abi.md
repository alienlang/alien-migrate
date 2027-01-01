# The Generated Kernel ABI

This page covers what a kernel can receive and return through the generated
Python, Node, and Wasm bridges, with no hand-written `custom-als` code. Two
real Markdown libraries chose most of the newest pieces. Their text transforms
sat behind a remaining-source string, a flat token or options object, and a
regex that callers are allowed to replace, so v0.8.0 adds substring ranges,
flat records, and a match tape for exactly those shapes. Integration then
found that the release's own computation pilot doesn't use dict-shaped records
at all: its diffs are `(operation, text)` tuples. A positional form therefore
joins the named one over the same tape, with bytes fields beside it, because
the pilot criteria had already allowed bytes in a record.

Python now reads and builds those values in the generated native bridge, per
schema and in pure Alien like the rest of the bridge. Node splits the work at
generation time, from the manifest: its addon keeps the shapes that measured
faster there, while its wrapper keeps the shapes where JIT-compiled JavaScript
beat public Node-API. Wasm uses the generated JavaScript codec for everything,
because there's no native bridge there. The tape didn't change by one byte,
and neither did the contract around it.

## Supported Scope: Data Boundaries, Not Host Objects

The new types move a snapshot of declared data, and that's the whole claim.
A substring is a range of text, a record or a tuple is the fields the
manifest names, a list of either is those fields repeated, and a match is
what one host regex run already found. The kernel works on bytes the bridge
made for this call, so nothing it does reaches back into the host.

- **No identity.** Two fields that held the same host string or object don't
  stay the same thing, a record that appears twice in a list becomes two
  records, and a kernel can't ask whether a regex rule is the default one.
  Results don't preserve identity either: Python gets plain `dict`, `tuple`,
  `list`, `bytes`, and `str` values, while Node and Wasm get plain objects,
  arrays, and `Uint8Array` values.
- **No cycles.** A manifest schema has a fixed depth, and the encoder reads
  only that depth, so a token that points at itself through an undeclared
  field loses that link instead of looping. A declared link back to the same
  object is read again as data at each declared level and it isn't rejoined
  on the way out.
- **No getters or prototypes across the boundary.** An accessor may supply a
  declared field on the way in, and the codec reads that field once, but
  the accessor itself doesn't cross. Returned records and tuples have no
  class, no prototype beyond the ordinary one, and no methods. A Python
  `str`, `dict`, or tuple subclass doesn't come back as one, and neither does
  a named tuple, although a named tuple works on the way in.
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

The gaps below are deliberate, and the parser or codec says so instead of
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
  type. An optional also can't wrap another optional or a list. I checked the
  list case against the tape before leaving it here. The code generator
  already recurses over schemas, so a record-list field would be cheap to
  wire up, but
  it wouldn't carry either shape the diff pilot actually has: its line list is
  a `list[str]`, which needs an element type the record tape doesn't have, and
  its patch is an attribute object, which no list field turns into a record.
  A general list field would still need rules for strings, numbers, bytes,
  and optionals, and it would quietly retire the word flat from this page.
  That's a contract of its own, not a detail that falls out of recursion.
- **Python attribute objects as records.** A declared Python record is a
  `dict`, and a declared tuple is a `tuple`. An object whose fields live in
  attributes, such as diff-match-patch's `patch_obj`, doesn't become either
  one because its shape is fixed, and the codec won't go looking through
  `__dict__` for fields the manifest named in another form. JavaScript has
  the looser half of this rule, since reading declared properties is what an
  object is for there, but the class and prototype still don't cross.
- **Three or more pair components.** A pair holds exactly two values drawn
  from `str-out`, `i64`, and `bool`. Wider results declare a tuple or a
  record, whose fields the manifest names, and a list still isn't a field.
- **Rich errors.** The kernel error channel carries a negative code and a
  fixed exception type. It can't format a message, name a class, or attach a
  position, so a shim still raises anything that needs detail.
- **Host services inside the kernel.** There's no clock and no Unicode
  database. Diff-match-patch shows the bounded shim answers one library can
  carry: the host translates a deadline into a calibrated work budget, with
  an approximate cut point when that deadline expires mid-diff, and it passes
  alphanumeric and whitespace classes for the distinct non-ASCII characters
  in the call. Neither becomes a boundary capability. Normalization and case
  folding stay where the interpreter's tables are, and generating tables
  from whichever interpreter built a slice isn't a substitute, since they'd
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
a record, tuple, list of either, or optional form. The buffer returns share
one protocol, which the sections below describe once.

```lisp
(fn "first_line" (params (src substr)) (return str-out))
(fn "render"
  (params (tok (record Token (type str) (raw str) (depth i64)
                 (text (optional str))
                 (span (record Span (lo i64) (hi i64)))))
          (opts (record Options (breaks bool) (gfm bool))))
  (return str-out))
(fn "cleanup"
  (params (diffs (tuple-list Diff (op i64) (text str))))
  (return (tuple-list Diff (op i64) (text str))))
(fn "space" (params (src substr))
  (return (optional (record Token (type str) (raw str)))))
(fn "handle" (params (m match) (data substr)) (return (optional str)))
```

Record, tuple, and field names are symbols, and the manifest reader folds
symbol case, so quote a mixed-case field to keep it:
`("baseUrl" (optional str))`. Quoting is also how a keyword field such as
`class` keeps its spelling, although it would parse either way. The parser
refuses `__proto__`, duplicate fields, more than 64 fields, and nesting past
four record or tuple levels. A tuple keeps its field names for the manifest
and for error messages. They don't become positions with a second spelling,
and the host value carries positions alone. Every other internal-looking
name stays ordinary data, including `length`, `buffer`, `byteLength`,
`constructor`, and `toString`.

### Which JavaScript Fields Count as Present

The nearest property descriptor in the prototype chain decides a JavaScript
record field, and the codec doesn't try to recognize any prototype. Apart from
the one exception below, a field counts as present when that descriptor's one
read gives something other than `undefined`, so an explicit `undefined` and an
accessor without a getter are absent for an optional and missing for a required
field. An own property counts whatever it holds, which means an own function
fails the declared type instead of quietly disappearing. An inherited ordinary
field supplies the value too, whether it's a data default or an accessor, and
the codec reads it once. That covers a class getter for `depth`, a prototype
default for `length` or `slice`, and the other internal-looking names alike,
because ordinary names keep the language's own lookup: a class method called
`slice` is present and fails an `i64` field rather than reading as missing.

The only inherited values that don't count are function-valued data
properties under the eleven names JavaScript itself puts in an ordinary
object's chain: `constructor`, `toString`, `valueOf`, `hasOwnProperty`,
`toLocaleString`, `isPrototypeOf`, `propertyIsEnumerable`,
`__defineGetter__`, `__defineSetter__`, `__lookupGetter__`, and
`__lookupSetter__` (`__proto__` itself stays refused). Those are methods and
constructors rather than data, and no declared type accepts a function, so
an optional one reads as absent and a required one reports a missing field.
It doesn't matter who put the function there. A plain object, an object from
another realm, a class instance whose prototype carries its own
`constructor`, a subclass that overrides `toString` with a method, and a
`Date` all get the same answer, because the rule looks at the descriptor it
found instead of guessing which prototype that descriptor sits on.

Data and accessors under those same eleven names still count, wherever they
sit. A numeric `toString` on a caller's own null-root prototype supplies the
field even when that prototype carries a `constructor` backlink, and so does
a getter on a class extending `null`, read once with the record as its
receiver. An accessor that returns a function is present in the same way an
own function is, so it fails the declared type. Shadowing follows the nearest
descriptor in both directions: an own `undefined` hides a prototype number,
an inherited method hides a number farther up the chain rather than letting
the codec walk past it, and an own number hides a prototype getter without
running it. Only schemas that declare one of the eleven names on an input
record carry the helper that walks descriptors, so ordinary records keep the
generated code they had. A `Proxy` can answer a `get` without any descriptor
behind it, and JavaScript offers no reliable way to tell one from its target,
so a field that exists only in a trap isn't a record field anyone should rely
on.

## Substring Ranges, and What Their Offsets Mean

A `substr` parameter named `src` takes three host arguments, `src`,
`src_start`, and `src_end`. The codec hands the kernel the range's UTF-8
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
An integer too large for a JavaScript number to name safely is out of range in
the same way, whether it arrived as a number or a bigint. A fraction, `NaN`,
or an infinity isn't an index at all, so those stay `TypeError`.
A lone surrogate inside the range also refuses loudly, through
`UnicodeEncodeError` in Python and `RangeError` in JavaScript, while one
outside the range isn't looked at. Invalid text never becomes replacement
characters. This is the codepoint-aware boundary Python-Markdown's index
nodes needed: a shim passes `data`, the codepoint start it already has, and
the end, and the kernel doesn't decode the document to find its place.

## Flat Records, Tuples, Optionals, and Their Lists

Fields are `i64`, `bool`, `f64`, `str`, `bytes`, `substr` on input,
`(optional T)`, or a nested flat `(record ...)` or `(tuple ...)`. A top-level
optional may wrap a scalar, a string, bytes, a record, or a tuple, and a list
is a count followed by that many records or tuples. The forms mix where the
schema says they do, so a tuple may hold a record, a record may hold a tuple,
and either may hold an optional substring on the way in. Nothing in the kernel
changes when the manifest changes spelling, because both forms write their
fields in declaration order and nothing else. The tests hand the same entry to
two kernels as a tuple and as a dict, then compare the tapes the kernels
returned, byte for byte.

What the host sees does change, and the manifest is where that choice lives:

- **Python records are dicts, and tuples are tuples.** A tuple must hold
  exactly the declared number of positions. A shorter tuple doesn't mean its
  trailing optional was absent, since the optional owns its position and
  `None` is how a caller says so. The bridge reads tuple storage directly,
  so a named tuple works on the way in, while an overridden `__len__` or
  `__getitem__` can't show validation one tuple and encoding another. Results
  are plain tuples. Python stubs can therefore say `list[tuple[int, str]]`
  and spell out every position, where records still say `dict[str, object]`
  because a generated stub can't name a `TypedDict` it didn't declare.
- **JavaScript tuples are plain arrays.** The
  array form comes cleanly from the same tape on Node and Wasm alike. Node
  reads and builds a flat tuple through Node-API in the addon and sends a
  nested one to JavaScript, while Wasm always uses the generated JavaScript
  codec. Either way, a tuple is only a different way to read and
  build the fields around the tape in either place. An array must have exactly the declared length,
  its elements are read once each, and extra properties aren't read at all. A
  hole keeps its position and reads as `undefined`, which an optional field
  accepts as absent and every other field refuses by type. Results are
  ordinary arrays, and the TypeScript declarations say
  `Array<[number | bigint, string]>` rather than marking an optional element
  with `?`, because that marker would promise a caller may leave it out. A
  `Proxy` around an array isn't a plain array, and it isn't a supported tuple
  either. Node's addon refuses one by type, while JavaScript has no reliable
  way to tell a proxy from its target, so nobody should rely on what the
  JavaScript codec happens to read through its traps.

A `bytes` field is the one genuinely new piece of tape. Python accepts `bytes`
or `bytearray` and returns plain `bytes`, taking the real buffer rather than
whatever a subclass's `__bytes__` claims. Node and Wasm accept a
`Uint8Array`, a Node `Buffer` included, or an `Int8Array`, and they return a
plain `Uint8Array` copy, so a signed view keeps its bytes and a Buffer doesn't
bring its pool along. The JavaScript codec asks the intrinsic typed-array
getters what a view is, so a subclass that names itself with
`Symbol.toStringTag` is still the `Uint8Array` it is, and no accessor a
caller wrote runs to say otherwise. A detached view, and one a resize left
out of bounds, holds no bytes and crosses empty rather than throwing on its
buffer. A `memoryview`, a `DataView`, and a `Uint16Array` don't
qualify, because a field shouldn't have to guess which view or element width
the caller meant. The bytes never become text, and invalid UTF-8 crosses
exactly as it arrived.

The tape is sequential and unaligned, beside the string list rather than
inside it. Every word is little-endian:

- `i64`, `bool` (0 or 1, strictly), and `f64` bits each take eight bytes.
- A string is an `i64` byte length and then its UTF-8. Bytes are an `i64`
  length and then the raw bytes, with no text validation on either side. A
  substring field adds its base and host length before that length, and its
  host value is a `(string, start, end)` tuple or `[string, start, end]`
  array.
- An optional is a tag word, 0 or 1, and then the value when it's present.
- Records and tuples write their fields in declaration order, nested forms
  inline. There's no name, tag, or arity word to tell them apart.
- A list writes an `i64` count and then each record or tuple in order.

Python reads each declared key of a `dict` once, and JavaScript reads each
declared property once, with list lengths snapshotted and elements read once
each. A getter that changes its answer therefore can't show validation one
value and encoding another, which is the trick round 2 of v0.7.0 found in
string lists. Tuple arrays get the same treatment in JavaScript. Extra fields
aren't read at all. A missing optional record field is absent, and so are
`None` in Python and both `null` and `undefined` in JavaScript. Absent always
comes back as `None` or `null`, with the field or position present, so a
library that distinguishes missing from `null` needs its shim to keep that
distinction. Types are checked as declared: a `bool` isn't an `i64` in
Python, `1` isn't a boolean, a list isn't a tuple, and JavaScript `i64`
fields accept a safe integer or a bigint and answer under the usual
number-or-bigint rule. Wrong arity raises `TypeError` with the parameter, the
declared name, and both counts in the message, including the index when the
bad tuple sits inside a list.

Returned tapes get validated whole before any host value is built. The
codec walks the entire layout first, checking tags, booleans, counts,
lengths against the remaining buffer, each string's UTF-8, and that the walk
ends exactly at the end, and only then does it walk again to build values.
That check builds nothing, since it doesn't need to. Every check reads only
the words that decide the layout and validates UTF-8 strictly as bytes, with
the same rules on all three bridges, so a tape that's malformed at its very
end doesn't leave a decoded string behind it. A Python string that already failed that check goes to CPython's
decoder for the error alone, so callers still get its position and reason. A
malformed tape raises `RuntimeError` in Python or `Error` in Node and Wasm,
and invalid UTF-8 raises `UnicodeDecodeError` in Python. Input tapes share
the caps the rest of the ABI already has: 256 MiB, and 16,777,216 records or
tuples in a list.

Both codecs keep the awkward cases in the host's own terms. Python caches
field names and `re.Match` in per-module state, with clear and free callbacks
giving those references back, while exact dicts and lists take CPython's
direct paths and subclasses keep their own item access. The bridge holds a
reference to every field it is encoding, so a nested getter that edits its
parent can't free the value early. Node's addon reads flat tuples by position,
and its JavaScript codec reads records, lists, ranges, and matches the same
way Wasm does. An exception caller code raised stays that exception on both
hosts. Python's absent field is the one narrow exception, because absence
itself arrives as an exception there: only a plain `KeyError` carrying the
requested field alone counts, which is what CPython raises for a key a dict
doesn't hold. A `KeyError` for another key, a subclass, or one with extra
arguments reaches the caller unchanged, for required and optional fields
alike. A plain `KeyError(field)` raised by hand can't be told from absence,
so it reads as absence. Error paths still name the whole field, such as `toks[1].span.lo`, and
the tape and any spilled heap output buffer are freed on every path the bridge
owns. The tests compare Node's mixed routing with Wasm's whole JavaScript codec
on shared shapes, including exact error types and messages.

Node's split is per parameter and return, not per function and not at runtime.
Optional scalars, strings, and bytes stay in the addon, as do flat tuples and
optionals around them, because those calls don't walk named properties.
Records, record and tuple lists, nested tuples, substring ranges, and matches
go to JavaScript. One routing rule sits on top of the shapes, and it's about
order rather than speed. The wrapper tapes its shapes before the addon runs at
all, so a native shape declared in front of a JavaScript one goes to
JavaScript too. Leaving it native would read the later record's getters
first, and a getter that edits its neighbor would change a tape Wasm wouldn't
change. A native shape with only native or plain parameters after it stays in
the addon, which is how a JavaScript match can still return an optional string
built there. Plain string
lists stay native: the addon won small lists and list returns, while a
JavaScript prototype won only large joins, so I didn't add a second string-list
codec for a size the manifest can't know. List items were within noise, and I
sent them to JavaScript with the other record lists for simplicity.

Both JavaScript bridges acquire a call's inputs in the same three passes, and
the routing above doesn't change what a caller can observe. Data-boundary
parameters come first in declaration order, then plain scalars, strings, and
string lists in declaration order, and typed-array views come last. The first
error in that order is the one a caller sees. A getter can therefore edit a
neighbor the bridge hasn't read yet and have that edit counted, while nothing
it does reaches a value already snapshotted onto a tape.

Views come last because Node borrows their backing pointer instead of copying
them. No caller code runs between taking a view's pointer and length and
calling the kernel, since holding the Node handle doesn't pin a buffer
against a getter that resizes it or detaches it with `transfer()`. The kernel
sees the live extent after every read, empty when the view is detached or out
of bounds, and the overlap check for mutable slices judges that same extent.
Wasm copies its views at the same point, so the two routes hand a kernel the
same bytes. Python keeps plain declaration order instead, because exporting a
buffer pins it against resizing while a later accessor runs, and the attempt
raises `BufferError` rather than stranding a pointer. Wasm makes those view
copies with the intrinsic typed-array `set` it captured at load, because a
subclass may give `set` an ordinary domain meaning and writeback shouldn't
run it. Its shared-buffer refusal asks the plain `ArrayBuffer` getter rather
than testing `instanceof` against one realm's `SharedArrayBuffer`, so a
cross-realm or growable shared buffer gets refused beside a mutable slice
just as a local one does.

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

`(return (pair A B))` came from the two-value shapes the pilots found first. Two
strings handle `detab` and the attribute helpers, a string and an `i64` handle
a remaining line plus its indent, two `i64` values handle code-span indexes,
and `bool` is there for a flag. The three-tuples in the blocker logs also need
a receiver or Unicode case folding as well. A declared tuple or record now
covers the flat wider ones, so the pair keeps the job it does compactly: two
values, no schema, and a 16-byte header. The drafter still prefers it for an
eligible two-component return.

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
- **The boundary used to interpret its schema, and that's most of what the
  pilots were paying for.** I profiled the Python-Markdown pilot's record and
  match nodes before changing anything, and the recursive encoder and decoder
  held almost all of it, with the kernels themselves barely visible. Every
  field cost a function call, a dispatch on its type name, a word helper, and
  an error-path string naming the field, even though the field was fine. The
  decoder then made it worse, because its checking walk decoded every string
  and threw the result away before the building walk decoded it again. So the
  generator now writes one encoder and one decoder per manifest schema, in
  Python and in JavaScript alike. A valid record never names a field, the
  checking pass builds nothing, and the building pass skips checks the first
  pass already proved.
- **The pilot's own shapes got roughly twice as fast, and they still lose.**
  Replaying the inputs one core and one extension run of Python-Markdown's
  documentation actually produced, list items ran **1.87x faster than the
  interpreter** (18.6 ms to 9.9 ms for five replays of 496 blocks), which puts
  the node at 0.66x against upstream rather than 0.37x. Attribute lists ran
  **2.84x faster** (26.0 ms to 9.2 ms for fifty replays of 57 strings), or
  0.52x against upstream's 4.8 ms. The placeholder search ran **2.30x
  faster** (34.0 ms to 14.8 ms over 4,566 searches, shim and host regex
  included), which is still only 0.09x, because upstream does that search in
  1.3 ms. Those stage numbers in the pilot report aren't rewritten here,
  because that dated Python-codec run is the evidence for this step. The
  shipped combination got its own end-to-end rerun, which the native-codec
  bullet below and the pilot report carry.
- **Tokens and tuples moved more, because a list amortizes the crossing.**
  Raising the depth of 1,000 marked-shaped tokens took **3.41x less time**
  through Python (9.8 ms to 2.9 ms) and about **3.3x less** through Node and
  Wasm (2.4 ms to 0.75 ms, and 2.7 ms to 0.77 ms). The host loop that does
  only that still takes 0.22 ms in Python and 0.033 ms in Node, so records
  still buy expressibility rather than speed on trivial work. Echoing 2,187
  synthetic diff-shaped tuples went from 6.8 ms to 2.1 ms in Python, and from
  about 2.1 ms to about 1.0 ms in Node and Wasm. One token round trip is now
  about 3.4 microseconds in Python and 2.7 in Node, and a match group is
  about 2.6 and 2.9.
- **Node was paying the same bill, plus two of its own.** I built the pilot's
  three kernels for Node and replayed the captured blocks and strings, where
  attribute records ran 2.2x faster and list items 1.4x, kernel and wrapper
  only, since there's no Node shim to convert dicts into tuples. The
  placeholder search isn't a port, though: the indices were captured as Python
  codepoints and JavaScript took them as UTF-16 offsets, so every search
  matching says the shape is right and nothing about parity. Beyond the shared
  schema code, Node's writer now comes from its pooled allocator, because a
  fresh zeroed 512-byte array per call cost more than the rest of a small match
  tape, and lengths, counts, tags, and ordinary integers travel as two 32-bit
  halves instead of through BigInt. A browser has no `Buffer`, so Wasm there
  keeps the plain array and doesn't get that part of the win. Nothing here was
  measured in a browser.
- **Three microseconds is close to Python's floor for a record or a match.**
  Splitting one token round trip up put encoding at 1.18 microseconds,
  decoding at 1.61, and the native kernel at 0.18. One attribute string from a set that
  averages 15 characters spent 2.75 microseconds decoding three records
  against 0.33 in the kernel, and a match tape with two named groups cost 1.68
  microseconds to write, group names already cached from the pattern. Even an
  absent optional crosses in about 0.6 microseconds, where a plain native
  string call takes 0.18. The remaining time isn't dispatch any more. It's
  Python bytecode touching every declared field, a `struct` call per word, an
  encode or decode per string, and the dicts themselves, so another pass over
  this code would shave a fraction rather than change the answer. Only the
  native bridge could beat it, by reading dicts and building the result
  through CPython's API, and that's a project with its own contract questions
  rather than a tune-up. Nobody had asked for it yet, and the numbers above
  stay here because they're the reason the native codec below exists.
- **Python beat that floor by 3x to 5x on data shapes, and the pilot nodes
  moved with it.** The same interleaved replay put attribute lists at
  **3.13x less time** (9.1 ms to 2.9 ms), which is 1.71x against upstream's
  5.0 ms rather than 0.52x. List items took **1.61x less time** (10.0 ms to
  6.2 ms, or 1.10x against upstream's 6.8 ms), and the placeholder search
  took **2.20x less time** (14.8 ms to 6.7 ms) while remaining only 0.19x,
  because upstream still needs 1.3 ms and the host regex plus shim haven't
  gone anywhere. Markdown has since been rerun end to end on this shipped
  codec, where stage 6 reached 1.01x core and 1.03x with extensions and the
  chatty stage 7 ran at 0.97x core, so nobody has to guess the converter's
  answer from these nodes. See `docs/pilot-markdown.md`.
- **The token floor is about a microsecond now.** Raising 1,000 tokens took
  **3.65x less time** through Python (2.84 ms to 0.78 ms, against 0.22 ms for
  the host loop that does only that), and 2,187 diff tuples took **5.01x
  less** (2.05 ms to 0.41 ms). One token round trip fell from about 3.4
  microseconds to 1.0, a match group from 2.6 to 0.9, and a small range over
  a large document from 1.0 to 0.3. Clean optional strings ran 4.49x faster
  and options 2.88x, so the win isn't only where a list amortizes the call.
  Records still don't make trivial host work fast, but they no longer need an
  apology before a kernel with real work in it gets a hearing.
- **Node went the other way, and that's the honest headline there.** Its
  JavaScript codec was JIT-compiled code touching objects the engine already
  had in hand, while the addon has to ask public Node-API for every property,
  element, type, and string. A thousand tokens therefore ran at **0.24x the
  old speed** (0.97 ms to 4.10 ms), diff tuples at 0.53x (1.02 ms to 1.94 ms),
  a match group at 0.56x, attributes at 0.74x, and options at 0.45x. List
  items were about even at 1.03x because the kernel does more of that work,
  a small range was 0.94x, and clean optional strings were the clear win at
  **4.80x faster**, where the old wrapper's encoder and decoder setup had
  been most of the call. Removing handle scopes or the duplicate type checks
  in scratch builds changed the token list by only about 1%, so neither was
  hiding a different answer. Every shape did work cleanly in the addon, but
  uniformity wasn't worth a 4x regression on tokens, so those numbers are now
  the evidence for the routing below rather than the shipped result. Marked has since been rerun on the shipped combination, where its data
  stage reached 0.22x beside the dated 0.10x first-codec result in
  `docs/pilot-marked.md`, so nobody has to update it by guessing from these shapes.
- **The Node combination kept the wins without paying for the rest, in the
  synthetic run that chose the routing.**
  I checked the close shapes on their own first. Substrings were roughly even
  for a 60-unit range and fell to 0.45x native speed at 60,000 units, so they
  went to JavaScript. Optional strings, integers, booleans, floats, and bytes
  won natively, as did flat tuples: one diff ran about 2.3x faster in the addon,
  while a nested entry with bytes ran at 0.84x and went back to JavaScript.
  Plain string lists depended on size, with the addon ahead on small lists and
  returns and a JavaScript prototype ahead only on large joins. On the same
  interleaved shapes, the mixed build put 1,000 tokens at 0.819 ms against
  0.814 ms before and 4.227 ms all-native, diffs at 1.020 ms against 1.011 and
  1.934, and attributes at 6.764 ms against 6.525 and 8.567. List items
  measured 6.952 ms mixed against 7.676 before and 7.199 all-native, which is
  still noise rather than a reason to special-case one record list. A match
  group improved to 3.108 ms from 5.222, because JavaScript tapes the match
  and the addon builds its optional string, while clean optional strings stayed
  at 0.665 ms. Public Node-API charges per property where the JIT touched
  objects directly; Python's C API doesn't pay an interpreter to walk fields,
  which is why the same move has opposite answers on the two hosts.
- **Wasm didn't move in that run, which is what you'd expect.** It still runs
  the generated JavaScript codec, and the same token list measured 0.741 ms
  before against 0.745 ms after. There's no native bridge in a Wasm slice, so
  pretending the three targets now share one implementation would be false
  uniformity.
- **Those synthetic routing numbers are dated now, and the pilots carry the
  shipped claim.** Review later found that the JavaScript checking pass
  decoded longer and non-ASCII strings before it had proven the whole tape,
  so that pass validates UTF-8 as bytes now, and a flat tuple declared in
  front of a record routes to JavaScript whole so getter order can't change
  the tape. Returned token records, diff tuples, and the Wasm token list all
  pass through that checking pass, which means I won't present the synthetic
  absolutes above as what the shipped codec costs today. They stay here as
  the evidence that chose the routing, in the same way the first codec's
  pilot numbers do. Every pilot stage those changes could touch got rerun
  under its published methodology instead, and the pilot reports carry the
  current numbers.
- **Two faster paths stay on the table, deliberately.** A single-pass decoder
  would have to build host values before it knew the tape was valid, so the
  tape still gets two passes and the first one just stopped building things.
  Caching validated strings between the passes is the same bargain in a
  smaller costume. On the way in, the encoder could read a field once to size
  the tape and again to fill it, which would let a getter show sizing one
  record and encoding another. It reads every field once instead, which is
  the property round 2 of v0.7.0 bought.

The first range numbers above are medians of nine rounds on a synthetic document of
74-character non-ASCII lines. The rest, including the native-codec replay, are
medians of nine to eleven rounds with the old and new builds interleaved in one process and the order
reversed on alternate rounds, and I checked that both sides produced the
same output before timing either. It's one shared, unpinned Linux x86-64
machine running Python 3.14 and Node 22, so treat the absolutes as that
machine's, and note that Node's individual rounds swung far more than
Python's under collection. Generated code also grows with the schemas it
carries, although the growth moved: Python's wrapper no longer carries a
codec, Node's code sits on whichever side the routing chose, and Wasm's wrapper
still grows in JavaScript. Nothing
deduplicates a schema that appears twice.

The older list costs haven't changed. Python copies list elements into a tape
with offsets, Node copies every string to UTF-8, and returned strings get
copied again to become host objects. The unchanged signal is still the one
path that skips that entirely.

## Limits and Errors

- **Argument and output-buffer caps:** a `str-list`, record-list, or tuple-list argument may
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
records, tuples, bytes fields, their lists, and optionals from the manifest
schema, starting from a fixed edge pool and then drawing every field of each
random case independently from the seeded source. Small integers come up
often enough to catch, the widths' boundaries and full `i64` values occur
too, and JavaScript draws those integers as numbers while they're safe and
bigints past that, which is the form the codec itself answers with. The
drivers compare dicts, tuples, and objects field by field with types
intact, which keeps `True` from passing as `1`. In JavaScript that includes
the prototype and the own keys, so a class instance doesn't pass as the plain
object the boundary returns, and a `Buffer` doesn't pass as its plain
`Uint8Array` copy, or the other way around. No own key gets skipped by
name, since an array's `length` compares like its other keys and a record's
`length` is data; a mismatch sample won't stringify an object either,
because numeric `toString` and `valueOf` fields can't convert to a
primitive. It refuses a `match` export
by name, because it doesn't know the caller's regex, so that node needs a
domain harness that runs the real pattern.

The contract drafter follows the same line, and fixed tuples are honest to
draft because the annotation states every position. Python
`list[tuple[int, str]]`, nested tuples, bytes, and optionals around those
draft, in the ordinary pipe spellings and in either order, as do TypeScript
`[bigint, string]` tuples, lists of them, and a tuple
or bytes field inside an inline object. Every member of a union still has to
be the one stated type or nothing, so `string | bigint | null` keeps its
bigint as a TODO rather than drafting the string alone. The annotation
doesn't name the
positions, though, so the draft calls them `f0`, `f1`, and so on, and its
note says you may rename them. A variadic or empty tuple, a list inside a
tuple, `Any`, a named type, TS `number`, a labeled tuple, and an optional TS
element such as `string?` stay TODOs. That last one matters: `string | null`
owns its position, while `string?` promises a caller may leave it out, and
this boundary needs every position it declared. Named tokens, dicts,
elements, regexes, a returned `undefined`, a returned field that may be
missing even when `null` is also allowed, and a `Buffer` anywhere in returned
data also stay TODOs with the reason attached.
## Where the Kernel Signature Is Checked

The header check expands `str-list` to `const uint8_t *`, its length,
`const int64_t *`, and the offsets count. A `substr` expands to the range
bytes, their length, the base, and the host length; records, tuples, their lists,
optionals, and matches expand to one tape and its length; and the check appends
the output buffer to every buffer return. A kernel whose signature drifts from
the manifest fails the build with the parameter that doesn't match.

The ABI fingerprint covers every data schema as well, so a packaged slice
can't quietly reuse a receipt from a different contract. That sentence needs
its two halves kept apart. The tuple form alone wouldn't have moved the
fingerprint version, because it's a manifest and wrapper spelling over a
tape that didn't change by one byte. The tuple schema still sits in an
individual manifest's fingerprint, though, so a tuple contract and its dict
twin don't share a receipt: `verify` tested different host values for each of
them, even where the kernel saw the same bytes. Bytes fields are the change
that moved the version from v5 to v6, since a kernel reading a v6 schema can
meet a length-prefixed field that no v5 tape could hold.

The host-version probe asserts that both its ledger bridge and its data slice
carry `v6|`, and its data slice now calls a tuple list with bytes fields
directly, although none of that becomes old-host evidence until the live CI
matrix runs. A build, verify, or bench receipt that still carries v3, v4, or
v5 is stale, and the ledger says exactly which receipt it was, which
fingerprint it carries, and that this build writes v6. It doesn't call the
receipt a contract mismatch and leave you to work out why.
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
- **The converter didn't become fast in that release.** Its core
  documentation run measured 136.945 ms against 134.586 ms upstream.
  Normalizing whitespace was worth about 0.4 ms of a 135 ms run, while the
  chatty escapers had already cost more than that. The v0.8.0 rerun above
  brought the coarse stage to about even, and it didn't move the element
  tree where a fast version of this library would have to come from.

That split is the useful part. A coarse document node wins modestly against
several CPython C builtins and a regex, even with a sizing pass and a buffer
retry on larger files. It doesn't rescue nodes that cross the boundary
thousands of times.
