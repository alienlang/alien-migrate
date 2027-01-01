# Computation-Dominated Pilot Selection Evidence

No candidate passed every hard gate in
[the criteria committed before any candidate was fetched](compute-pilot-selection-criteria.md).
I widened the shortlist once, exactly as that file allowed, and the widened
list didn't contain a clean pass either. The pick at the end is therefore
conditional rather than clean, and this file says which gate it missed instead
of quietly moving the gate.

## At a Glance

The first shortlist failed for instructive reasons rather than marginal ones.
Three libraries that still advertise a pure-Python core now ship a compiled
one, two keep their computation behind mutable objects, and the best
algorithm in the list has a test suite that won't import on a current
interpreter.

- **Conditional pick:** `diff-match-patch-python/diff-match-patch` at
  `04718dbabea66c3cc156684656f6651160cb148d`. Its `diff_main` closure puts
  100% of loop-bearing lines behind strings and diff records, its 28
  standard-library tests pass untouched, and upstream ships the speed-test
  texts and harness. It scored 83 of 100, well ahead of the next candidate.
- **The gate it missed:** at selection time the scanner resolved 88.9% of
  imports against a 90% floor, because it couldn't resolve the implicit
  module attribute in `from .diff_match_patch import __doc__`. That's one
  import in nine and a scanner gap rather than hidden dispatch. The scanner
  has since learned module data and resolves all nine, but the floor was
  written before the scan and nobody rescored any candidate, so the pick
  stays conditional and a reader who wants a clean pass should still read
  the selection's answer as "none".
- **Two blockers inside the seam mattered more than the import.** The Myers
  loop reads the wall clock to enforce a deadline, and semantic cleanup asks
  Unicode whether boundary characters are alphanumeric or whitespace.
  Substrings and records alone wouldn't have moved those nodes. The pilot
  settled both for its own code, and the update below says how.
- **The widening is part of the result.** I added five repositories once, in
  the same shapes and under the same gates, after the original seven produced
  no good candidate. There wasn't a second widening.

## What Integration Changed, and What It Didn't

This section was written when the selection met the finished data ABI and
the host-version CI described in [docs/abi.md](abi.md) and
[docs/migration-ledger.md](migration-ledger.md). The criteria file hasn't
changed, and neither have the gates, labels, or scores below. "Expressible
now" still means the v0.7.0 ABI at selection time, while "pending" still
means the substring or record shapes the criteria allowed before anyone knew
which ones would ship. Rescoring twelve repositories after seeing the ABI
would defeat the reason for committing criteria first, so this section does
the narrower job of checking the pick against the code that exists. The tuple
gap integration found first is now closed in that code, and the account below
says what closing it did and didn't change.

Some of the contract landed exactly as the selection needed it. A `substr`
parameter takes the parent string with a start and an end in Python
codepoints, and it doesn't clamp, doesn't accept negative indices, and
refuses a lone surrogate inside the range instead of replacing it. Flat
records and tuples, lists of either, bytes fields, optionals around one
stated type, and a tape for a match the host already ran are all in the tree.
The fingerprint is v6, because bytes fields changed the tape, and a v5 receipt
reads as stale rather than as a mysterious mismatch.

The diff record is where names stopped being enough, and it no longer is:

- **Upstream diffs are tuples, and the manifest can now say so.** A declared
  `(tuple-list Diff (op i64) (text str))` accepts the list of
  `(-1, "text")` tuples upstream already has, and the generated wrapper hands
  back a new list of plain tuples, with `list[tuple[int, str]]` in the stub.
  Nobody converts containers in a shim, so the pilot still measures the
  generated boundary the criteria asked it to test. The kernel doesn't care
  which form the manifest declared, either: a tuple and its dict twin write
  the same fields in the same order, and the tests compare those tapes byte
  for byte on Python, Node, and Wasm. JavaScript takes the obvious array form,
  since Node and Wasm already shared the generated data code that walks the tape.
- **The list a real diff produces fits, and it isn't cheap by itself.** The
  frozen speed-test pair diffs into 2,187 tuples holding 16,278 characters,
  with 589 in the longest text, so the tests round-trip a synthetic list at
  that count rather than at a rounder one. A trivial echo of a similar
  2,187-tuple list took 2.1 ms through Python against 0.043 ms for a host
  copy, which is the same lesson tokens taught. Expressibility came back,
  and the pilot still needed real work per coarse crossing before the
  boundary paid for itself. Its trivial record readers later confirmed that
  at about 0.19x.
- **Identity and in-place mutation didn't come back with it.** The ABI returns
  a new list, while several cleanup passes mutate the list they were handed
  and callers may keep a reference to that exact list. A shim has to decide
  whether assigning the result back, or splicing it into the original list,
  preserves upstream behavior at each seam it claims. That decision is
  visible work in the pilot, though, not a container walk that encodes the
  diffs by hand.
