# Selection Criteria for a Computation-Dominated Pilot

This file was committed before any candidate in the shortlist below was
fetched, scanned, or tested for this selection. That order is the point. The
pilot is meant to add one pure-Python repository where an algorithm, rather
than dispatch through objects, does the visible work, and a repository chosen
after seeing which numbers looked kindest wouldn't tell a reader much.

## At a Glance

Python-Markdown ran at 0.98x and marked ran at 0.50x end to end because both
libraries are chatty by nature, with tokens, trees, regexes, and registered
processors between the caller and most of the computation. Those results stay
the evidence for ordinary libraries. This selection deliberately looks for
the opposite shape, so its eventual number won't be representative and
nobody should quote it as one.

- **Hard gates come first.** A candidate with a C core, an invented
  workload, a broken upstream test suite here, or one kernel wearing a
  library's clothes is out, whatever its other merits.
- **Static evidence decides the rest.** The scan has to surface the core
  algorithm through confirmed edges, loops, and early call waves, because we
  aren't going to use a profiler to rescue a choice static analysis couldn't
  have made.
- **The boundary has to be coarse.** One crossing per complete input, or a
  small constant number of crossings, is the shape being selected for.
  Crossing once per line, header, row, or element would repeat the Markdown
  experiment in a new repository.
- **No migration happens in this lane.** The evidence file will name the
  exact substrings, records, Unicode questions, and state the pilot needs,
  so the ABI work can be checked against a written list rather than against
  an assumption.

## What Pre-Registration Does and Doesn't Prevent

I knew these libraries by name and purpose before writing this file, which is
how the shortlist exists at all. Pre-registration doesn't turn that into a
blind or random sample. What it does prevent is narrower and still worth
having: the gates, thresholds, classifications, and scoring below weren't
derived from candidate scan numbers or test results, and the evidence won't
quietly lower a gate because a favorite missed it.

The thresholds that need a reference point use evidence already in this
repository. Python-Markdown resolved 50.7% of 2,382 call sites in v0.7.0, and
its pilot needed a shim rule, a blocker log, and an upstream corpus to stay
honest. If a gate turns out to be impossible for the whole shortlist, the
honest moves are the single widening described below or no pick at all.

## The Shortlist

The list covers the shapes named for this release, which are a codec, a diff,
compression, and numeric or bit-level text processing, without stacking it
with seven variations on the same library.

- `google/diff-match-patch`, for text diff, matching, and patching.
- `python-hyper/hpack`, for the HPACK header codec and its Huffman code.
- `heuer/segno`, for QR encoding, which is Galois arithmetic and matrix
  evaluation behind a string.
- `jawah/charset_normalizer`, for encoding detection over bytes.
- `drj11/pypng`, for a pure-Python PNG reader and writer.
- `miurahr/py7zr`, for 7z compression and archives.
- `scott-griffiths/bitstring`, for bit-level construction and parsing.

Each candidate gets pinned to the commit fetched for the selection, and the
evidence reports every one of them against every gate, including the ones
that fail early. If no candidate passes all of the hard gates and reaches the
score floor below, I may widen the list once with at most five more
repositories in the same shapes. The evidence will say plainly that the
widening happened and will apply exactly these criteria to the new names.
One passing candidate is enough, though. Widening to shop for a better
looking winner would defeat the reason this file exists, and there won't be
a second widening.

## How Each Candidate Will Be Measured

The procedure is the same for every repository, and any departure from it
belongs in the evidence beside the candidate it affected.

1. **Scope the shipped code from packaging metadata.** The scan covers the
   package or module users install, with tests, documentation, examples,
   benchmarks, build configuration, and other languages' ports excluded by
   named patterns. Vendored code inside the shipped package stays in and gets
   named, because hiding it would flatter the scan.
2. **Run static scan only.** The evidence records files, nodes, node lines,
   import coverage, call sites split into internal, external, and unresolved,
   unique internal edges, unresolved-call nodes, grades, pure leaves, the
   `call_wave` distribution, and diagnostics by kind. Profiled scan and
   candidate timing don't play any part in this selection.
3. **Name the core seam from the public API.** The seam is the smallest
   public-facing operation that takes a complete input and returns a complete
   result, together with the closure of its confirmed in-repository callees.
   An inner kernel may be the better first migration target, but selection
   still has to show an end-to-end operation whose whole cost the reader will
   eventually see.
