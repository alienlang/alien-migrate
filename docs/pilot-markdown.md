# Pilot Report: Wave 0 and Wave 1 of Python-Markdown

I took a real public Python repository through the static waves using only the generated
ABI, and the first honest result was that it got slightly slower. Python-Markdown ended
up 1.5% slower end to end, because the nodes that ABI could express weren't where the
converter spends its time. v0.8.0 reran it on ranges, tuples, records, and host-run
matches, and the coarse stage now sits at about even. Both results are the point of this
pilot, since together they say which ABI work changed the answer and which crossings
still aren't worth making.

## At a Glance

The pilot first migrated 26 of the 230 Wave-0 and Wave-1 nodes, kept the public API unchanged,
and passed the unmodified upstream suite. Most of what's left needs a host object or a
receiver. The computation worth having then sat behind `list[str]` and a second return
value, and the later sections follow what happened when those boundaries, and then
ranges and records, arrived.

- **The first run, end to end on upstream's own documentation:** the full migration ran at 0.98x on the
  core converter (134.7 ms to 136.8 ms) and 0.99x with ten extensions (197.6 ms to
  200.5 ms), over 68 files and 312,396 characters. Every stage produced output identical
  to upstream.
- **Seam collapse:** `is_blocked` reached 1.56x once it absorbed `rule_of_3`, up from
  1.45x with the boundary still between them. A delimiter-heavy document couldn't see
  that gain, though, and it ran at 0.97x overall.
- **Coverage in that run:** 6 of 62 Wave-0 nodes and 20 of 168 Wave-1 nodes moved. Four more nodes
  were expressible and I abandoned them anyway, while 12 stubs hold no computation and
  don't count either way.
- **Correctness:** 1,238 upstream tests passed and 52 skipped, out of 1,290 total, the
  same as upstream, at the final stage of each run. Direct comparisons against the
  original functions grew from 108,046 in the first run to 171,499 in the v0.8.0 rerun.
- **The useful gaps then:** `list[str]` blocked 10 nodes and 243 upstream lines, and a single
  return value blocked another 10. Those two groups hold real text transforms, which is
  more than I can say for the 78 nodes that need a host object.
- **One of those nodes now runs:** `NormalizeWhitespace.run` migrated through the new
  `str-list` ABI at **1.10x** end to end through Python. The whole converter still
  wasn't faster in that release, which the next section doesn't try to soften.
- **The v0.8.0 rerun separates the boundary types.** On the shipped native
  codec, stage 6 ran at **1.01x** on the core converter and **1.03x** with
  extensions, and that's a migration someone could ship. The chatty stage 7
  ran at **0.97x** core and **1.01x** with extensions, because the
  placeholder search still replays at only **0.18x**. The dated first-codec
  run stays in the report too, where stage 7 had fallen to **0.83x** core,
  because it's the evidence the codec work came from.

## What v0.7.0 Integration Changed

The rest of this report records the pilot as it ran, including the limits that
shaped it. Several of those limits were the point, and this release fixed them,
so I re-ran the pilot rather than editing its history into a better story.

The scanner now returns all 411 package functions in `nodes`, with diagnostics
and call coverage (50.7% of 2,382 call sites), and `alien-migrate.sexp` can
exclude tests instead of making you point the scan at a subdirectory. Proven
string receivers also moved six functions into Wave 0, which now holds 68.
More useful than either count, `call_wave` and `wave_reason` separate confirmed
depth from ignorance: 68 leaves, 115 nodes with unresolved calls and no
confirmed callees, 59 with confirmed callees only, and 169 with both. The
ledger orders work by that depth and labels the unknowns, and it planned the
whole repository (1,476 nodes) in 0.443 s.

`NormalizeWhitespace.run` is stage 4 of the runner. A thin shim extracts
`md.tab_length`, the only instance state the body reads, and one kernel call
carries the document as `list[str]` in and out. It drops placeholder bytes,
rewrites carriage returns, expands tabs by codepoint column, and empties later
all-space lines while keeping spaces on the first one. Tuples, non-string
elements, lone surrogates, and absurd tab lengths stay with upstream, because
the generated wrapper would otherwise change the exception or the result.