- **The other named shapes mostly stay blocked.** A record or tuple still
  can't hold a list, so `diff_linesToChars` can't return its two encoded
  strings beside the line list, and a patch still can't nest its diffs,
  although its optional starts and lengths would be expressible on their own.
  I checked that one against the tape rather than assuming it. A record-list
  field would be cheap to wire up because the generator already recurses over schemas,
  but upstream's line list is a `list[str]` and its patch is a `patch_obj`
  with attributes, so that field would carry neither shape as it stands.
  Bytes fields did fall out of the tape cheaply, as one length-prefixed field,
  and the criteria had allowed them in a pending record anyway. Data types
  still need `(mode alien-s)` and can't combine with `custom-als`. The match
  tape doesn't rescue the internal blank-line regexes either, because the host
  has to run the pattern first and `verify` refuses a match export, so using
  one would keep the loop in Python.

Integration by itself didn't settle the two blockers this file already named, and
the tuple work didn't touch them either. There's still no clock a kernel can
check and no Unicode database in the boundary. The pilot settled both for its own
code instead, and the outcome below says how. The scanner couldn't resolve
the implicit `__doc__` import when this check ran, either; the dated note
next records when that changed, and the import floor was missed at selection
time regardless. The
host-version matrix is configured for Python 3.11 through 3.14, and its data
slice now calls tuples and bytes directly, but it hasn't run live yet and it
doesn't run upstream test suites in any case. Every candidate suite here ran
on CPython 3.14 alone, so a pilot shouldn't claim diff-match-patch on 3.11
from either file.

Note, 2026-12-31: after the selection and the integration check above, the
scanner learned to resolve the module data Python itself provides, including
the `__doc__` shape this file names, under the contract in
[docs/support.md](support.md). The paragraph above was true when it was
written. That note doesn't rewrite the selection, because the criteria, gates,
labels, scores, and conditional pick all belong to the selection as it ran,
and nobody rescored any candidate after the scanner changed. The import
floor was still missed at selection time.

The pilot has since run, on the native Python data codec, and the hypothesis this
selection couldn't prove statically held up where it was supposed to. The full
account is in [the pilot report](pilot-diff-match-patch.md), so this section only
carries the parts that bear on the selection.

- **Computation really did dominate, and only the collapse showed it.** Upstream's
  speed test stayed at about 1.00x through the leaves and through cleanup, half
  match, and Bitap, since Python still owned the Myers loop in both stages. Moving
  the whole recursion cycle behind two strings and a tuple list ran it 23.22x to
  23.49x faster across three runs, with exact output, and exact line mode ran
  21.57x to 21.69x faster. Static loop lines pointed at the right component here,
  although they still didn't prove a runtime share in general.
- **The default timeout isn't a speedup, and the report doesn't call it one.**
  Upstream spent its full second on the same texts and returned 4 diffs without line
  mode, or a count that moved between runs on the plain default call. The migrated
  seam finished the diff in 280 to 285 ms and 114 to 115 ms. Finite deadlines run
  natively through a work budget the host calibrates, since a certified kernel still
  has no clock, while expired and infinite deadlines stay exact.
- **Unicode came from the running interpreter.** The shim passes classes for the
  distinct non-ASCII characters in a call, so semantic cleanup moved without a table
  that could drift from the interpreter running it. Line mode also kept line numbers
  as integers, and a 60,000-line document matched upstream exactly even though its
  intermediate strings contain lone surrogates.
- **The tuple boundary got cheaper, and trivial record work still loses.** The native
  codec brought a similar 2,187-tuple echo from 2.1 ms to 0.41 ms, semantic and
  efficiency cleanup won at 2.31x to 2.34x and 1.73x, and cleanup merge and the tuple
  readers still ran at about 0.19x on an already-merged diff. Real work per coarse
  crossing is still the requirement this section named; the codec lowered how much
  work that takes rather than removing the question.
- **The conditional pick stays conditional.** All 28 upstream tests passed at every
  stage and the ledger planned the repository cleanly, but it can't accept instance
  methods, and patch objects stayed in Python. The scanner's later `__doc__`
  fix, noted above, doesn't change the selection either: the preregistered
  import floor was missed when the pick was made. A good pilot result doesn't
  rewrite a gate the criteria fixed before anybody saw it.

## How the Evidence Was Collected

Every repository was scanned with `alien-migrate scan --target python
--static` over the package its packaging metadata declares, with tests,
documentation, examples, benchmarks, and configuration excluded by named
patterns. No profiler, profiled scan, or candidate timing played any part.
Loop-bearing lines are a static size proxy, and they don't prove a runtime
share, so "computation dominates" stays a hypothesis for the pilot to test
end to end.

I classified loop-bearing nodes by hand under the definitions in the
criteria, once for `call_wave` 0 through 2 and once for the confirmed
closure of each public seam. The scanner undercounts two diff nodes there,
since `diff_linesToChars` and `diff_halfMatch` keep their loops in nested
closures and arrive with `has_loop` false. That bias runs against the pick
rather than for it, so I didn't correct the numbers by hand.