4. **Classify loop-bearing work by reading the source.** The scanner doesn't
   know parameter or return meanings well enough to do this, as the Markdown
   blocker log showed, so the classification below is manual and its
   definitions are fixed here.
5. **Run the upstream tests unmodified and inspect the workload.** Exact
   commands, counts, skips, supplied test-runner versions, and corpus files
   all go in the evidence, because "tests pass" without the command isn't
   reproducible.

A loop-bearing node is a node where the scanner reports `has_loop`. Its line
count is a static size proxy and nothing more. Lines don't measure runtime
share, and the evidence won't call them "hot" without saying that the claim
is really about where the algorithm lives in the source.

## How Loop-Bearing Nodes Get Classified

Each loop-bearing node gets two labels, since the substrate a function works
on and the boundary that function needs are different questions. A matrix of
bytearrays is buffer work, for example, even though the generated ABI can't
carry nested containers today.

- **Substrate: strings and buffers** covers `str`, `bytes`, `bytearray`,
  `memoryview`, flat lists of scalars or strings, numeric arrays, and
  matrices whose rows are buffers or scalars.
- **Substrate: records** covers fixed-shape tuples, named tuples, or small
  immutable values whose fields are scalars, strings, or substrings.
- **Substrate: objects and state** covers domain objects, trees, generic
  dicts and sets, callbacks, mutable shared state, and dispatch through
  data. A receiver that only holds scalar configuration doesn't make string
  work into object work, although the boundary label still has to account
  for extracting those scalars.
- **Substrate: host work** covers input and output, files, network or
  process access, reflection, and exception or logging machinery.

The boundary label is stricter, and it follows [the ABI
contract](abi.md) rather than what a determined shim could smuggle through
it.

- **Expressible now** means the v0.7.0 generated ABI carries the inputs and
  result directly. A Python shim may extract scalar fields, guard the
  domain, assign a result, or raise the exact upstream exception, which is
  the rule the Markdown pilot used.
- **Pending substring or record** means the only missing pieces are a
  contiguous substring of a named parent, or a fixed-arity record whose
  fields don't change between instances. Record fields may be scalars,
  strings, bytes, or substrings, and a list of such records counts here too.
  Variable keys, optional fields that change the shape, nested domain
  objects, and dicts don't become records by renaming them.
- **Blocked** covers everything else, including nested containers, dicts and
  sets, mutable receivers or shared state, regex and match objects,
  callbacks, generators, rich exceptions the shim can't reconstruct, and
  Unicode database questions the upstream code doesn't answer from its own
  tables.

Two shim tricks don't move a node out of the blocked column. A shim may not
walk or flatten a container to encode it into bytes, and it may not do part
of the transform itself. Either trick would measure hand-written Python
serialization while claiming to test the generated ABI. A `custom-als`
materializer is out of scope for the same reason, however useful the tomli
pilot showed one can be.

Substring indices need their unit written down for every candidate that
needs them. Python string indices count codepoints, while the current ABI
hands a kernel UTF-8 bytes, so a seam that reports codepoint offsets isn't
covered by a byte-offset substring type until somebody shows the conversion
belongs in the kernel. Lone surrogates, subclasses, and out-of-range values
also belong in the evidence, since a fallback guard is part of the real
boundary cost.

## The Hard Gates

### 1. The computation is Python, and it isn't already C

The shipped core has to be pure Python on the path users actually run. A
compiled extension that packaging installs by default, an optional speedup
the documentation tells users to install, or a pure fallback sitting behind
a C implementation all fail this gate. Comparing Alien against code nobody
runs would produce a large number about nothing.

Standard library C needs judgment rather than a ban, because nearly every
Python program calls some of it. The line is whether C performs the
transformation the library exists to perform. A compression library whose
whole input goes to `lzma` or `zlib`, a parser whose main algorithm is one
regular expression over the input, hashing through `hashlib`, or bit
arithmetic done by C big integers on the whole buffer all fail. Ancillary
calls such as sorting a short list, `bytes.decode` before a Python analysis,
or output encoding after one may pass with a scoring deduction, provided the
evidence names them and the public seam doesn't hide them.

- The seam must contain Python loops whose iteration count grows with input
  bytes, codepoints, or elements, or grows faster than that. Looping once
  per line or record while C does the work inside each iteration isn't the
  shape this pilot is for.