- **The node:** **1.10x** on upstream's 68 documentation files (7,989 lines),
  3.857 ms to 3.497 ms medians over 15 interleaved rounds. That includes the
  shim, both list copies, a sizing pass, and a buffer retry on larger files,
  measured against several CPython C builtins and a regex.
- **Parity:** 118,420 direct comparisons passed, including 2,074
  NormalizeWhitespace documents at five tab lengths. The unmodified upstream
  suite had 1,238 tests passed and 52 skipped, out of 1,290 total, at stage 4.
- **The converter:** 136.945 ms against 134.586 ms upstream on the core
  documentation run, or 0.98x in that run. Stage 3 measured 138.090 ms, so the
  coarse node recovered part of what the chatty nodes cost and no more. The
  original 0.98x headline stays the honest summary.

String lists and pairs don't unlock the other 19 nodes in those two groups by
themselves. Some also need codepoint indices, a config, or a receiver, and this
release only proves that one clean document transform crosses well. The
unchanged-result signal and heap buffer for spilled signatures also landed, but
the escapers below weren't reworked to use them, so their numbers haven't
changed.

## What the v0.8.0 Data Boundaries Changed (2026-12-31, Python Codec)

These are the numbers from 2026-12-31, before the native codec landed. I've
left them standing because they're the evidence for what the interpreted
codec cost, and the shipped combination gets its own section after them.

Sixteen more Wave-0 and Wave-1 nodes now run in kernels, for 43 of 230, and
the most useful result isn't the count. The same library came out ahead with
coarse native boundaries, about even after record lists, and well behind
once tiny calls each paid for a match tape, so I've kept those as stages 5,
6, and 7 rather than averaging them into one number.

### The whole library, beside v0.7.0