Test suites ran unmodified on CPython 3.14 under Linux x86-64, without
network access and without building anything. This environment doesn't
preinstall pytest, so I supplied pure-Python pytest 9.2.0 with iniconfig
2.3.1, packaging 26.4, pluggy 1.7.0, and Pygments 2.21.1, plus Hypothesis
6.152.1 with attrs 26.2.0 and sortedcontainers 2.4.0 where a suite asked
for it, pypng 0.20220715.0 for segno's tests, and webencodings 0.6.1 for
tinycss2. Commands below write that directory as `<pylibs>`. Hpack also
needed the distribution metadata an installer would normally write, since
its fallback for an uninstalled checkout raises inside its own exception
handler.

Scores use the anchors in the criteria, and gates always come first. A
candidate that fails a gate keeps its score for comparison, because deleting
the number would make the rejection harder to check.

## The Original Shortlist

### google/diff-match-patch

- **Pin, license, and scan:** `62f2e689f498f9c92dbc588c58750addec9b1654`,
  Apache-2.0, archived upstream. The Python 3 port has 2 files, 36 nodes,
  1,811 node lines, and 11 pure leaves. Imports resolved at 100% (2 in-repo
  and 4 external of 6), while calls resolved at 85.0% (57 internal, 282
  external, and 60 unresolved of 399) across 46 internal edges and 20
  unresolved-call nodes. Grades are A10, B20, and C6, `call_wave` holds
  19, 7, 3, 5, and 2 nodes, and all 62 diagnostics are unresolved calls.
- **Early waves and seam:** Early loops put 70.9% of 1,104 lines behind
  strings and records, split by boundary into 201 expressible now, 457
  pending, and 446 blocked. The `diff_main` closure is stronger, with all
  574 loop lines behind strings or diff records and four of its nodes in the
  first ten loop-bearing nodes by size. Its 22 seam diagnostics name string
  and list methods such as `longtext.find` and `diffs.append`, not hidden
  in-repository dispatch.
- **Bulk C:** The algorithm is Python, from the Myers bisect through line
  mode and semantic cleanup. CPython C helps at the edges through
  `str.find`, substring equality in the common-prefix binary search, and two
  blank-line regexes, and none of those calls performs the diff.
- **Tests and workload:** `cd python3/tests && python3 -m unittest
  diff_match_patch_test` failed during collection because the suite imports
  `imp`, which current Python removed. The workload itself is exactly what
  the criteria asked for, since `speedtest.py` diffs upstream's 12,979-byte
  and 11,918-byte texts with the timeout disabled.
- **Gates and score:** The tests gate fails, while the wall clock in
  `diff_bisect` and Unicode questions in semantic cleanup limit what a
  migration could move. Score: 74, split as boundary 25, computation 17,
  static 18, tests and workload 8, and size and upkeep 6.

### python-hyper/hpack

- **Pin, license, and scan:** `5ecef77e7980b6a40e29813b87b261654fc19089`,
  MIT. The package has 8 files, 37 nodes, exactly 800 node lines, and 6 pure
  leaves, beside a 4,741-line Huffman table that isn't algorithmic surface.
  Imports resolved at 97.7% (24 in-repo, 19 external, and 1 unresolved of
  44), and calls resolved at 78.8% (44 internal, 79 external, and 33
  unresolved of 156) across 38 internal edges. Grades are A4, B29, C3, and
  D1, `call_wave` holds 18, 12, 5, and 2 nodes, and 50 diagnostics include
  45 unresolved calls, three duplicate definitions, and the generated
  `_version` import.
- **Early waves and seam:** Early loops put 68.3% of 249 lines behind bytes,
  and the Huffman and integer codecs are expressible now. `Decoder.decode`
  looks worse because only 53.7% of its 177 loop lines sit behind buffers,
  while the rest owns a mutable header table. The seam diagnostics make the
  problem concrete through `self.header_table.get_by_index` and
  `self.header_table.add`, which are in-repository calls the scanner can't
  confirm through the receiver.
- **Bulk C:** Huffman coding and HPACK integers are Python loops over bytes.
  Logging and UTF-8 decoding of finished headers are the notable host calls,
  and neither one does the codec's work.
- **Tests and workload:** `PYTHONPATH=src:<metadata>:<pylibs> python3 -m
  pytest -q -p no:cacheprovider` passed 508 tests. Upstream's integer
  benchmarks cover a toy kernel, though its 382 HPACK story files would make
  a real corpus if the state problem weren't there.
- **Gates and score:** The seam fails the 60% buffer floor, and a dynamic
  table that persists between blocks isn't scalar configuration a shim may
  extract. Score: 69, split as boundary 16, computation 17, static 14, tests
  and workload 15, and size and upkeep 7.

### heuer/segno

