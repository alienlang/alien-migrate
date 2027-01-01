# Pilot: markedjs/marked through the data ABI

This pilot took a real public TypeScript library,
[markedjs/marked](https://github.com/markedjs/marked) at commit
`91c6660ed7171f2170a164c160dc848feb71411a` (version 18.4.5, MIT), through
Wave 0 and Wave 1 with the tool as it exists in v0.6.0, and then ran it again
through substring ranges, flat records, optionals, and host-run matches.
It lives in `examples/marked_pilot/`, and the runner fetches the upstream tree at that
exact commit rather than vendoring it.

The short version is uncomfortable and useful in equal measure. Correctness
was never the hard part, because every stage passed the same unmodified
upstream tests. The hard part hasn't changed as the ABI grew. More of the library can
cross than before, tokens and matches included, but it crosses so often
that the migrated library still runs slower than the JavaScript it
replaced, and the newest stage runs slowest of all.

## At a Glance

- **The data ABI, measured in place:** on the shipped codec, ranges ran at
  **0.58x** on the 79 KB document and the full data stage at **0.22x**,
  beside **0.50x** for v0.7.0. The 2026-12-31 first-host-codec run had put
  those stages at **0.44x** and **0.10x**, and both sets stay below with
  their crossing counts. Thirty-one nodes cross exactly, and I'd still keep
  nearly all of them in TypeScript for speed.

- **Seam collapse, measured on its own:** joining `findAutolinkEnd` to its
  already-migrated leaves made that seam **1.43x faster** (`0.324 ms` to
  `0.227 ms` for 400 long URLs, from 1,800 Node-API crossings down to 400).
  The collapsed version still runs at **0.74x** the JavaScript original,
  though, because one crossing per URL still copies the whole URL.
- **Whole library in v0.7.0, end to end through Node:** that tree parsed a
  79 KB document at **0.50x** baseline (`5.512 ms` to `11.002 ms`), a
  50 KB autolink-heavy document at **0.52x**, and a 43 KB escape-heavy
  one at **0.89x**. Wave 0 alone was near neutral on the 79 KB document
  (**0.99x**) and the escape document (**1.02x**), but it wasn't neutral
  everywhere: the autolink document ran at **0.79x**, which is 26.1 percent
  more latency.
- **Where native code did win there:** one coarse call to `escapeHtmlEntities`
  on a 73 KB string runs **1.37x faster** than V8, guard included. The
  kernels aren't slow. The boundary is chatty, and the strings are small.
- **How much migrated:** **14 of the 99 Wave-0 and Wave-1 library nodes**
  (4 of 32, then 10 of 67). Six map onto the generated ABI exactly. The
  other eight return strings, so they need a host-side lone-surrogate
  guard, because the UTF-8 crossing would otherwise corrupt the input.
  That was the v0.6.0 split; the v0.7.0 section below explains why every
  string-taking wrapper now has a fallback.
- **Correctness:** 452 unmodified upstream unit tests passed at every
  stage in this release too, and ranges and data each matched baseline on
  all 2,228 upstream spec inputs. The data tree also passed 322,167
  differential and custom-rule checks plus 19 lone-surrogate checks.

## What v0.7.0 Integration Changed

The pilot below ran against v0.6.0, and its numbers still describe that tree.
I re-ran its correctness stages after integration rather than quietly updating
the claims.

The scanner now returns the whole graph with diagnostics, explicit aliases and
excludes, and `call_wave` beside `wave_reason`. Simple TypeScript annotations
prove string and array receivers too, so the whole-repo scan finds the same 332
functions but 63 Wave-0 pure leaves instead of 52. The conservative Wave-0
bucket holds 66 nodes, because it also contains one self-recursive function
and two grade D ones, and the report now names both counts in the same line
rather than calling the whole bucket leaves. Call-free helpers such as `rtrim`
no longer sit in Wave 1 just because `str.slice` looked unproven, while nodes
with genuinely unresolved calls stay labeled as unknowns. The ledger planned
the whole repository (332 nodes, 257 code and 75 test) in 0.654 s and rescanned
it cleanly in 0.672 s.

One seam did break, and it was worth catching. The runner used to show an
unguarded native escaper replacing a lone surrogate with U+FFFD. The generated
bridge now refuses that input with a `RangeError`, so the runner asserts the
refusal instead. That refusal also exposed a gap in the pilot itself: only the
eight string-returning wrappers tested for a lone surrogate first, so a
surrogate in a link or an autolink reached an unguarded numeric helper and
threw where upstream returns HTML.

Every one of the twelve string-taking wrappers now falls back to its untouched
upstream body. The eight string-returning wrappers keep their regex guard,
because the published timings already include it. The four numeric helpers
(`countUnmatchedClosing`, `findClosingBracket`, `backtickRunLength`, and
`findAutolinkEnd`) don't pay for a scan on ordinary calls, though. They call
native code first and catch only the bridge's lone-surrogate refusal, so a
`TypeError` or another `RangeError`, such as a fractional index, still reaches
the caller. The parity probe now covers link, autolink, trailing-bracket, and
backtick cases plus the exported numeric helpers directly, since the old probe
happened to put its surrogate where a guarded escaper caught it.

I didn't remeasure the timings below, and they predate both the bridge refusal
and the numeric fallback. A `try` block adds no string scan when nothing
throws, but that isn't a measurement, so the historical numbers stay labeled
as the v0.6.0 result rather than quietly becoming a v0.7.0 claim. All four
staged trees passed the same 452 unmodified unit tests, 2,228 spec inputs
produced identical HTML, 136,442 differential kernel checks found no mismatch,
and 11 lone-surrogate parity checks matched upstream.

String lists, pairs, and unchanged results landed in the same release, but no
marked node was re-migrated through them here. `splitEscapedCells` looks like
the obvious candidate, and the timing evidence below still says a borrowed
string view would matter more. I didn't measure either claim in this lane, so
the 0.50x whole-library result stands.

## What the Data ABI Changed When Marked Ran Again (2026-12-31, First Host Codec)

The promise from the last section was a measurement, and the measurement
is worse than the one it replaced. I re-ran `firstLine` and its neighbours
in place through substring ranges first, on their own stage, and only then
moved the tokens and rule consumers the ledger and the blocker list said
didn't need a callback. Ranges took the 79 KB document from **0.48x to
0.44x** in this run. The data stage then took it to **0.10x**, beside the
**0.50x** v0.7.0 published for the same document. Expressibility wasn't
the problem this time. The generated data wrapper costs more per crossing
than the string copy it saves, and marked crosses thousands of times.

### At a glance for this run

- **Whole library:** the 79 KB document ran at **0.10x** on the data
  stage (`5.443 ms` to `53.768 ms`), autolinks at **0.11x**, escapes at
  **0.11x**, and a new 29 KB tables-and-lists document at **0.06x**. The
  ranges stage alone was **0.44x**, **0.50x**, **0.84x**, and **0.31x** on
  those four, so neither stage is a speed recommendation for this library.
- **The one large range win is against our own native strings.**
  `findCodeCloser` over a 21 KB inline run got **8.9x faster** than the
  previous stage, where JavaScript asked a native backtick helper to copy
  the whole remaining source for every run. It still took about 240 times
  as long as the JavaScript original, because V8's `indexOf` wasn't copying
  anything in the first place.
- **How much moved:** 31 nodes now cross, up from 14. Sixteen arrived with
  the data stage and one with ranges, although three of them keep real work
  in the shim, as described below. Constants and identity methods aren't in
  that count.
- **Correctness didn't move:** all six stages passed the same 452 unmodified
  upstream unit tests. The ranges and data trees each matched baseline HTML
  on all 2,228 upstream spec inputs, and the data tree passed 322,152
  seeded differential and custom-rule checks plus 19 lone-surrogate checks.

### Ranges first, because that was the promised measurement

A substring range can't find a newline the shim didn't send. That's the
first thing the in-place version teaches, and the synthetic measurement in
`docs/abi.md` could choose a 60-unit range because it already knew where
the line ended. The pilot shim therefore sends a bounded window in UTF-16
units, 256 for `firstLine`, 32 for `backtickRunLength`, and 512 for the
newly migrated `findCodeCloser`. The kernel says when the answer may be
past the window, and only then does the shim widen it by four.
`countUnmatchedClosing` needed no window at all, since its caller already
has the end offset and the range is exactly the text the body reads.

The window rules matter at the edges. A boundary between the halves of a
surrogate pair backs off by one unit, a backtick run that fills a window
isn't trusted, and a run touching the end of a `findCodeCloser` window
can't pass as an exact-length closer. None of the measured documents needed
a widening, which the crossing counts show: `firstLine` crossed 840 times
on both the old and range stages for the 79 KB document, and 1,000 times
on each for tables and lists. Long lines, long runs, and astral characters
on window edges live in the differential checks instead.

Not copying the remaining document still lost. The 79 KB document went
from `11.292 ms` to `12.288 ms`, and tables and lists went from `6.728 ms`
to `10.375 ms` for the same 1,000 `firstLine` crossings, which is roughly
3.6 microseconds of added cost per call on that document. The old plain
string crossing let Node-API copy the suffix in native code. A range makes
generated JavaScript slice and encode the window, build a tape, and then
validate and decode an optional result, and for the suffixes marked
actually has, that fixed cost is larger than the copy. Autolinks and
escapes barely changed, because they don't call `firstLine` at all.

### The ledger chose the packets, and the blocker list chose among them

The runner now plans the whole repository in its output directory, reads a
packet for every candidate plus two nodes that stay on the host, and checks
the frozen graph for drift. The ledger finds 332 nodes (257 code and 75
test) across seven call waves, and every packet's draft contract comes back
incomplete. That's useful rather than disappointing: the packets name
call waves, unresolved calls, receivers, named tokens, and returned
`undefined` before any kernel exists, while the blocker list below says
which of those shapes the data ABI actually covers.

Nothing here is accepted in the ledger, and the runner says so. `verify`
refuses a match export because it doesn't know the caller's regex, a
method's receiver can't cross, and the remaining private helpers would
need an exported reference plus verify and bench receipts. This pilot's
domain harness isn't such a receipt. The ledger tracks the selection and
the graph, but it doesn't get to claim proof it doesn't have.

Four of the eight rule consumers moved, because each one needs one or two
regex runs and then computes. `closesFence`, `isListText`, and
`isOrderedText` keep their three-state answers where upstream has them,
with an optional boolean turning back into `undefined` in the shim.
`expandIndent` fuses the tab expansion into the same crossing. The other
four run a regex inside a loop over lines or markers, and a match tape
carries only the match the host already found, so `indentCodeCompensation`,
`skipNestedMarkers`, `expandNestedListMarkerTabs`, and `hasTabbedTable`
stay where they are. A kernel that can't re-run the regex can't own that
loop.

### Tokens that don't call back

Token producers for space, hr, escape, br, code spans, and plain text now
return an optional flat record from the match the host ran. `tokenizeText`
decodes numeric references in the crossing that builds the token, which
removes the separate decode crossing the old stage made. On the render
side, code spans escape in their own crossing, while checkbox and table
row read flat records. `splitCells` crosses once per row with its escaped
cells included, the closer scan returns a record of indices, and the closer
run index comes back as a record list the shim turns into upstream's arrays.

Three of those aren't whole-node moves, and I don't want the count to imply
otherwise. The code-span tokenizer keeps its WeakMap frame and default-rule
identity check in the shim, the closer scan leaves the source string in
JavaScript because later lookups compare the frame against their own pass,
and the run index needs host arrays built from the records. The computation
crossed; host-owned state and containers didn't.

Batching across tokens wasn't safely available. The batches that exist are
inside nodes: one row of cells, one list of closer runs, and fused decode,
escape, and tab work. A record list of rendered tokens would mean moving
the parser or lexer dispatch loop, including extensions, custom methods,
and state changes in upstream order, and renderers that call
`this.parser.parseInline` are blocked for exactly that reason. The trivial
record kernel earlier in this release was already far slower than the host
loop, so the honest expectation was a loss, and that's what the documents
show.

Marked's rules also don't carry JavaScript's `d` flag, which the match tape
needs for group spans. The shim clones the current rule with `d` added and
caches the clone in a WeakMap keyed by the rule object, so a caller who
replaced a rule still decides what matches. A stand-in object with only an
`exec` method, a subclass override, and a global or sticky rule whose
`lastIndex` is real state all fall back to the untouched upstream body.
Auxiliary rules that a kernel folded in as ASCII logic get the same
treatment by identity. Method wrappers live inside their class for a
related reason: marked snapshots prototype identity to decide whether its
default fast paths are safe, and a wrapper added afterwards would look
like a custom tokenizer.

One fallback needed a guard in a different wrapper than the one that wrote
it. `Renderer.codespan` falls back to its upstream body when `token.text`
isn't a string, but that body calls the migrated `escapeHtmlEntities`, which
used to hand the value to the bridge and throw where upstream returns
`<code>123</code>`. The escaper now checks `typeof html` before its
lone-surrogate test and leaves anything that isn't a string to upstream,
since only upstream's coercion through `RegExp.test` can answer for one.
That guard sits in the chatty stage, so it covers every later stage too,
including the stages where the renderer itself is still upstream code.

The other string helpers don't promise the same thing. Their TypeScript
signatures say `string`, internal callers pass strings, and no upstream
fallback path reaches them with anything else. Handing one a number or
`null` from plain JavaScript may throw the bridge's `TypeError` instead of
whatever coercion or error the upstream body would have produced. I didn't
add a type check to every hot wrapper for a caller the types already rule
out, and the parity checks now pin the codespan and escaper cases that the
pilot does claim.

### Numbers, crossings, and what isn't comparable

This run used five whole passes, one fresh process per stage per pass, with
each child reporting its own median after warmup. The machine wasn't quiet.
Spans across passes, measured as `(max - min) / median`, ran from 0.4 to
21.2 percent, and 28 of 48 exceeded 3 percent. Small differences between
neighbouring stages therefore don't mean much here. Gaps of three to ten
times do.

- **79 KB document:** baseline `5.443 ms`, the old collapsed tree
  `11.292 ms` (0.48x), ranges `12.288 ms` (0.44x), data `53.768 ms` (0.10x).
- **50 KB of autolinks:** `2.115 ms`, `4.246 ms` (0.50x), `4.267 ms`
  (0.50x), and `19.986 ms` (0.11x).
- **43 KB of escapes:** `2.155 ms`, `2.588 ms` (0.83x), `2.552 ms` (0.84x),
  and `20.326 ms` (0.11x).
- **29 KB of tables and lists, new here:** `3.190 ms`, `6.728 ms` (0.47x),
  `10.375 ms` (0.31x), and `57.680 ms` (0.06x).
- **Code closers and coarse calls:** ranges cut `findCodeCloser` from
  `10.677 ms` to `1.201 ms` against a `0.005 ms` JavaScript baseline. One
  coarse 73 KB escape still ran at **1.32x**, because one crossing doing
  real work was never the problem.

The 79 KB document crossed 8,764 times on both the old and range stages,
then 11,405 times on the data stage. That net increase hides the change in
kind: 2,401 decode crossings became 2,401 text-token crossings, 360
code-span renders replaced 360 escapes, and space, hr, code-span, table-row,
cell, and closer work added thousands of record and match tapes. Tables and
lists went from 7,600 to 11,200 crossings. A few thousand generated data
wrappers at several microseconds each explain the whole result without
needing a kernel profile.

Two things changed since the v0.7.0 timings, and the runner doesn't pretend
otherwise. First, the old stages in this run include the bridge's
lone-surrogate refusal and the numeric fallback, which the published
v0.6.0 timings predated, and the run adds two workloads and two stages to
the interleaving. The old documents, process shape, and medians stayed the
same. Second, the new wrappers don't scan for lone surrogates in JavaScript.
A range refuses one inside the window it was sent and never looks past it,
so a surrogate after a late newline may not be seen at all, while one after
an early newline but inside the window still causes a fallback to upstream.
Match groups and declared record fields work the same way. The early
string-returning wrappers keep their regex guard, because changing them
would have made the old stage a different tree from the one already
published.

### What stays on the host, and why

Renderers that call `this.parser.parseInline` or `parse` remain blocked,
including paragraph, heading, table cell, emphasis, strong, del, link,
image, blockquote, and list item, along with the text renderer's recursive
methods. Identity and WeakMap state stay put too: default-block and
default-rule checks, `getParagraphRule`, `getEmailRules`, closer frames,
and lookahead budgets all ask questions a value snapshot can't answer.
Token producers that call the lexer, mutate its state, or return nested
token lists don't become flat records by wishing, so list, blockquote,
table, heading, paragraph, tag, autolink, url, and the delimiter tokenizers
stay in TypeScript.

Some nodes could cross and still shouldn't. Space, hr, and br renderers
return constants, HTML and text renderers often return a field unchanged,
and counting those would flatter the migration while making it slower.
`cleanUrl` needs `encodeURI`, `normalizeLabel` and the code renderer need
Unicode casing or trimming, and recursive nested tokens, arbitrary link
dicts, promises, hooks, and constructors remain outside the supported
scope in `docs/abi.md`.

The conclusion is narrower than "data types don't work." They do the job
they claimed: flat tokens, optionals, row lists, and host-run matches now
cross exactly, including replaced rules and unmodified upstream tests. On
marked, though, the work per token is tiny and the generated JavaScript
tape is not. I'd keep these nodes in TypeScript for speed, and I'd use the
data boundary where one coarse crossing replaces real computation rather
than thousands of small decisions.

## The Shipped Codec, Rerun Without Retuning Anything

The shipped combination recovered a lot of that loss, and marked still
doesn't beat upstream. The generator learned to write the JavaScript codec
per schema and route each Node shape to whichever side had measured faster,
and review later changed the bridge underneath the pilot along with one of
its guards. I therefore reran exactly the same six stages, kernels,
documents, and crossing counts on 2027-01-01, and everything below comes
from that one run. Nothing in the migration changed to flatter it.

Ranges now do the job they were supposed to do against native strings.
They took the 79 KB document to **0.58x**, up from **0.44x** in the
2026-12-31 first-host-codec run above and ahead of the old collapsed tree's
**0.48x** in this rerun. Tables and lists reached **0.50x** rather than
**0.31x**, and code closers got another **2.8x faster**. The data stage
improved more in absolute terms, by **2.1x** on the main document, but it
started too far behind: **0.22x** now, beside **0.10x** in the first-codec
run and **0.50x** in v0.7.0.

- **79 KB document:** baseline `5.443 ms`, Wave 0 `5.594 ms` (0.97x),
  chatty `11.227 ms` (0.48x), collapsed `11.246 ms` (0.48x), ranges
  `9.354 ms` (0.58x), and data `25.141 ms` (0.22x). The first codec had put
  ranges at `12.288 ms` and data at `53.768 ms` on 2026-12-31.
- **Autolinks, escapes, and tables:** data reached **0.19x**, **0.23x**, and
  **0.13x**, against 0.11x, 0.11x, and 0.06x before. Ranges didn't move
  autolinks or escapes, which makes sense because neither document calls
  `firstLine`.
- **Code closers and coarse work:** ranges cut the closer search to
  `0.436 ms` from `10.665 ms` for native strings, although JavaScript still
  needs only `0.005 ms`. One coarse 73 KB escape remains the clear win at
  **1.45x**, while a coarse decode stays at **0.90x**.

This rerun wasn't especially quiet either, since other sessions were working
on the same unpinned machine and the one-minute load average sat around 3.
Pass spans ran from 0.9 to 10.2 percent, and 29 of 48 exceeded 3 percent,
so I'd still ignore small neighbouring differences. Crossing counts didn't change at all, though:
8,764 on the main document through ranges and 11,405 on data, with 7,600 and
11,200 for tables and lists. That's what makes the comparison useful. The
codec changed the price of the same crossings, and the shape of the answer
didn't move.

Node's routing explains why the recovery wasn't uniform. The addon kept
optional scalars, strings, and bytes, flat tuples, and optionals around
them, so a `firstLine` range taped in JavaScript can return through the
native optional-string path, and `splitCells` crosses natively whole.
Records, lists, nested tuples, ranges, and matches stayed in JavaScript,
but that JavaScript is now written per schema instead of interpreting one.
Token producers and renderers therefore got much cheaper without becoming
cheap enough.

### What a team should simply not migrate here

Don't migrate marked's token producers or token renderers for speed. Space,
hr, escape, br, code-span, and text tokens mostly rearrange a match the host
already found, while checkbox, table row, and code-span rendering do a few
string operations V8 handles directly. The escape document shows that
cleanly, since adding those crossings took a stage that ranges hadn't changed
from 0.82x to 0.23x. The same advice covers `closesFence`, `isListText`, and
`isOrderedText`, whose whole computation is a comparison after a host regex,
along with the closer scan and run index on ordinary inline text and
`splitCells` on ordinary rows. A row is a batch in shape, but it isn't enough
work to pay for it.

Ranges need the narrower claim too. Use them when a native seam already
exists and a large suffix is crossing, because that's where they recovered
real time in this rerun. Don't move `firstLine`, `backtickRunLength`, or
`findCodeCloser` out of JavaScript just to use one, since `indexOf` and a
short character loop weren't copying anything. The only node here I'd
recommend for speed without qualification is a coarse escape over a large
string, and even that recommendation depends on the size the caller actually
has.

Correctness stayed boring, which is what I wanted. Every stage passed the
same 452 unmodified upstream tests, ranges and data matched baseline on all
2,228 spec inputs, and the data tree passed 322,167 differential
and custom-rule checks plus 19 lone-surrogate checks. The data boundary is
therefore a real expressibility tool with a much better codec than it had
earlier that day. It just isn't a reason to move thousands of tiny decisions out
of a JIT.

## Choosing the Repository on Evidence

We scanned both suggested candidates first, once as whole repositories and
once staged down to library source plus root configs. That staging was
manual work, by the way. `scan` has no include or exclude flags, so a whole
repo scan cheerfully offers test files, demo scripts, and config functions
as migration leaves.

- **marked (chosen):** the whole repo gave 96 files, 332 functions, 52
  Wave-0 leaves, and 8 waves. Library source alone gave 13 files, 166
  functions, 32 Wave-0, 67 Wave-1, and 3 cycle SCCs. Its 70 import and
  re-export specifiers are all relative `.ts` paths, and the scanner
  resolved the edges that matter here, including both callees of
  `findAutolinkEnd`.
- **npm/node-semver (not chosen):** library source gave 106 functions, 9
  Wave-0, 42 Wave-1, and 20 cycle SCCs at commit
  `10745038c12c6f98e0079b3f28365f28bf74f8e2` (version 7.8.6, ISC). Fifteen
  of its 16 exposed Wave-1 candidates carry unresolved calls, and some
  missing edges are plainly wrong. `functions/cmp.js:cmp`, for instance,
  calls six sibling modules it requires at the top of the file, yet the
  scan reports zero callees. CommonJS default requires look much weaker
  than ESM named imports in this scanner.
- **Boundary cleanliness:** semver's nine leaves include a constructor, two
  `toString` methods, an options-object identity function, and two array
  predicates. Only `isDigit` and `isLetter` compute anything, and even they
  accept `string | undefined`. Marked's leaves aren't pristine either, as
  the log below shows, but its `helpers.ts` holds real typed string work.
- **Tests with the Node available here:** marked's TypeScript runs directly
  under Node v22.23.5 type stripping, and 452 unit tests passed with
  nothing installed. Semver's suite couldn't start, because it imports
  `tap` and no dev dependencies were present. That isn't a verdict on
  semver, it's simply the environment we had. It still decided the pick,
  since an unmodified test suite we can actually run is the point.
- **License:** marked is MIT and semver is ISC, so neither was a problem.
  Marked is copyright the MarkedJS contributors (2018 onwards) and
  Christopher Jeffrey (2011-2018), and the pilot doesn't vendor its code.

### How the ordinary config and alias setup fared

This one deserves a straight answer, because v0.6.0 spent many review
rounds on contrived configs. In the ordinary case, almost nothing happened.

Marked's real setup is a `tsconfig.json` with `NodeNext` modules and
`allowImportingTsExtensions`, a `tsconfig-type-test.json` that extends it
and maps `marked` to `./lib/marked.d.ts` under `paths`, an esbuild config
with no alias at all, and a flat ESLint config. Scanning with all of that
present, then again with the tsconfigs removed, then again with
`package.json` removed too, produced identical library waves every time.
The `paths` entry is test-only and no source file imports `marked`, so it
quite correctly changed nothing.

The one config artefact that did show up was noise rather than danger.
`esbuild.config.js` is both read as configuration and scanned as source, so
its `config` function arrived as a 33rd Wave-0 leaf. Semver behaved the
same way from the other direction. It has no tsconfig, no `imports` or
`exports` map, and a legacy ESLint config that discovers local config files
by reading the directory, and removing every config left its scan byte for
byte identical. Ordinary repos like these simply don't exercise the alias
machinery, and a pilot like this one can't validate it.

Two scanner limits mattered far more in practice. First, the JSON report
caps `candidates` and `actionable_units` at 25 and each wave's function
list at 12, so a 99-node log cannot be read off one scan. We reconstructed
the full list from closure scans (each file with its transitive imports,
where the wave counts subtract cleanly) and a source audit, and the result
reconciles exactly with the global counts. The report doesn't emit edge
totals or an unresolved aggregate either, so this doc claims no
resolved-edge coverage percentage; computing one from a capped graph would
be inventing a number. Second, TypeScript types don't
reach the resolver at all. Every row reports `typed_params: 0`, and a
method call on a parameter stays unproven, so `rtrim`, `trimTrailingBlankLines`,
and a dozen other call-free helpers sit in Wave 1 purely because `str.slice`
looked unresolved. Wave 1 here means "the scanner couldn't confirm a call"
at least as often as it means "this calls a leaf".

## What Migrated, and What the ABI Could Express

We counted a node as expressible only when its parameters and return map
directly onto generated ABI types, with the shim allowed to fill defaults
but not to project fields out of objects or invent a wire encoding. That
line matters. Plenty of nodes could be forced through by dismantling a
token in JavaScript and reassembling it afterwards, and several Wave-0
renderer methods just return a constant, but calling that an ABI that
expresses the node would flatter the result.

- **Exact, six nodes:** Wave-0 `isAsciiAlphanumeric`,
  `countUnmatchedClosing`, and `canPairRuns`, then Wave-1
  `findAutolinkEnd`, `findClosingBracket`, and `backtickRunLength`. Index
  kernels convert between the bridge's UTF-8 bytes and JavaScript's UTF-16
  code units inside the kernel, so an astral character counts as two units
  and a lone surrogate still gets the right answer.
- **Guarded, eight nodes:** Wave-0 `expandTabs`, then `rtrim`,
  `trimTrailingSpaceTabNewline`, `trimTrailingBlankLines`,
  `dedentColumns`, `escapeHtmlEntities`,
  `decodeNumericCharacterReferences`, and `firstLine`. Each returns a
  string built from its input, and `napi_get_value_string_utf8` turns a
  lone surrogate into U+FFFD before the kernel ever sees it. The pilot
  shows this rather than asserting it: JavaScript escapes `"a\uD800<"` to
  `"a\uD800&lt;"`, while the unguarded native call returns the replacement
  character instead. The shim therefore tests for a lone surrogate first
  and falls back to the untouched upstream body when it finds one. That
  guard is a regex scan in JavaScript on every call, and it's inside every
  number below.
- **Numeric domain:** `i64` parameters reject fractions, `NaN`, and missing
  arguments, where the TypeScript signatures say `number` or optional. The
  internal call sites always pass integers, so nothing broke, but the ABI
  is narrower than the declared type and the shim has to supply defaults.

The public API didn't change at all. The runner patches only internal
declarations in a staged copy, keeps each upstream body as `__js_<name>`,
and leaves `src/marked.ts`, the exports map, and every test file alone.

## Numbers, End to End Through Node

One fresh process per stage per pass, five passes, each child reporting its
own median after warmup. The spans across passes, measured as
`(max - min) / median`, ran from 0.7 to 6.4 percent. Chatty `decodeBig` had
the widest span at 6.41 percent, and 9 of the 24 stage-and-workload spans
exceeded 3 percent, so I wouldn't read much into the near-neutral Wave-0
results. The large gaps below are still well outside that spread.

- **79 KB document:** baseline `5.512 ms`, Wave 0 `5.595 ms` (0.99x),
  chatty Wave 1 `11.030 ms` (0.50x), final `11.002 ms` (0.50x).
- **50 KB of autolinks:** baseline `2.107 ms`, Wave 0 `2.658 ms` (0.79x),
  chatty `4.405 ms` (0.48x), final `4.047 ms` (0.52x).
- **43 KB of escapes and entities:** baseline `2.189 ms`, Wave 0
  `2.154 ms` (1.02x), chatty `2.442 ms` (0.90x), final `2.446 ms` (0.89x).
- **The seam alone, 400 long URLs:** baseline `0.168 ms`, Wave 0
  `0.323 ms`, chatty `0.324 ms`, final `0.227 ms`. Collapsing the seam
  recovered 30 percent of the chatty cost, which is real, and it still
  didn't beat V8.
- **Coarse direct calls:** escaping one 73 KB string took `0.652 ms`
  against `0.895 ms` in JavaScript (1.37x). Decoding one 68 KB string
  took `0.902 ms` against `0.877 ms` (0.97x), because the kernel makes two
  passes and the guard makes a third.

Crossing counts explain the parse numbers better than any kernel profile
could. Parsing the 79 KB document crosses Node-API 8,764 times, including
3,601 escapes and 2,401 entity decodes on strings that are mostly a few
dozen characters. Worse, `firstLine` receives the remaining source rather
than a line, so its 840 calls each copy a large suffix of the document and
scan it again for lone surrogates. Removing just that one node from the
chatty tree took the document from `11.42 ms` to `8.47 ms` in a single-pass
ablation, and removing escape and decode together took it to `9.03 ms`.
A borrowed string view, or even a substring parameter, would change this
picture more than any kernel tuning.

## Every Wave-0 and Wave-1 Node That Didn't Migrate Then

Eighty-five of 99 nodes stayed in TypeScript in the v0.6.0 run. The data section above says which of them moved later and which still can't, while the list below stays as the evidence that shaped the ABI. Each appears once below under
its primary blocker, and the groups are ranked by how many nodes that gap
blocks, because that ranking is what should drive ABI work. Secondary
blockers are common and noted where they'd mislead otherwise.

### Structured objects, tokens, options, and `this` (43 nodes)

The generated ABI has no object, record, or receiver type, and marked's
whole middle is tokens going in and tokens coming out.

- **Wave 0:** `scanLastPossibleEmStrongDelClosers` returns a frame object
  that also holds the source string by reference. `_getDefaults` builds a
  fresh options object. `hasLinks` takes a `Links` object or `undefined`
  and walks its keys. `Marked.setOptions` spreads options into `this`.
  `_TextRenderer.br`, `.checkbox`, `.codespan`, `.html`, and `.text`, and
  `_Renderer.br`, `.checkbox`, `.def`, `.hr`, `.html`, `.space`, and
  `.tablerow` all take a token, even when the body ignores it or reads one
  field.
- **Wave 1 token consumers:** `_TextRenderer.del`, `.em`, `.image`, `.link`,
  and `.strong`, plus `_Renderer.blockquote`, `.heading`, `.listitem`,
  `.paragraph`, `.tablecell`, `.strong`, `.em`, and `.del`. These also call
  `this.parser.parseInline`, so they'd need a callback as well as a token.
- **Wave 1 token producers and state readers:** `_Tokenizer.space`,
  `.paragraph`, `.escape`, `.br`, and `.autolink` return a token or
  `undefined` from `this.rules`. `_Tokenizer.constructor`,
  `_Renderer.constructor`, and `_Hooks.constructor` wire `this.options`.
  `isLazyDelimiter` reads lexer state and calls the `lineColumn` function
  stored in it. `hasDefaultBlocks` compares tokenizer identity against a
  snapshot.
- **Wave 1 plumbing:** `_Lexer.appendRaw` mutates a token and a private
  cache, `_Lexer.inlineTokens` carries `this` through a try/finally, and
  `Marked.lexer` and `Marked.parser` pass options and tokens through.

### Regular expressions as values (15 nodes)

Marked keeps its grammar in regex objects that callers may replace, and it
compares them by identity to decide whether a fast path is safe. A kernel
can't receive one, return one, or ask whether it's the default.

- **Wave 0:** `getParagraphRule` swaps one rule for another by identity,
  and `noopTest.exec` is a stand-in that returns `null`.
- **Wave 1 rules plumbing:** `_other.listItemRegex`, `cachedIndentRegex`,
  and `edit` build regexes, the last two through closures and a cache.
  `getEmailRules` identity-checks the active rule set. `_Lexer.rules`
  hands the whole rules object out.
- **Wave 1 rule consumers:** `closesFence`, `indentCodeCompensation`,
  `expandIndent`, `isListText`, `skipNestedMarkers`, `isOrderedText`,
  `expandNestedListMarkerTabs`, and `hasTabbedTable` each take the rules
  object, or a piece of it, and run `exec` or `test`. Several would
  otherwise be clean string kernels, which makes this gap the most
  frustrating one on the list. `skipNestedMarkers` also returns a tuple.

### Mutable shared state the host owns (10 nodes)

- **Wave 0:** `changeDefaults` assigns a module-level `let`, and
  `spendLookahead` decrements a counter inside lexer state and throws when
  the budget runs out.
- **Wave 1:** `beginInlineCloserScan`, `endInlineCloserScan`,
  `activeTagCloserHintFrame`, `activeCodeCloserHintFrame`,
  `cachedLastPossibleEmStrongCloserIndex`, and
  `cachedLastPossibleDelCloserIndex` all reach into a `WeakMap` keyed by
  the tokenizer instance. `hasPossibleTagCloser` lazily fills fields on a
  frame it's given. `_Lexer.inline` pushes onto the lexer's queue.

Object identity is the key in most of these, so a value-copying object ABI
wouldn't be enough. They need handles the host still owns.

### Functions, extension points, and promises (8 nodes)

- **Wave 0:** `_Hooks.provideLexer` and `.provideParser` return a function,
  and the scanner calls them leaves because reading a method off a class
  isn't a call it tracks. `_Hooks.preprocess`, `.postprocess`,
  `.processAllTokens`, and `.emStrongMask` are identity hooks that exist to
  be overridden, two of them generic over the output type.
- **Wave 1:** `marked` and `parseInlineMarkdown` return a string or a
  promise of one, generic over the renderer output.

### Arrays and tuples (5 nodes)

- `splitEscapedCells` returns `string[]`, and `buildCloserRunIndex`
  returns an object of number arrays. `endsInParagraph` recurses over a
  token array, `_Lexer.pushLiteralText` mutates one in place, and
  `pushValues` flattens values that may be promises into an array it was
  handed.

Typed-array slices exist in the ABI, but a JavaScript array of strings or
tokens isn't one, and copying it into a typed array is host work again.

### Nullable returns, host Unicode, and throwing (4 nodes)

- **Wave 0:** `getEscapeReplacement` returns `string | undefined` from a
  record lookup. `_Lexer.infiniteLoopError` throws or writes to the console
  depending on options.
- **Wave 1:** `cleanUrl` returns `string | null` around `encodeURI` in a
  try/catch. `normalizeLabel` needs Unicode case folding through
  `toLowerCase` and `toUpperCase`, including the U+0131 exception the
  upstream comments explain, and we weren't going to reimplement Unicode
  casing in a pilot kernel.

### What the ranking doesn't show

The string crossing itself blocks nothing outright, because a guard exists,
and it still did more damage than any single gap above. A UTF-16 string
type would delete the guard and the code-unit conversion. A borrowed view
or a substring parameter would delete the copy that made `firstLine` the
most expensive node in the pilot despite its trivial body. If ABI work has
to pick one thing from this evidence, the counts say objects and the
timings say strings, and strings are far cheaper to fix.

## Tests, Abandoned Work, and Manual Steps

The runner now stages six trees and compares them like with like, as the data section above describes. In the original run, baseline,
Wave 0, chatty Wave 1, and the collapsed final tree each passed all 452
tests in `Hooks`, `instance`, `Lexer`, `marked`, and `demo`, unmodified.
Because the upstream spec runner needs a dev dependency, the pilot instead
parsed every input under `test/specs/` with both baseline and final trees,
2,228 inputs including pedantic passes over the Markdown fixtures, and
compared HTML byte for byte. Seeded differential checks cover the kernels
directly, including astral characters, entity limits at seven decimal and
six hex digits, tabs at eight indents, and indices past the end.

What we couldn't do, stated plainly:

- `bin.test.js` and `Parser.test.js` import `@markedjs/testutils`, so two
  of seven unit files didn't run here. The upstream spec runner, UMD and
  CJS bundle tests, type tests, and lint all need dev dependencies too, and
  we didn't substitute a hand-written version of any of them beyond the
  spec parity comparison described above.
- Type checking didn't run, because `tsc` wasn't available. The wrappers
  carry the upstream signatures, but nothing verified them.
- Only Linux x86-64 ran. The slice builds through the usual `--verify-ir`
  path, and no other platform was exercised in this lane.

And the manual steps the tool didn't do, which turned out to be most of the
work:

- **Scoping and reading the scan.** Staging library source, running closure
  scans to get past the 25-candidate cap, and auditing the source to name
  every node were all hand work.
- **Deciding expressibility.** Nothing in `scan` or `advise` looks at
  parameter or return shapes against the ABI, and `typed_params` is always
  zero for JS and TS, so the grading can't tell a string helper from a
  token method. That judgement, plus the kernels and the manifest, came
  from reading the code. Kernels being hand-written is the documented
  design, but the missing shape analysis is a real gap.
- **Wiring the library.** `build` emits a module and stops there. Importing
  it into `helpers.ts` and `Tokenizer.ts`, keeping the upstream bodies for
  the guard, filling defaults, and standing in for the esbuild bundle with
  a re-export of the TypeScript source are all in the pilot runner.
- **Guarding the boundary.** The lone-surrogate guard is pilot code. The
  generated wrapper doesn't warn that `str` is lossy, and a user who trusts
  it on markdown from the wild would corrupt input silently.
- **Measuring.** The pilot writes its own multi-process harness, because it
  needs six staged ESM TypeScript trees plus crossing counts, which the
  single-setup `bench` command doesn't cover.

## Reproducing It

Build the tool, then run the pilot. It fetches marked at the pinned commit
into the output directory, scans and plans the whole repo, builds the slice
with `CC=/nonexistent/cc` quite happily, and prints ledger packets, tests,
parity, crossings, and timings.

```sh
make ALIEN_DIR=/path/to/alien build
alien-run --lib-dir "$ALIEN_DIR/lib" --lib-dir src --lib-dir examples/marked_pilot \
  examples/marked_pilot/run_pilot.aln --out /tmp/marked-pilot \
  --alien-dir "$ALIEN_DIR" --rounds 5
```

Pass `--marked-dir` to use a checkout you already have, which is how this
run worked in an offline environment, and `--rounds 0` to skip timing.
Use Node 22.18 or a later 22, because that's the range this pilot ran in
and the range the full CI suite pins. The pilot relies on built-in
TypeScript type stripping by default in place of the upstream esbuild step,
which starts at 22.18 in the Node 22 line, so older Node can't run it this
way. Later majors aren't known to be broken; nobody has tested them here.
Older Node belongs to the plain JavaScript host-version probe, which hasn't
run live yet and wouldn't cover this pilot in any case.