v0.7.0 published the core converter at 0.98x (136.945 ms against 134.586 ms
upstream, after NormalizeWhitespace recovered part of the escapers' cost) and
the ten-extension run at 0.99x in its earlier stage-3 measurement. This run
re-measured stage 4 in the same process, at 1.00x core and 0.98x with
extensions, and that same-process stage is the fairer bridge to the new ones.

- **Stage 5, coarse native boundaries:** **0.98x** core (137.234 ms against
  134.731 ms) and **1.01x** with extensions (194.775 ms against 196.664 ms).
  The extension gain is real but modest, and three full runs put it at 1.01x
  to 1.03x. Core code doesn't run the table scanner, so it has almost
  nothing to gain here.
- **Stage 6, record lists added:** **0.98x** core and **1.00x** with
  extensions (196.125 ms). List items and attribute records absorbed the
  table scanner's gain rather than adding to it.
- **Stage 7, chatty match and range nodes added:** **0.83x** core
  (161.966 ms), **0.90x** with extensions (219.476 ms), and **0.68x** on the
  delimiter-heavy document (246.513 ms against 168.547 ms). The library got
  slower, plainly, and the crossing count below explains why.
- **Correctness at stage 7:** 1,238 upstream tests passed and 52 skipped,
  out of 1,290 total, with the suite unmodified. Direct comparisons against
  the original functions rose to 171,485, and every stage produced output
  identical to upstream before I timed it.

The core and extension differences in stages 5 and 6 are close to the noise
on this shared host, where coefficients of variation ran from 0.5% to 3.0%.
I wouldn't claim the core converter moved at all. The stage-7 loss is far
outside that band in every run.

### Which nodes moved, and why they were grouped this way

Stage 5 holds `BlockProcessor.detab` through a pair of strings and
`TableProcessor._split` through a string list. Both types arrived in v0.7.0,
and the blocker log already said the computation fit. A match tape wouldn't
have helped the table scanner, because its internal `finditer` produces a
token per pipe and backtick run, so the kernel writes that ASCII pattern out
behind a shim that checks the pattern's identity. An internal regex doesn't
become free because a tape exists. It either stays in the host loop, or
someone writes it out for a fixed pattern and proves the copy.

Stage 6 is where batching had its best chance with records.
`get_attrs_and_remainder` absorbs `re.Scanner` and all four of its handlers
into one crossing for the whole attribute string, and `OListProcessor.get_items`
takes a whole list block at once. Neither was enough work. Replaying the
inputs one core and one extension run actually produced, table splitting ran
at **7.07x** and detab at **1.20x**, while list items ran at **0.37x** and
attribute lists at **0.20x**. The generated Python data runtime walks every
record field twice, once to validate the tape and once to build dicts, and
then the shim turns dicts into the tuples or plain strings the library wants.
An attribute string in the documentation averages 15 characters. There's no
reading of those numbers where a record list is the right boundary for it.

Stage 7 moves the text-returning match family and the two codepoint nodes
that are really text plus indices. `SimpleTextInlineProcessor`,
`EscapeInlineProcessor`, the deprecated simple-text pattern, and both
unescape match consumers take a tape with the groups and spans, while the
host still runs its own pattern. I didn't count the element-returning
`handleMatch` methods as moved. A record can carry a tag and some text, but
it still can't hold an element, its attributes as a tree, or the
`AtomicString` and stash work around it, and abi.md already says a tape can
carry text computation inside such a shim without moving the node itself.

### Eight codepoint nodes became two

Substring ranges and match spans made two of the eight straightforward, and
the other six weren't really waiting on an index type.

- **Moved:** `InlineProcessor.__findPlaceholder` runs the stored pattern in
  the shim from the codepoint index and crosses with the match, so a replaced
  pattern still works. `DelimiterProcessor.is_break` takes one placeholder as
  a codepoint range, which is the shape ranges suit, since Python slices a
  few codepoints instead of a suffix.
- **Still host work:** the two `_HTMLParser` methods delegate to the standard
  library and call `handle_data`. `HTMLExtractor.line_offset` and
  `check_for_whole_start_tag` would each slice the rest of the document in
  Python on every cache extension or tag check, and the tag check's
  identity-keyed set of unclosed positions is what keeps it from going
  quadratic. `find_code_spans` needs a mutable dict of run lists, and
  `_isLinkScanned` is an identity cache by design.

`__makePlaceholder` also moved through a pair, because it sits beside the
placeholder search in the ledger. It's a useful control: 4,566 replayed calls
ran at about upstream speed through the native pair bridge, which says the
stage-7 problem is tape construction in Python rather than crossing as such.

### The crossings account for the loss

I counted crossings in a separate, untimed run of each workload, since a
counter inside the bench would have taxed the chatty stages for measuring
them. There were no fallbacks from the new kernels in either documentation
run.

- **Core documentation:** stage 5 made 102 new crossings, and stage 6 made
  353. Stage 7 made 5,086, of which `__findPlaceholder` and
  `__makePlaceholder` were 2,308 each, with 102 break checks and 15 other
  match calls. The placeholder search replayed at **0.04x** (34.316 ms
  against 1.437 ms for 4,566 captured calls), roughly 7 microseconds of
  extra tape work per call even when the replay keeps everything hot.
- **Ten extensions:** stage 5 made 1,617 crossings, mostly 1,407 table rows
  that each repaid their crossing many times over. Stage 7 made 6,541, and
  the extra 4,622 over stage 6 are again placeholder searches, placeholder
  names, and break checks rather than table or list work.
- **The break check didn't pay either.** Its replay ran at **0.16x**, because
  the shim converts the receiver's set to a list and the wrapper slices and
  encodes the range for a test that upstream does with `startswith` and a
  set lookup. Escape handling has the same shape in miniature, since
  `ESCAPED_CHARS` crosses as a string list on every call because extensions
  append to it.

The conclusion I'd carry forward is narrow. These types express nodes the
old ABI couldn't, and the parity and upstream suites say the expressions are
right. In Python, though, a record or a match should cross only when the
kernel replaces a loop the host would otherwise run thousands of times, and
Markdown's placeholder search isn't that loop. Collapsing
`__processPlaceholders` would be, but that caller builds elements and sits
in a recursion cycle, so the boundary that would make this fast is still the
element protocol the pilot hasn't justified.

### Gaps the kernels had to work around

Three shapes in the record stage don't quite exist yet, and the pilot notes
them rather than waiting for another lane's work. Attribute lists return a
list of tuples beside a remainder, while ordered list items return a list
beside `STARTSWITH`. A record can't hold a list, so the remainder rides as a
final record with no key and the start number rides on the first item. The
tuple record form is the shape attribute lists genuinely want, since upstream
returns tuples from three handlers and a list from the fourth, a distinction
the kernel now carries in a kind field. A tuple form would remove the dict
conversion, although these numbers suggest it wouldn't rescue a 15-character
attribute string unless decoding also left the Python runtime.

Unicode stays where the interpreter's tables are. List markers return the
block to upstream when a non-ASCII character sits where a digit could,
unescape does the same for Unicode digits and surrogates, and
`get_class_and_title` didn't move at all because `lower` and `capitalize` are
the computation. Lone surrogates, replaced fixed patterns, subclasses, and
arguments whose exceptions would change all keep upstream as well.

### How the timing compares with v0.7.0

The method is the v0.7.0 one where it can be: the same pinned upstream
commit, 68 documentation files, ten extensions, and delimiter document, all
stages in one process with the order reversed on alternate rounds, medians
of seven rounds for the documentation runs, and output checked against
upstream before timing. Python 3.14, Linux x86-64, Alien `-O2`, and
`CC=/nonexistent/cc` also carry over, as does the shared, unpinned host.

It isn't identical in two ways worth stating. Three more stages now interleave
in that process, so cache and thermal conditions aren't the v0.7.0 conditions,
and the published v0.7.0 absolutes came from an earlier run under different
load. That's why stage 4 reruns here as the bridge. The node timings are also
new: the harness captures the real inputs from one core and one extension run
and replays them, with repeats noted in `bench.json`, instead of timing a
synthetic row that could flatter either side.

### The shipped combination, rerun end to end

Later on 2026-12-31 I merged the finished data codec, meaning tuple records,
per-schema codecs, and native Python encode and decode. Review then changed
the bridge underneath the pilot and a few of its shims, so I reran every stage
again on 2027-01-01 without retuning the migration, and the run below is
entirely that new one. The one natural shape change was attribute
lists, which now cross as a tuple list instead of dict records. Tuples didn't
remove the kind field, though, because they can't: upstream returns tuples
from three handlers and a list from `_handle_key_value`, and a homogeneous
tuple list has no other way to say which entries were lists. The shim no
longer converts dict keys, but it still rebuilds that one handler's lists.

The published run below is the third of three full runs. Core stage 6 ranged
from 1.00x to 1.01x and stage 7 from 0.97x to 0.98x, while extensions ranged
from 1.02x to 1.03x and 1.00x to 1.01x, so I wouldn't read the second decimal
as a property of the code. Other sessions were working on the same unpinned
machine throughout, with the one-minute load average around 3, which is one
more reason those ranges matter more than any single median.

- **Core documentation, against 134.115 ms upstream:** stage 1 ran at 1.01x
  (132.710 ms), stage 2 at 0.99x (136.148 ms), stage 3 at 0.99x (135.700 ms),
  stage 4 at 1.00x (133.490 ms), stage 5 at 0.99x (135.071 ms), stage 6 at
  **1.01x** (133.385 ms), and stage 7 at **0.97x** (138.336 ms).
- **Ten extensions, against 197.546 ms upstream:** stage 1 ran at 1.00x
  (198.337 ms), stage 2 at 0.98x (201.706 ms), stage 3 at 0.99x (200.327 ms),
  stage 4 at 0.99x (199.092 ms), stage 5 at 1.02x (193.811 ms), stage 6 at
  **1.03x** (192.330 ms), and stage 7 at **1.01x** (196.316 ms). The
  delimiter-heavy document improved from 0.68x to 0.92x at stage 7, which is
  where the placeholder crossings were densest.
- **The record nodes now pay for themselves.** On the same captured inputs,
  attribute lists went from 0.20x to **1.93x** and list items from 0.37x to
  **1.08x**. Table splitting measured 7.64x and detab 1.24x, since those
  boundaries were already native and their movement is the shared machine
  talking. NormalizeWhitespace measured 1.10x in this run, and I'd treat that
  the same way rather than as a new claim about the node.
- **Chatty calls got much cheaper without becoming cheap.** The placeholder
  search replay improved from 0.04x to 0.18x (6.604 ms against 1.203 ms for
  4,566 calls), and the break check went from 0.16x to 0.36x. The crossing
  counts didn't change at all, so 2,308 searches in the core run still cost
  several milliseconds that upstream's regex and tuple never spend.

The honest summary changed in an interesting way. Stage 6 is now a migration
someone could ship, at about even on the core converter and slightly ahead
with extensions, where the table scanner does most of the useful work.
Stage 7 still isn't one I'd recommend for Python-Markdown, because expressing
`__findPlaceholder` was never the same as having a reason to cross for it. The
codec removed an unfair tax on records. It didn't move the element tree, and
that remains where a fast version of this library would have to come from.

Correctness didn't move with the numbers. The final stage again had 1,238
upstream tests passed and 52 skipped of 1,290, with the suite unmodified and
171,499 direct comparisons matching. The methodology is also the same one
described above, with the same caveat about stages interleaving on a
shared, unpinned host. The native codec did grow the extension, from 91,856 B
to 119,432 B, while the kernel object stayed at 31,688 B. A few hundred of
those bytes are the bridge's absent-key helper, which this pilot never calls:
its record shapes only cross on the way back, and its data inputs are matches and
a substring range.

## Choosing the Repository

I scanned both suggested candidates before choosing, and neither one looked good in the
way `tomli` did. The tool has no way to exclude tests, so I pointed `--repo` at each
shipped package instead of the repository root. Scanning the roots put sqlparse's tests
and benchmarks, and most of Markdown's test suite (852 of its 1,476 functions landed in
Wave 8 alone), into the waves, which would have made
the blocker log mostly about code nobody ships.