- **Pin, license, and scan:** `b11dc2913c22b22b3bc0a6efaa989904c44977bf`,
  BSD three-clause. The package has 7 files, 145 nodes, 4,768 node lines,
  and 31 pure leaves. Imports resolved at 100% (18 in-repo and 60 external
  of 78), while calls resolved at 68.6% (198 internal, 567 external, and 350
  unresolved of 1,115) across 196 internal edges. Grades are A14, B126, and
  D5, `call_wave` runs from 71 nodes at wave 0 to 8 at wave 7, and 346 of
  347 diagnostics are unresolved calls.
- **Early waves and seam:** Early loops put 72.5% of 1,154 lines behind
  buffers, which sounds promising until the boundary arrives. Most of that
  work mutates a tuple of bytearray rows, so 972 early loop lines are blocked
  and only 182 are expressible now. The `make_qr` closure puts 61.9% of 792
  loop lines behind buffers, with four nodes in the first ten, but it returns
  a `QRCode` object holding the nested matrix and a `Segments` object.
- **Bulk C:** Core encoding is Python, including Galois arithmetic, codeword
  placement, and mask scoring. It asks codecs to encode the payload and a
  regex whether the payload is alphanumeric, while `zlib` only appears in
  PNG and PDF writers outside the encoding seam.
- **Tests and workload:** `PYTHONPATH=.:<pylibs> python3 -m pytest -q -p
  no:cacheprovider` passed 1,575 tests, skipped 10 that need a barcode
  reader, and failed one plugin test because the optional artistic plugin
  and its compiled imaging stack aren't here. The benchmark repeats one
  14-character payload at forced versions, so it isn't a representative
  corpus even though 39 reference matrices cover correctness well.
- **Gates and score:** A nested matrix and segment objects block the public
  seam, and the untouched suite doesn't pass here. Score: 60, split as
  boundary 15, computation 17, static 11, tests and workload 7, and size and
  upkeep 10.

### jawah/charset_normalizer

- **Pin, license, and scan:** `0b45fe26ec06006533c4b038fe239a01957e9d71`,
  MIT, with sample data under CC-BY-SA or public-domain terms. The package
  has 12 files, 136 nodes, 3,192 node lines, and 72 pure leaves. Imports
  resolved at 100% (114 in-repo and 60 external of 174), and calls resolved
  at 69.4% (96 internal, 283 external, and 167 unresolved of 546) across 96
  internal edges. Grades are A19, B113, and D4, `call_wave` runs from 89
  nodes at wave 0 to 1 at wave 10, and diagnostics hold 208 unresolved calls
  plus three dynamic constructs.
- **Early waves and seam:** Early loops put 78.3% of 411 lines behind strings
  and buffers. The `from_bytes` closure falls to 44.4% of 1,521 loop lines,
  though, because a single 745-line orchestration function builds match
  objects around the detectors. Nine seam nodes appear in the first ten
  loop-bearing nodes, so static analysis finds the work easily enough.
- **Bulk C:** This is where the candidate ends. The release workflow builds
  native wheels with Cython for `md` and `cd`, which are the mess and
  coherence detectors at the center of the library, and an ordinary install
  prefers those wheels over the universal one. The Python source also leans
  on codecs and `unicodedata`, but the compiled detectors already settle it.
- **Tests and workload:** `PYTHONPATH=src:<pylibs> python3 -m pytest -q -p
  no:cacheprovider tests/` passed 703 tests and 16 subtests against the
  uncompiled checkout. Eighteen sample files exercise real languages,
  although there are too few of them for the corpus floor on their own.
- **Gates and score:** Comparing a migration against the pure fallback would
  measure code most users don't run, and the seam share and corpus also miss
  their floors. Score: 54, split as boundary 15, computation 4, static 13,
  tests and workload 13, and size and upkeep 9.

### drj11/pypng

- **Pin, license, and scan:** `c59773786453f713889c9d7f8923c7921c5dfd80`,
  MIT. The shipped module has 69 nodes, 2,006 node lines, and 27 pure
  leaves. Imports resolved at 100% (13 external), and calls resolved at
  88.8% (79 internal, 319 external, and 50 unresolved of 448) across 67
  internal edges. Grades are A17, B40, and D12, `call_wave` holds 37, 13, 6,
  4, 2, 3, 2, and 2 nodes, and 52 diagnostics include four dynamic
  constructs.
- **Early waves and seam:** Early loops put only 41.7% of 908 lines behind
  buffers because a 264-line writer constructor and a 176-line array
  adapter dominate them. The `Reader.read` closure reaches 64.4% of 289
  loop lines, and the four filter reconstructions are clean mutable-byte
  kernels. The public result is still a generator of nested rows beside an
  info dict, while chunk processing dispatches through `getattr`.
- **Bulk C:** Filtering and unpacking are Python, but `zlib` decompresses
  every image and computes its checksums. Compression isn't incidental to a
  PNG library, and static evidence can't say how much of a real read remains
  after it.