- The evidence must list the bulk C calls inside the seam closure, not just
  the imports at the top of the package. An unused import isn't
  contamination, and a local import inside the seam isn't innocence.
- Static analysis can't prove what share of runtime those loops take. The
  gate establishes that the algorithm is Python and inspectable, while the
  end-to-end pilot remains the test of whether computation really dominates
  in practice.

### 2. A coarse boundary exists, and most seam work sits behind it

At least one public-facing seam has to accept a complete input and return a
complete result in one crossing or a small constant number of crossings.
Per-element, per-line, per-header, and per-row crossings don't qualify, even
when each element is larger than a Markdown text node.

- At least 60% of loop-bearing lines in the seam closure must have a strings
  and buffers or records substrate, and at least 40% of loop-bearing lines in
  `call_wave` 0 through 2 must do the same. Those early waves matter because
  piecemeal migration starts there, and a library whose leaves are all object
  plumbing won't become a good pilot just because its center looks numeric.
- The seam's own boundary must be expressible now or pending only on
  substrings and records as defined above. Internal nodes may stay blocked,
  since a pilot that migrates some stages and documents the rest is still
  useful, but the headline seam can't need a type nobody has specified.
- State that persists between calls counts against the seam. A decoder table
  or an incremental buffer isn't scalar configuration, and extracting it in
  Python on every call is exactly the container walk the shim rule forbids.

### 3. Static analysis surfaces the algorithm without a profiler

The scan must resolve at least 50% of call sites and at least 90% of imports
for the shipped package. That call floor is deliberately close to
Python-Markdown's 50.7%, because the overall percentage is a sanity check
rather than the real test. The real test is the seam itself.

- Every in-repository call inside the seam closure must either be a confirmed
  edge or be explained from its diagnostic as something else, such as a
  method on a string the scanner couldn't prove. Hidden dispatch through a
  registry, a function stored in data, `getattr`, or a callback inside the
  seam fails the gate.
- When loop-bearing nodes that aren't grade D get sorted by line count, at
  least two of the first ten must belong to the seam closure. This is a crude
  ranking, and that's the point: a reader with only the scan JSON and the
  public API should be able to find the algorithm without taste or a profile.
- The evidence will also report where the seam nodes sit in `call_wave` and
  in the scanner's own actionable order. A core that's technically visible
  but buried behind unresolved unknowns should score like it.

### 4. The upstream tests run untouched here, and the workload is upstream's

The test suite has to pass unmodified at the pinned commit on CPython 3.14
under Linux x86-64, using the command upstream documents or configures.
Editing source, tests, or fixtures doesn't count, and neither does
deselecting tests that fail. Upstream's own skips are fine when the evidence
names them, unless they skip the core algorithm's coverage.

Test-runner dependencies written in pure Python may be supplied unmodified,
with versions recorded, because this environment doesn't preinstall pytest
and that accident shouldn't decide a pilot. Compiled test dependencies,
building a C extension, network access during the run, or generated metadata
beyond what an installer would normally write all need to be treated as
failures or named departures rather than quietly absorbed. A standard
library suite still scores better, since the pilot will have to reproduce
this setup in CI.

The workload gate has three levels, and only the first two pass.

- **Upstream benchmark:** upstream ships inputs and a benchmark or timing
  harness for the public operation.
- **Upstream corpus:** upstream ships specification cases, fixtures, or
  examples that were meant to represent real inputs, with at least 20
  independent eligible cases. The harness may iterate and repeat public
  calls, but it may not invent the input distribution, sizes, or mix. The
  evidence freezes which files are eligible and why any are excluded, before
  migration begins.
- **Toy inputs only:** a handful of unit-test strings or a demonstration
  example doesn't pass. Repeating a toy a million times measures the toy.

Inputs that are inherently small don't fail for being small, since a QR
payload and a header block have domain limits that a document doesn't. What
matters is who chose them. A synthetic workload with an edit rate, header
mix, or image size chosen by us could be tuned toward whichever side we
wanted, consciously or not.

### 5. License and size fit a public pilot

The library and the corpus the pilot would use both need permissive terms
such as MIT, BSD, Apache-2.0, PSF, or Zlib, read from files at the pinned
commit rather than from a badge. Copyleft isn't a judgment on a project, but
it doesn't fit a pilot that other repositories will copy. The runner won't
vendor upstream code either way.

Size has a floor and a ceiling, measured on the shipped scan rather than on
the whole repository.