- **Resolved edges favored sqlparse, slightly.** The scanner resolved 57.0% of sqlparse's
  827 call sites, against 47.8% of Markdown's 2,377. Markdown had 1,240 unresolved call
  sites across 293 of its 411 functions, while sqlparse had 356 across 99 of 174.
- **Wave-0 boundaries favored Markdown, decisively.** Almost every sqlparse leaf mutates a
  token list, walks parent pointers, identity-compares tokens, or yields from a stream,
  and the scanner put 6 generators in Wave 0. The only clear candidate I found was
  `remove_quotes`, with `leading_ws` as a trivial second. Markdown's leaves and first
  callers include six HTML escapers and several block tests, which are real string work.
- **Test suites favored Markdown in this environment.** Its suite uses `unittest`, so it
  ran once I supplied entry-point metadata and PyYAML. Sqlparse needs pytest, which isn't
  installed here, and I had to fetch pytest and four dependencies to see its 537 tests
  pass at all.
- **Licenses didn't separate them.** Both use the BSD three-clause license, so I didn't
  need to vendor anything either way.

I picked [Python-Markdown](https://github.com/Python-Markdown/markdown) at commit
`448dda53d37dc8ff897bce96a35aeb444cf3fcdc`, and I didn't add a third candidate. Sqlparse
was the poor one, but Markdown had enough expressible work to answer the question, and a
third scan wouldn't have changed what the pilot needed to show.

## What the Scan Actually Said

The scanner found 411 functions in 33 files across eight waves. Wave 0 holds 62 nodes,
and Wave 1 holds 168.

Wave 1 isn't really the first ring of callers, and that's the most important thing I
learned about the waves. An unresolved call forces a node to wave 1 or higher, so 145 of
the 168 Wave-1 nodes carry an unresolved call and only 47 have a resolved in-repo callee
at all. `Markdown.convert` sits in Wave 1 beside the escapers, even though convert is the
whole pipeline. It landed there because it dispatches registered processors, so its
callees are data and the scanner can't see them.

That also explains the timings. Profiling the documentation workload puts the time in
`__applyPattern`, the serializer's tree walk, `Registry.__getitem__`, regex searches and
`is_block_level`. The escapers I migrated do run thousands of times, but they weren't a
large share to begin with, and CPython's own C `str.replace` was doing them well.

Two scanner limits shaped the manual work. The JSON report truncates `candidates` and
`actionable_units` to 25 rows and each wave's function list to 12, so the tool as shipped
can't produce a complete blocker log for a repository this size. I ran the scanner's own
inline analysis with those caps removed, checked that every count and the first 25 rows
matched the shipped output exactly, and used that full list for the log. The report also
doesn't emit call-site totals, so the resolved-edge numbers above come from counting the
same analysis rather than from the JSON.

## What Migrated

I used only the generated `str`, `i64` and `bool` to `str-out`, `i64` and `bool`
wrappers, with no `custom-als` bridge. A hand-written CPython materializer could reach
much more of this codebase, as the tomli pilot shows, but that would have told us nothing
about the ABI. The kernel does the computation in every case below. A Python shim may
extract scalar fields, guard the domain, assign a result, or raise the exact upstream
exception, and it may not do the transform or walk a container.

- **Wave 0, 6 nodes:** `wikilinks.build_url`, `DelimiterProcessor.rule_of_3`,
  `attr_list.isheader`, `TocTreeprocessor.set_level`, `HtmlStash.get_placeholder` and
  `__meta__._get_version`.
- **Wave 1, 20 nodes:** the six escapers (`_escape_cdata`, `_escape_attrib`,
  `_escape_attrib_html`, `toc.escape_cdata`, `util.code_escape` and the fenced-code
  `_escape`), plus `code_unescape`, both placeholder postprocessors, `dequote`,
  `looseDetab`, the footnote `detab`, `BlockQuoteProcessor.clean`, `sanitize_name`,
  four block tests, `parseBoolValue`, and `is_blocked` as the collapse step.

Several of these needed more care than their size suggests. The escapers keep existing
entities through a case-insensitive regex, and Python's `[a-z]` under `re.I` also matches
U+0130, U+0131, U+017F and U+212A, so the kernel recognizes their UTF-8 forms.
`sanitize_name` decodes codepoints and checks the full XML name ranges, which I compared
against upstream for every codepoint. The hash-header test turned out to depend only on
whether a line starting with `#` ends in a backslash the pattern can't pair, and I
checked that predicate against Python's `re` over every short string in the alphabet.

Two ABI limits forced workarounds, and both are worth fixing. The generated bridge can't
compile a `str-out` kernel once the output buffer lands in a stack-spilled argument slot,
which happens at six input words. Three `str` parameters already cross that line, so
`build_url` cleans the label in Alien and the shim adds the base and end, while
`_get_version` receives the release kind as a code instead of a string. Strings also
arrive as UTF-8 with no codepoint length, so any node whose indices count codepoints
stayed in Python.

## End-to-End Numbers

I measured four stages in one process, interleaving them round by round and checking the
output against upstream before timing anything. Stage 0 is upstream, stage 1 adds Wave 0,
stage 2 adds Wave 1 with `rule_of_3` still crossing the boundary from Python, and stage 3
collapses that seam. The numbers below are medians on Linux x86-64 with Python 3.14 and
Alien `-O2`, built with `CC=/nonexistent/cc`. This host is shared, so coefficients of
variation ran from 0.3% to 2.0% and I wouldn't read anything into differences under
about 1%.

- **Upstream documentation, core converter:** stage 1 ran at 0.99x (135.96 ms), stage 2
  at 0.99x (135.52 ms), and stage 3 at 0.98x (136.79 ms), against 134.70 ms upstream.
- **Upstream documentation, ten extensions:** stage 1 matched upstream at 1.00x
  (197.59 ms), stage 2 ran at 0.98x (201.31 ms), and stage 3 at 0.99x (200.55 ms),
  against 197.65 ms upstream. The extensions were toc, attr_list, footnotes, fenced_code,
  tables, wikilinks, admonition, def_list, abbr and md_in_html.
- **Delimiter-heavy document, 57,238 characters:** stage 2 ran at 0.98x (174.61 ms) and
  stage 3 at 0.97x (175.68 ms), against 170.54 ms upstream.

The seam collapse is real, and it's also far too small to matter here. Calling
`is_blocked` 81,000 times took 10.61 ms upstream, 7.33 ms with the leaf migrated
separately, and 6.82 ms once the caller absorbed it. That's 1.45x before the collapse
and 1.56x after, so removing the boundary bought another 7% of a call that the converter
makes a few thousand times per document. A tuple type would help more than the collapse
did, because the shim still unpacks `opener[2]` and `opener[3]` on every call.

Direct escaper timings show where the boundary pays and where it doesn't. These call the
kernel and `serializers._escape_cdata` directly, without the shim.

- **Short strings lose:** 15 characters took 0.202 us in the kernel against 0.084 us
  upstream, which is 0.42x. Most text nodes in a real document look like this.
- **Medium strings win:** 275 characters took 0.288 us against 0.643 us, which is 2.23x,
  because one pass replaces a regex substitution plus two replaces.
- **Clean strings lose badly:** 60,000 characters with nothing to escape took 20.64 us
  against 1.68 us, which is 0.08x. Upstream scans in C and returns the same string,
  while `str-out` always copies and can't say "unchanged".
- **Large output pays twice:** 36,000 characters with plenty to escape took 242.04 us
  against 271.46 us, which is 1.12x. The bridge gives the kernel a 2,048-byte stack
  buffer first, so anything larger runs the whole kernel to count the length and then
  runs it again to write.

An unchanged-result signal and a size hint would fix the last two, and I think they're
worth more than several new parameter types. They'd help every string kernel that
already exists.

## What Didn't Move, Ranked by Nodes Blocked

[The blocker log](pilot-markdown-blockers.md) names all 204 nodes with a reason each.
These are the totals, using one primary reason per node.

- **78 nodes need a host object,** mostly an `etree.Element` or a `re.Match`. A handle
  alone wouldn't unlock them, since the kernel would need to read and mutate the tree.
- **34 nodes need a mutable receiver.** Most of them are constructors and resets, so the
  count overstates the value.
- **22 nodes dispatch through data,** including `Markdown.convert` itself. No parameter
  type fixes a call graph that isn't in the source.
- **13 nodes need a dict or set,** 12 hold no computation, and 10 each need a list or a
  second return value. Those last two groups are the ones I'd build first, because they
  hold `NormalizeWhitespace.run`, `TableProcessor._split`, `OListProcessor.get_items` and
  `BlockProcessor.detab`.
- **8 nodes use codepoint indices,** 7 do host work such as walking frames, 3 need a
  formatted exception or an iterator, 2 need the Unicode database, and 1 node takes `object`.
- **4 nodes were expressible and I abandoned them.** `strip_tags` carries the inline HTML
  pattern, which I didn't want to hand-write for headings alone, and two unescape helpers
  depend on a regex an extension can replace at runtime.

I'd order the release's ABI work by computation unlocked rather than by node count. A
`list[str]` type comes first, then multiple returns, then the `str-out` unchanged signal
and size hint, then the argument-slot limit that three string parameters already hit.
Codepoint length would make the HTML and link scanners tractable after that. Object
handles look biggest in the log, but they need a protocol rather than a type, and this
pilot gives no evidence about what that protocol should be.

## Manual Steps the Tool Didn't Do

The tool scanned, built the zero-C extension, and verified the IR. Everything that
connected the kernels to a real package was manual, and that gap is larger than the ABI
gap for day-to-day use.

- **Enumerating the waves:** the report truncates to 25 candidates and 12 functions per
  wave, and it has no way to exclude tests and benchmarks. I chose the package directory
  by hand and ran the scanner's analysis without its caps.
- **Deciding what's expressible:** the scan grades leaves by loops and line count, which
  put `_get_stack_depth` and an abstract `BlockProcessor.run` at the top of Wave 0. It
  doesn't look at parameter or return types, so nothing in the report says which nodes the
  ABI can carry. That classification is the blocker log, and I wrote it by reading the
  source.
- **Writing the kernels and the shims:** the tool doesn't transpile, which the design
  already says plainly. The shims also had to patch imported aliases in five other
  modules, since `from ..util import parseBoolValue` binds a second name the tool doesn't
  track.
- **Guarding the domain:** the shims fall back to upstream for `str` subclasses, lone
  surrogates, non-string arguments and out-of-range integers, with the one
  direct-call exception below. The generated wrapper accepts subclasses and
  raises on surrogates, so without those guards the migration would have
  changed behavior quietly. Two tag shims were the last to get this right:
  `isheader` and `set_level` now catch the bridge's `UnicodeEncodeError` for
  a lone surrogate in an element tag, exactly as the escapers already did.
  `is_blocked` also falls back when the bridge can't carry its arguments, so
  a string where a bool belongs, a float run length, or an integer past
  64 bits gets upstream's answer. Those aren't shapes the processor builds,
  but a `try` block costs nothing in CPython when the call is accepted, so
  the hot seam doesn't pay for type checks it doesn't need. Its fallback
  pairs upstream's one-line test with the original `rule_of_3`, because the
  upstream `is_blocked` body would dispatch to the migrated leaf and raise
  the same bridge error.
- **The one exception is a direct `rule_of_3` call.** That leaf is installed
  as the generated function itself, so `rule_of_3(1, 2**64)` raises the
  bridge's `OverflowError` and a float length raises its `TypeError`, where
  upstream returns a bool. A Python wrapper around it measured about 44
  percent slower on the leaf in a local probe, and stage 2 exists to show
  what the uncollapsed seam costs, so I didn't spend that on arguments no
  delimiter run can produce. Ordinary run lengths are unaffected, and the
  library's only caller is `is_blocked` itself.
- **Preparing upstream:** a bare clone doesn't run its own suite, because extensions load
  through entry points that an installer normally writes. The script generates that
  metadata from `pyproject.toml`, and it says so when PyYAML is missing rather than
  pretending the whole suite ran.
- **Measuring stages:** `alien-migrate bench` compares two sides, and this pilot needed
  four stages in one process with the patches swapped between rounds, so the harness
  times them itself.

## Reproducing Locally

The script fetches the pinned commit when you don't give it a checkout, and it doesn't
vendor upstream code. PyYAML is the one Python dependency, and only for
`tests/test_apis.py`.

```sh
CC=/nonexistent/cc "$ALIEN_DIR/build/alien-run" \
  --lib-dir "$ALIEN_DIR/lib" --lib-dir src \
  examples/markdown_pilot/run_pilot.aln \
  --out /tmp/markdown-pilot-out \
  --alien-dir "$ALIEN_DIR"
```

Pass `--markdown-dir` to use a checkout you already have. The run prints the static scan,
builds `markdown_kernels` (31,688 B object, 119,432 B `.abi3.so`), checks parity against
the original functions, runs the upstream suite at stage 7, prints the
NormalizeWhitespace number on its own, and writes stages 0 to 7, crossing
counts, and replayed node timings into `bench.json` beside `scan.json`.