- **Tests and workload:** `PYTHONPATH=code:<pylibs> python3 -m pytest -q -p
  no:cacheprovider` passed 96 tests and skipped 7. The embedded PNG suite
  and 41 script fixtures cover formats well, although the images are mostly
  tiny conformance cases rather than a timing corpus.
- **Gates and score:** Bulk C, generators, nested rows, a dict, and dynamic
  chunk dispatch all block the headline seam. Score: 58, split as boundary
  13, computation 9, static 15, tests and workload 14, and size and upkeep 7.

### miurahr/py7zr

- **Pin, license, and scan:** `a00cc37114fecbec5b9e1f5269e50922885f8057`,
  LGPL-2.1-or-later. The package has 13 files, 423 nodes, 4,795 node lines,
  and 139 pure leaves. Imports resolved at 99.2% (116 in-repo, 131 external,
  and 2 unresolved of 249), while calls resolved at 65.6% (553 internal, 668
  external, and 640 unresolved of 1,861) across 408 internal edges. Grades
  are A19, B387, C3, and D14, `call_wave` runs from 235 nodes at wave 0 to 1
  at wave 11, and 702 diagnostics include 680 unresolved calls.
- **Early waves and seam:** Early loops put 13.3% of 848 lines behind buffers,
  with file and archive objects taking the rest. The confirmed
  `extractall` closure contains no buffer loop at all, since the worker that
  does the extraction hides behind unresolved receiver calls. Only one seam
  node reaches the first ten loop-bearing nodes.
- **Bulk C:** LZMA, zlib, bzip2, Brotli, Zstandard, PPMd, Deflate64, BCJ
  filters, and AES all come from compiled libraries. The Python code reads
  headers and orchestrates files around them.
- **Tests and workload:** `PYTHONPATH=.:<pylibs> python3 -m pytest -q -p
  no:cacheprovider` stopped during collection on missing runtime
  dependencies, before it could reach the compiled ones. Seventy-two archive
  fixtures would have been a good corpus for a different kind of pilot.
- **Gates and score:** License, compiled core, boundary, static surface, and
  tests all fail. Score: 21, split as boundary 3, computation 1, static 5,
  tests and workload 7, and size and upkeep 5.

### scott-griffiths/bitstring

- **Pin, license, and scan:** `5cd3de9901fc60a109ab20959af2c7e00153158c`,
  MIT. The package has 13 files, 561 nodes, 4,904 node lines, and 102 pure
  leaves. Imports resolved at 100% (55 in-repo and 89 external of 144), and
  calls resolved at 72.3% (436 internal, 920 external, and 520 unresolved of
  1,876) across 465 internal edges. Grades are A42, B503, C6, and D10,
  `call_wave` runs from 285 nodes at wave 0 to 10 at wave 11, and 571
  diagnostics include 556 unresolved calls.
- **Early waves and seam:** Early loops put 25.7% of 354 lines behind strings,
  mostly format-string parsing. The `pack` closure reaches 34.1% of 267 loop
  lines, while dtype registries, generic values, and bit-store objects own
  the rest.
- **Bulk C:** Version 5 made the decision easy by moving the core into the
  required `tibs` Rust library. The package says so in its own initializer,
  and the bit store delegates bulk packing and unpacking there.
- **Tests and workload:** `PYTHONPATH=.:<pylibs> python3 -m pytest -q -p
  no:cacheprovider tests/` produced 14 collection errors because `tibs`
  isn't here. Upstream's version-neutral benchmark is thoughtful, with
  checksums on every workload, but it times the Rust core.
- **Gates and score:** A required compiled core and a generic object boundary
  end this one. Score: 37, split as boundary 9, computation 1, static 10,
  tests and workload 8, and size and upkeep 9.

## The One Widening

Seven repositories produced no good candidate, so I used the single widening
the criteria allowed. I chose five more in the same shapes: the maintained
Python distribution of diff-match-patch, a string-distance library, a
stemmer, an IDNA codec, and a CSS tokenizer. Including a maintained fork of
a failed candidate deserves a plain explanation. The original failed because
its archived test harness won't import, while the fork is the package Python
users actually install, with its own packaging, fixes, and tests. It still
had to pass the same gates, and it didn't.

### diff-match-patch-python/diff-match-patch

- **Pin, license, and scan:** `04718dbabea66c3cc156684656f6651160cb148d`,
  Apache-2.0. The package has 3 files, 36 nodes, 1,927 node lines, and 11
  pure leaves. Imports resolved at 88.9% (4 in-repo, 4 external, and 1
  unresolved of 9), while calls resolved at 84.2% (57 internal, 283 external,
  and 64 unresolved of 404) across 46 internal edges. Grades are A10, B20,
  and C6, `call_wave` holds 19, 7, 3, 5, and 2 nodes, and 67 diagnostics
  hold 66 unresolved calls beside the one unresolved import.