- Between 800 and 9,000 node lines, at least 25 nodes, and at least eight
  loop-bearing nodes. Module-level data tables get reported separately, since
  a Huffman or language table isn't algorithmic surface.
- No single node may hold more than 25% of node lines, and the library must
  have at least three distinct algorithmic stages or public operations. A
  library so small that one kernel is the whole thing can't show piecemeal
  migration, blocker logs, or seam collapse, which are the reasons for using
  a real repository.
- The ceiling exists because one release has to finish the pilot with tests
  and a blocker log. A much larger library might be a better eventual target,
  but a half-migrated slice chosen from it would let us pick the flattering
  corner.

## Scoring the Candidates That Pass

Points summarize judgment against anchors fixed here, and they aren't
measurements in themselves. A candidate needs at least 60 of 100 points as
well as all five gates to count as a good candidate. If two candidates land
within five points, the coarser boundary with less bulk C inside its seam
wins, because those are the properties the pilot exists to test.

- **Boundary and seam, 30 points.** Twelve points scale with the strings,
  buffers, and records share of loop-bearing lines, split evenly between the
  seam closure and `call_wave` 0 through 2. Ten points cover coarseness, from
  one crossing per complete input down to a bounded but awkward sequence.
  Eight points cover ABI clarity, with full credit only when every pending
  shape can be written as an exact substring or record, including index units
  and state.
- **Computation and C contamination, 20 points.** Ten points cover how much
  of the public seam is Python loops over the input rather than orchestration
  around them. Ten more cover bulk C, where a seam with no whole-input C call
  gets full credit and ancillary decoding, sorting, or compression loses
  points in proportion to how central it is.
- **Static surfaceability, 20 points.** Eight points scale with call-site
  resolution between the 50% floor and 90%. Seven cover the seam's presence
  in the first ten loop-bearing nodes by line count and its call-wave
  placement. Five cover seam diagnostics, where unresolved string methods are
  a small deduction and unexplained in-repository calls are a large one.
- **Tests and workload, 20 points.** Ten points cover the suite, favoring the
  standard library, few skips, and direct coverage of the seam. Ten cover the
  workload, where an upstream benchmark earns full credit, a representative
  corpus earns most of it, and a corpus that only covers correctness edges
  earns less.
- **Size, license, and upkeep, 10 points.** Six points favor a library large
  enough to have stages and blockers without swallowing the release. Four
  cover clear licensing for code and corpus, plus whether the project looks
  maintained enough that a pilot against it still means something.

## What Would Make the Result Meaningless

Three failures would empty the eventual number of content, and they're worth
stating before there's a number to defend.

- **A repository whose hot loop is already C.** Beating a pure fallback, or
  migrating the Python wrapper around `lzma`, would say nothing about
  migrating computation. It would mostly measure our choice of baseline.
- **A workload we had to invent because upstream hasn't got one.** Input
  sizes and mixes decide whether a boundary pays, as the marked pilot's
  short and long strings showed. Inventing them after selection would let the
  result be tuned without a single dishonest timing.
- **A library so small that one kernel is the whole thing.** That experiment
  already exists in the SIMD codec and CSV examples, and it doesn't need a
  real repository's name on it. The pilot has to be able to show stages,
  nodes that didn't move, and an end-to-end cost that isn't just the kernel.

A few quieter failures would do similar damage. Cherry-picking a seam and
never timing the public operation, letting the shim walk containers or cache
work between calls, dropping Unicode or error behavior that upstream
provides, and timing the kernel without the host boundary would all produce
a clean-looking number for a different program. So would presenting this
deliberately computation-heavy choice as a typical library. If the selected
pilot still runs slower end to end, that number gets published ahead of its
fast kernels, as v0.7.0 did for Markdown and marked.

## What the Evidence Has to Contain

The companion evidence file will use the same headings for every candidate:
pin and license, scan and diagnostics, early-wave boundaries, the core seam
and its static ranking, bulk C, tests, workload, gates, and score. Rejected
candidates keep their numbers, because a selection that only documents the
winner can't be checked.

For the winner, the evidence also owes the pilot a starting contract. That
means the exact public seam, the first nodes in call-wave order, each pending
substring and record shape with its index units, the state a shim may and may
not extract, the frozen workload files and exclusions, and the unsupported
constructs the pilot should document before writing kernels. Nothing in that
contract should promise that the incoming ABI covers a shape until the ABI
documentation actually says so.
