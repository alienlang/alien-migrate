# Pilot Report: Wave 0 and Wave 1 of Python-Markdown

I took a real public Python repository through the static waves using only the generated
ABI, and the honest result is that it got slightly slower. Python-Markdown ended up 1.5%
slower end to end, because the nodes the current ABI can express aren't where the
converter spends its time. That finding is the point of this pilot, since it says which
ABI work would change the answer and which wouldn't.

## At a Glance

The pilot migrated 26 of the 230 Wave-0 and Wave-1 nodes, kept the public API unchanged,
and passed the unmodified upstream suite. Most of what's left needs a host object or a
receiver, but the computation worth having sits behind `list[str]` and a second return
value.

- **End to end, upstream's own documentation:** the full migration ran at 0.98x on the
  core converter (134.7 ms to 136.8 ms) and 0.99x with ten extensions (197.6 ms to
  200.5 ms), over 68 files and 312,396 characters. Every stage produced output identical
  to upstream.
- **Seam collapse:** `is_blocked` reached 1.56x once it absorbed `rule_of_3`, up from
  1.45x with the boundary still between them. A delimiter-heavy document couldn't see
  that gain, though, and it ran at 0.97x overall.
- **Coverage:** 6 of 62 Wave-0 nodes and 20 of 168 Wave-1 nodes moved. Four more nodes
  were expressible and I abandoned them anyway, while 12 stubs hold no computation and
  don't count either way.
- **Correctness:** 1,238 upstream tests passed and 52 skipped, out of 1,290 total, the
  same as upstream, and 108,046 direct comparisons against the original functions matched.
- **The useful gaps:** `list[str]` blocked 10 nodes and 243 upstream lines, and a single
  return value blocked another 10. Those two groups hold real text transforms, which is
  more than I can say for the 78 nodes that need a host object.
- **One of those nodes now runs:** `NormalizeWhitespace.run` migrated through the new
  `str-list` ABI at **1.10x** end to end through Python. The whole converter still
  isn't faster, which the next section doesn't try to soften.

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
  surrogates, non-string arguments and out-of-range integers. The generated wrapper
  accepts subclasses and raises on surrogates, so without those guards the migration
  would have changed behavior quietly.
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
builds `markdown_kernels` (17,840 B object, 63,672 B `.abi3.so`), checks parity against
the original functions, runs the upstream suite at stage 4, prints the
NormalizeWhitespace number on its own, and writes
`scan.json` and `bench.json` into the output directory.