- **Early waves and seam:** Early loops put 71.8% of 1,186 lines behind
  strings and records. The `diff_main` closure puts all 626 loop lines there,
  split into 98 expressible now, 311 pending on substrings or records, and
  217 blocked by the clock or Unicode. Four seam nodes lead the loop-bearing
  ranking, and every seam diagnostic names a string or list method rather
  than an in-repository callee.
- **Bulk C:** The Myers algorithm, line mode, cleanup passes, Bitap matching,
  and patch construction are Python loops. Substring search and equality come
  from CPython, as do two blank-line regexes and percent quoting in patch
  and delta code, so a kernel has to beat honest C helpers rather than a
  strawman.
- **Tests and workload:** `PYTHONPATH=. python3 -m unittest
  diff_match_patch.tests` passed all 28 tests with no dependency beyond the
  standard library. The speed test kept upstream's two real texts, disabled
  the timeout, warmed up on the reverse diff, and then ran
  `diff_main(text1, text2, False)`.
- **Gates and score:** The import floor fails on `__doc__`. The other gates
  pass for the public seam, although the clock and Unicode blockers inside it
  limit the pilot's supported scope. Score: 83, split as boundary 25,
  computation 17, static 17, tests and workload 16, and size and upkeep 8.

### orsinium/textdistance

- **Pin, license, and scan:** `d6a68d61088a40eef5c88191ccf79323dbf34850`,
  MIT. The package has 14 files, 173 nodes, 1,698 node lines, and 69 pure
  leaves. Imports resolved at 100% (30 in-repo and 75 external of 105), and
  calls resolved at 85.3% (142 internal, 422 external, and 97 unresolved of
  661) across 134 internal edges. Grades are A11, B153, C1, and D8,
  `call_wave` holds 104, 35, 12, 19, 2, and 1 nodes, and 98 diagnostics
  include seven dynamic constructs.
- **Early waves and seam:** Early loops put 67.4% of 534 lines behind strings,
  because the library really is a shelf of string algorithms. That's also
  the trouble. A canonical `Levenshtein` seam closes over 61 loop lines, puts
  59.0% of them behind strings, and contributes nothing to the first ten
  loop-bearing nodes, since unrelated algorithms fill the ranking.
- **Bulk C:** Default calls first look for a faster external library through
  dynamic dispatch, and the documentation recommends extras for maximum
  speed. RapidFuzz, jellyfish, Levenshtein, NumPy, zlib, bzip2, and LZMA all
  have routes into particular algorithms.
- **Tests and workload:** `PYTHONPATH=.:<pylibs> python3 -m pytest -q -p
  no:cacheprovider tests/` passed 372 tests and failed 58 external-library
  comparisons. The benchmark repeats three short pairs to rank external
  libraries, which isn't an end-to-end workload for the library.
- **Gates and score:** Optional compiled speedups, hidden dispatch in the
  seam, failing tests, and a collection with no representative public
  operation all fail the spirit and several letters of the criteria. Score:
  45, split as boundary 19, computation 7, static 7, tests and workload 5,
  and size and upkeep 7.

### snowballstem/snowball

- **Pin, license, and scan:** `3cc18577c85ae6aedc5e7d2d5671974aaba5dc61`,
  BSD three-clause. The Python directory in the repository contains only the
  base stemmer and the `Among` helper, for 2 files, 25 nodes, 266 node lines,
  and 15 pure leaves. There are no imports to resolve, calls resolved at
  86.5% (7 internal, 25 external, and 5 unresolved of 37), and grades are
  A5 and B20 across `call_wave` 0 through 2.
- **Early waves and seam:** All six loop-bearing nodes mutate the stemmer's
  current string and cursors, so strings and records get 0% of early loop
  lines under the boundary definitions. The confirmed `stemWords` closure
  has no loop at all, because `_stem` doesn't exist until the Snowball
  compiler generates a language.
- **Bulk C:** The algorithms users install are generated Python, but they
  aren't in this repository as Python source. Building the Snowball compiler
  to create them would make the pilot about generated code and a build
  pipeline, not about migrating a repository as it stands.
- **Tests and workload:** `PYTHONPATH=python python3 python/testapp.py
  english testing` failed because the package has no `stemmer` attribute
  before generation. Language vocabularies exist elsewhere in the project,
  but there's no runnable Python library here to time them against.
- **Gates and score:** Size, boundary, static surface, tests, and workload
  all fail. Score: 9, split as boundary 0, computation 0, static 7, tests
  and workload 0, and size and upkeep 2.

### kjd/idna

- **Pin, license, and scan:** `22b23c306ebd7c436d2621964ee9c78ac358092c`,
  BSD three-clause. The package has 10 files, 54 nodes, 1,129 node lines,
  and 12 pure leaves, beside 19,050 lines of Unicode and UTS #46 tables.
  Imports resolved at 98.6% (46 in-repo, 23 external, and 1 unresolved of
  70), and calls resolved at 84.0% (143 internal, 140 external, and 54
  unresolved of 337) across 82 internal edges. Grades are A8, B44, and D2,
  `call_wave` runs from 23 nodes at wave 0 to 1 at wave 10, and 55
  diagnostics include 53 unresolved calls.
- **Early waves and seam:** This was the closest rival on shape alone. Early
  loops put 95.3% of 253 lines behind strings, the `encode` closure puts all
  471 loop lines there, and six seam nodes appear in the first ten. Every one
  of those seam loops is still blocked, though, because validation needs the
  Unicode database or raises an `IDNAError` carrying a code, text, codepoint,
  and position.
- **Bulk C:** `unicodedata` supplies normalization, bidirectional classes,
  categories, and combining classes, while regexes split labels and check
  STD3 rules. Punycode itself comes from the standard library's Python codec
  rather than from this repository, so migrating the seam would require
  writing code upstream doesn't contain.
- **Tests and workload:** `PYTHONPATH=.:<pylibs> python3 -m pytest -q -p
  no:cacheprovider tests/` passed 6,482 tests and 69 subtests, with one
  skip. The generated UTS #46 cases are a genuine conformance corpus, but a
  domain can't exceed 253 octets, so the pilot would cross the boundary once
  per tiny name and mostly measure that crossing.
- **Gates and score:** Rich errors and Unicode database questions block the
  seam, and the computation doesn't need records in any natural way. Score:
  71, split as boundary 20, computation 10, static 17, tests and workload
  16, and size and upkeep 8.

### Kozea/tinycss2

- **Pin, license, and scan:** `2cab2705158e2b9131e0e8537b8c62b4fb5619f5`,
  BSD three-clause, with CC0 parsing tests. The package has 10 files, 116
  nodes, 2,018 node lines, and 23 pure leaves. Imports resolved at 100% (47
  in-repo and 18 external of 65), and calls resolved at 74.7% (236 internal,
  172 external, and 138 unresolved of 546) across 168 internal edges. Grades
  are A8, B105, C2, and D1, `call_wave` holds 41, 43, 12, 4, 3, 8, 3, and 2
  nodes, and 136 of 137 diagnostics are unresolved calls.
- **Early waves and seam:** Early loops put 51.2% of 330 lines behind strings,
  and the four consume helpers are exactly the substring-and-position shapes
  a new ABI should help. The `parse_stylesheet` closure then falls to 36.5%
  of 463 loop lines, because the tokenizer and parser build nested token,
  block, declaration, and rule objects.
- **Bulk C:** Tokenizing is a Python character loop with string searches and a
  number regex helping at the edges. Serialization takes a write callback,
  which puts another host boundary through the middle of the round trip.
- **Tests and workload:** `PYTHONPATH=.:<pylibs> python3 -m pytest -q -p
  no:cacheprovider` passed all 17,120 tests. The CSS Syntax conformance
  corpus is excellent for correctness, although its cases are small inputs
  sorted by parser function rather than stylesheets a user would load.
- **Gates and score:** The object tree blocks the public seam and misses the
  seam-share floor by a wide margin. Score: 69, split as boundary 13,
  computation 16, static 13, tests and workload 17, and size and upkeep 10.

## The Conditional Pick and Its Pilot Contract

I picked `diff-match-patch-python/diff-match-patch` for the pilot, on
conditions that had to be settled before anyone wrote a kernel. The release
says plainly that its import gate wasn't met at selection time, even though
the scanner has since learned implicit module attributes such as `__doc__`.
The pilot also needed a written answer for the wall clock and for Unicode
boundary classes, because substrings and records don't answer either
question. Integration briefly added a third condition the selection couldn't
have known, since upstream diffs are tuples and records were dicts. The
tuple form joined the ABI, the host now calibrates a work budget for finite
deadlines, and the running interpreter supplies the Unicode classes. The
contract below stays as the brief the pilot worked from, with the outcome
named where it changed.

The repository earns the pick on substance rather than on a flattering
corner. Diff, fuzzy matching, and patching are three real stages, the largest
node holds only 6.3% of node lines, and the confirmed graph puts the cleanup
passes and the Myers bisect at the top without a profile. Its one upstream
speed test is a single pair of texts, which is a limitation to state in the
pilot, but upstream chose the pair and the configuration.

### Exact shapes the pilot needed

- **A diff record** is a fixed pair of an operation and a string, in a list.
  Operations are -1, 0, and 1 in valid diffs, although callers can hand the
  cleanup functions other integers and malformed records, so the guards
  belong in the contract rather than in a later bug report. Several cleanup
  functions mutate the list in place, which means list identity
  matters even when tuples get replaced. The shipped wrapper now accepts this
  shape as a tuple list and refuses wrong arity and wrong types by name. It
  doesn't constrain the operation to -1, 0, or 1, though, and it returns a
  new list, so the pilot owned the domain guards and the identity
  question at every seam.
- **Substrings carry codepoint offsets.** Common prefixes and suffixes, the
  five pieces of a half match, line-array entries, bisect split points, and
  shifted cleanup text all count Python codepoints. The shipped `substr`
  uses exactly those units and gives the kernel the range's UTF-8 beside its
  codepoint start and length, so a kernel that reports an index still owns
  counting codepoints in that range. Lone surrogates have to fall back to
  upstream because UTF-8 can't carry them.
- **`diff_linesToChars` returns three values,** two encoded strings and a
  list of line strings whose first entry is empty. Worse, the encoded strings
  use line numbers as codepoints, so a document with enough unique lines
  produces lone surrogates. The collapsed seam does keep line numbers as
  integers internally instead of pretending that string can cross the ABI.
- **Patch objects stay in the host.** A patch holds a list of diff records
  beside optional starts and lengths, and a patch list therefore nests
  records inside records, and the patch itself is an attribute object rather
  than a dict or a tuple. The criteria didn't count that as a pending record,
  and neither does the shipped ABI, since a record can't hold a list even
  though optionals and bytes fields now exist. The pilot didn't smuggle it
  through bytes.
- **Scalar configuration is genuinely scalar.** A shim may extract the
  timeout, edit cost, match threshold and distance, patch thresholds, margin,
  and maximum bits. It may not build the Bitap alphabet, walk diffs to repair
  them, or cache line hashes between calls.

### The two blockers, stated plainly

`diff_bisect` checks `time.time() > deadline` on every outer iteration, and
the default timeout is one second. Upstream's speed test disables that
timeout, so a native bisect scoped to an infinite deadline would make the
headline workload fast while ordinary default calls still ran the Python
loop. The pilot didn't choose that scope. Finite deadlines run natively
through a work budget the host calibrates, expired and infinite deadlines
stay exact, and the report publishes the default-timeout run beside the
headline without calling it a ratio. A clock capability in the generated
boundary would still be better, and this selection is the evidence for
asking.

Semantic cleanup has the quieter version of the same problem. Its boundary
score asks whether characters are alphanumeric or whitespace, and upstream
doesn't carry tables that answer those questions. The shim asks the running
interpreter about the distinct non-ASCII characters in each call instead of
leaving `diff_cleanupSemanticLossless` in Python. Generating Unicode tables
from whatever interpreter built the pilot still wouldn't do, since the
tables would drift from the interpreter that runs it.

### Starting order and frozen workload

The stages did follow `call_wave`, not taste. Common prefix, suffix,
and overlap come first with the record readers `diff_xIndex`, `diff_text1`,
`diff_text2`, and `diff_levenshtein`, followed by `diff_cleanupMerge` and
`match_bitap`, then `diff_cleanupEfficiency` and the half match. The
recursive component holding `diff_main`, `diff_compute`, `diff_lineMode`,
`diff_bisect`, and `diff_bisectSplit` moved together, with an explicit task stack and scratch bounds in the kernel.

The headline workload is frozen as upstream wrote it: `speedtest1.txt` at
12,979 bytes and `speedtest2.txt` at 11,918 bytes, `Diff_Timeout = 0.0`, one
reverse warmup, and `diff_main(text1, text2, False)` timed end to end through
Python. The pilot repeated that call for stable medians, and it didn't
choose an edit rate, a larger text, or a friendlier pair. A default-timeout
run on the same pair was a required honesty check rather than a second
headline, and the 28 untouched tests passed at every stage.

Unsupported scope belongs in the pilot documentation before the code, and
the pilot report puts it there. Finite deadlines and Unicode boundary
classes got the bounded shim answers above rather than boundary
capabilities. The remaining list starts with nested patch objects, the match alphabet as a dict,
lone-surrogate inputs and line encodings, string and list subclasses whose
identity upstream preserves, explicit deadline objects that aren't numbers,
and malformed diff records beyond the arity and type checks the wrapper now
makes. Tuple diff records themselves have left that list. [docs/abi.md](abi.md) is the contract for which shapes exist, and
this file doesn't widen it.

## What This Selection Doesn't Show

This pilot doesn't say that ordinary libraries become fast, because the
selection went looking for an algorithm behind two strings after Markdown
and marked showed the opposite shape. The native code does run with the
default timeout, through a calibrated work budget, but that run isn't a
speedup ratio, since upstream gave up where the migrated seam finished. The
shim also doesn't walk containers into a tape by hand, and the timing
includes the host boundary. A single upstream text pair can show whether a
coarse diff seam pays, and that's all it can show.

The scanner has since learned `__doc__`, and the release ran the conditional
pick rather than insisting on a clean gate pass after the fact. I still think
that was the better engineering call, since the unresolved import hid no
code and the real risks were the clock and Unicode. The distinction belongs
to the release, though, not to a selection file that quietly rewrites its
own criteria after seeing the numbers. The floor was missed at selection
time, and this selection still has no clean pick.
