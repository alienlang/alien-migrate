# The Migration Ledger

A scan tells you where to start. It doesn't survive the weeks that follow,
because the next person (or the next agent session) has no idea which nodes
are done, which proof backed them, or whether the source moved underneath
the work. The ledger is the file that carries that state, and you commit it
next to the code it describes.

## What Isn't Supported Yet

Read this part first, because several limits decide whether the ledger fits
your repo today.

- **A graph the scanner didn't finish.** Size alone is no longer a limit,
  because the ledger reads the scanner's full `nodes` array rather than its
  25-row `candidates` display view. `plan` and `status` still refuse a report
  whose `total_functions` is larger than its graph, and they call that what it
  is, a truncated static scan. They also refuse a scan that skipped a file it
  couldn't parse. Freezing either one would lose work quietly, which is worse
  than stopping.
- **Renames, moves across files, merges, and splits.** Node identity is the
  scanner's `file:qualified-name`, which is stable while a function keeps
  its name and file, and only then. Rename it or move it to another file
  and the rescan sees a removal plus an addition, so an accepted node loses
  its state and needs fresh proof. Moving within a file is fine, because
  the source hash doesn't change. There's no rename detection, no merge
  driver for two branches that both edited the ledger, and no notion of
  one node becoming two. A ledger with git conflict markers in it doesn't
  open at all, even when the parentheses happen to balance, because picking
  the first clause would guess at somebody else's merge.
- **Re-recording a kernel, or a reference that isn't the node's own file.**
  There's no way to record a new kernel for a migrated node today:
  `accept` refuses it, and `plan --force` keeps the old kernel hash because
  the source didn't change. The honest workaround is to remove the node's
  acceptance record and set it back to `pending` in review, where a person
  can see what happened, and then run `accept` with fresh receipts. A
  reference that isn't the node's own file can't back an acceptance either,
  which rules out compiled output and JSX or TypeScript that needs a build
  step. The ledger can still plan and track those nodes, and a standalone
  `verify` still works; it just can't tie compiled bytes back to the source
  they came from. Erasable TypeScript doesn't have this problem where Node
  strips types by default, which starts at 22.18 in the Node 22 line, since
  that Node loads the `.ts` file itself. Older Node can't make a `.ts` file
  its own reference.
- **State outside the recorded span.** A module constant a function reads
  isn't part of its span, so changing that constant isn't drift and
  `status` stays quiet. The same goes for anything else the scanner didn't
  put inside the span. The verify receipt does cover the whole file and
  every in-repo module that run loaded, so an acceptance gathered before
  such an edit won't be recorded after it, but a node that's already
  migrated won't warn you. Drift after acceptance is still span-shaped.
- **Proof past the repo, or past what a run loaded.** The modules a verify
  run loaded through the ordinary import system are the ones its receipt
  hashes, callee files included, and `accept` checks whichever of them live
  in the repo. Installed packages, the standard library, and native
  extensions aren't the repo's source, so they stay out. A data file the
  code reads by hand, a subprocess, code evaluated from a string, and a
  module that only an unexercised branch would have imported aren't in the
  receipt either, because that run never loaded them. JSON that CommonJS
  required does count, since Node loaded it as a module. `accept` names the
  modules it checked and says this much in the same breath, rather than
  letting a clean acceptance imply wider proof than it has.
- **Editing source while `verify` runs.** Concurrent modification during a
  proof run isn't supported. The drivers hash loaded files around the cases
  rather than hashing the exact bytes each loader compiled, so a file edited
  while a slow import is still running, or a callee that's imported lazily
  and then edited before the run ends, can put the new hash on code the cases
  ran in its earlier form. An eagerly imported file edited during the cases
  usually does refuse, because the earlier hash is the one the receipt keeps,
  but that isn't a promise to build a workflow on. Don't edit, check out,
  rebase, or regenerate source during `verify`, and rerun it if anything did.
- **Functions the driver can't reach or can't identify.** JavaScript and
  TypeScript only expose exports, so a private helper genuinely needs one
  under the name the node uses: add `export { helper };`, or
  `exports.helper = helper;` in CommonJS, and then rerun `verify`. The error
  says exactly that. Python modules expose private names and classes, so
  neither needs an alias there. An instance method isn't reachable as
  `K.method` in either language, since the boundary can't carry its receiver,
  and the packet asks you to extract the fields it reads in a host adapter.
  A Python lambda, a `functools.partial`, a nested function with no wrapped
  original, and a bound, native, or evaluated JavaScript function have no
  definition site the driver can record. Neither does any JavaScript function
  when Node's inspector wouldn't open. A standalone `verify` still runs all
  of them; `accept` won't guess which definition they were. Definition sites
  also stop at line granularity, because that's what a node's span knows.
  Definitions the scanner lists that share a line refuse as ambiguous, but a
  same-line definition it doesn't list as a node can't trigger that refusal. A JavaScript function returned
  from inside a node's span and exported under that node's name can still look
  like the node itself.
- **Host versions past the probe, TypeScript acceptance on older Node, and
  old hosts before live CI has run.** The proof path leans on host internals,
  so the workflow configures a bounded version probe
  (`tests/test_host_versions.aln`) rather than trusting a green build.
  Configuring a job isn't testing anything, though. Until that matrix has
  run green live, Node 18 and Python 3.11 are declared floors with a probe
  written for them, not versions anyone here has watched pass, and this
  page shouldn't be read as claiming otherwise.
  On Linux x86-64, each leg is configured to run plan, next, build, verify,
  bench, accept, and status on a small bytes bridge: Node 18, 20, and 22
  for plain JavaScript and Wasm, including the inspector definition site, an
  ES module callee that only V8 coverage names, required JSON, a receiver,
  and a bound function that accept has to refuse, and Python 3.11, 3.12,
  3.13, and 3.14, because code-object identity starts at the 3.11 floor and
  startup modules and the bytecode cache belong to each interpreter. The
  ledger cases alone would never touch the generated data wrapper, which is
  the newest host code in the tree, so each leg also builds a data slice
  under ABI fingerprint v6 and calls it directly: a substring range in the
  host's own offsets, a record list with an optional field, a tuple list
  with bytes fields, a top-level
  optional, a match the host ran, and a lone surrogate each host has to
  refuse. Direct calls are a deliberate limit rather than a shortcut, since
  `verify` refuses a match export, so a green probe wouldn't show a data
  node going through verify and accept on an old host. It also doesn't use
  TypeScript on older Node, doesn't pack or assemble anything, and doesn't
  cover every ABI shape: a `.ts` file can only be its own reference where
  Node strips types by default, which starts at 22.18, so the full suite
  pins Node 22.18 or a later 22 across its three platforms for code changes.
  Later Node majors, Python past 3.14, and the older hosts on AArch64 or
  macOS aren't in the probe. The full suite keeps each runner's Python, so
  don't read it as version evidence either. Free-threaded CPython still
  fails closed at build time, since the bridge needs a GIL-enabled
  interpreter.
- **Several repos or several targets in one ledger.** One ledger describes
  one repo and one target (`python`, `node`, or `wasm`). Cross-repo calls
  are outside the static graph to begin with, and re-planning a ledger as a
  different target is refused rather than merged.
- **Anything the static scanner can't see.** The ledger inherits the
  scanner's scope exactly, so dynamic dispatch, properties and operators
  that hide calls, nested Python functions, and tests that reach code
  through fixtures or subprocesses aren't in the graph. Unresolved calls
  are recorded as a flag on the node and `next` warns about them, which is
  the honest version of knowing.
- **Signed proof.** Receipts are checked for consistency against the
  manifest, the build receipt, and the kernel bytes on disk, and that
  catches stale, mismatched, and casually invented numbers. It doesn't
  stop a committer who recomputes every field by hand, and the bench
  statement is recorded so a reviewer can see what was actually measured.
  Treat the ledger like the code around it: the trust boundary is review.
- **Slices that `verify` can't fuzz.** A `custom-als` export has no
  automatic differential fuzzing today, and neither does a `match` export,
  because `verify` doesn't know the caller's regex, including a rule a
  caller replaced. It refuses the second by name and asks for a domain
  harness that runs the real pattern, but a harness isn't the receipt
  `accept` requires. The ledger can still plan and track either node, and
  it won't record the migration until that proof exists. Substring ranges,
  records, tuples, bytes fields, their lists, and optionals do fuzz from the manifest schema.
- **Skipping or deferring a node.** States are `pending` and `migrated`,
  and there's no "won't migrate" yet. A grade D host boundary therefore
  stays in the queue, `next` warns about it, and `next --id <node>` lets
  you take another packet in the meantime. Out-of-order acceptance is
  allowed on purpose, because coalescing a caller with its leaves is often
  the right call, and `status` shows the reverse seams that creates.

## The Four Commands

```sh
alien-migrate plan   --repo . [--target python|node|wasm] [--force] [--include-tests]
alien-migrate next   --repo . [--id <node-id>]
alien-migrate accept --repo . --id <node-id> --spec <migrate.sexp> --out <build-dir> \
                     --verify <verify.json> --bench <bench.json>
alien-migrate status --repo .
```

The ledger defaults to `migration.sexp` inside the repo, and `--ledger`
moves it. Every command also takes `--json <out>` for machine-readable
output, and the same four operations are MCP tools (`migrate_plan`,
`migrate_next`, `migrate_accept`, `migrate_status`), so an agent doesn't
need a shell to keep going.

### plan

`plan` runs the static, zero-execution leaf-first scan and freezes the
whole graph: stable node ids, call waves and wave reasons, callees, callers,
recursion cycles, grades, flags, spans, and a SHA-256 of each recorded
source span. The file is plain S-expression text with a `(format 1)`
version, no timestamps, and no absolute paths, so a re-plan that changed
nothing produces no diff.

Work is ordered by `call_wave`, the confirmed call depth, and each node keeps
its conservative `wave` and `wave_reason` beside it. That distinction matters
because Wave 1 isn't the first ring of callers. It also holds every function
whose callees the scanner couldn't confirm, which put `Markdown.convert` there
in the Python-Markdown pilot. Inside one call wave, confirmed nodes come before
unconfirmed ones. A node with `wave_reason unresolved-calls` therefore sits at
call wave 0 as an unknown to verify, and its packet says so rather than calling
it a leaf.

A scan that finds no functions at all doesn't freeze anything. `plan`
refuses it and writes no ledger, because the usual cause is a Python plan
of a TypeScript repo, and an empty ledger would read as finished while also
blocking the right target.

Scoping belongs in `alien-migrate.sexp` at the repo root, where `plan` keeps
aliases and excludes next to the code. `status` reads the same file, so it
rescans the graph you planned. The `--config` and `--exclude` flags stay on
one-run `scan` for exactly that reason; a ledger flag that status couldn't
reproduce would manufacture drift.

Tests are in the graph but not in the queue. `plan` classifies a node as a
test from conventional names (`tests/`, `__tests__/`, `test_*.py`,
`*.test.ts`, and friends), which is a documented heuristic rather than a
clever one, and `--include-tests` turns it off. Progress counts code nodes,
because tests should stay on the host where they can judge the migration.

Re-planning needs `--force`. When you pass it, accepted work whose source
span is unchanged keeps its state and its receipts, while a slice whose
source changed returns to pending, because its proof no longer describes
the code. The report names what was kept, reset, added, and removed.

### next

`next` prints the work packet for the following pending code node in call-wave
order, which is everything you need to start without re-reading the repo.

- The recorded source span, checked against its hash first. If the source
  drifted, `next` refuses instead of handing you a packet for what might
  be the wrong code.
- Its call wave, `wave_reason`, and conservative wave, with a plain warning
  when unresolved calls mean the depth isn't complete.
- Callees with their call waves, reasons, and migration state, plus warnings
  for grade D boundaries and recursion cycles that should move together.
- Tests that call the node directly, and tests that only reach it through
  other callers, both from the frozen graph.
- A draft `migrate.sexp`, described below, and the exact build, verify,
  bench, and accept commands for this node.
- How to get the rendered review view: the build publishes
  `<slice>.render.py` or `.render.js`, and the packet also gives the
  `render --orig` command that puts it beside the original.

### Draft contracts, and why they have TODOs

Contract drafting reads annotations statically. Python goes through
`ast.parse` (no target code runs, and string annotations and
`Annotated[T, ...]` unwrap), while JS and TS go through a header scan that
blanks comments and literals before it looks for the parameter list. The
scan also steps over a generic list first, so a constraint like
`<T extends (x: string) => string>` can't pass its own parentheses off as
the parameters, while the type parameter itself stays a TODO.

Only unambiguous annotations become boundary types. Python `int`, `float`,
`bool`, `bytes`, `str`, and `list[str]` map cleanly, as do TS `string`,
`string[]`, `boolean`, `bigint`, `Uint8Array`, `Buffer` on the way in, and the
typed arrays that match a slice type. A lone Node `Buffer` return maps too,
because `bytes-out` really is a Buffer there, while Wasm and every returned
data shape answer with a plain `Uint8Array`, as the TODO list below says. A
two-component tuple return fits the pair ABI when
both components do, so `tuple[str, str]` drafts
`(return (pair str-out str-out))` and `[string, bigint]` drafts
`(return (pair str-out i64))`. Fixed tuples draft as positional records when
the pair doesn't fit, including `list[tuple[int, str]]` in Python and
`[bigint, string][]` in TypeScript, with `f0` and `f1` standing in for names
the annotation never gave. A stated optional drafts too, in the ordinary
pipe spellings and in either order, so `tuple[int | None, str] | None` and
`null | string` are no different from `Optional[...]` and `string | null`.
The split behind that only looks at top-level bars, and every member still
has to be the one stated type or nothing. The same goes for a Python
`re.Match[str]` and an inline TypeScript object type whose fields are flat
and stated, including bytes, a tuple field, and a list of those. Drafting `match` doesn't make that
node acceptable, though, since `verify` still refuses it for the reason
above. Everything else becomes `TODO-type`
with a plain note, because the drafter would rather stop you than guess:

- A missing annotation, `Any` or `any`, and unions beyond one stated type
  or nothing.
- Named tokens, dicts, maps, sets, and element trees, where the annotation
  doesn't name flat fields, plus variadic, empty, labeled, or omittable
  tuples and a list inside a tuple.
- A compiled regex, which stays in the host, and a TypeScript exec result,
  which doesn't say whether the regex ran with the `d` flag that provides
  group spans. A returned `undefined` also stays a TODO, because it would
  become `null`, and so does a returned field that may be missing, even when
  its type also allows `null`, along with a `Buffer` in any returned record,
  tuple, list, or optional, because those bytes come back as a plain
  `Uint8Array` without Buffer methods or `Buffer.isBuffer`. An omittable
  parameter needs a shim to fill it in.
- TS `number`, which doesn't say integer or float, let alone the width.
- `bytearray` and `memoryview`, which don't say whether the buffer is read
  or mutated, or which format a view holds.
- A list or buffer meeting a `void` return, such as `list[str]` in Python
  or `Uint8Array` in TypeScript. The annotation names the shape, but it
  doesn't say whether the body edits the argument in place, and a void
  return makes that mutation the likely effect. The drafted types don't
  write changes back, so the draft is incomplete until you've checked the
  body and chosen the `mut-` form where the ABI has one, or a new return
  value a host adapter can assign. Python `bytes` and a TypeScript
  readonly list don't need that note, because they can't be mutated.
- A `void` return with nothing mutable beside it, such as
  `record(n: int) -> None` appending to a global. Apart from an exception,
  `verify` has nothing to compare there, so a kernel that does nothing passes
  whenever the reference doesn't raise. The draft is incomplete and its note
  asks for a return value a host adapter can act on, or for the effect to
  stay in the adapter where a test can see it.
- Defaults, variadics, keyword-only and destructured parameters, async
  functions, decorators, getters and setters, and instance methods, where
  annotations simply don't state what the boundary would need. A method draft
  drops `self` and says that the instance state has to be extracted in a host
  adapter, while an accessor isn't callable at all, so its note asks for a
  plain function the accessor calls. Static methods can draft complete in
  both languages, with a note that the class attribute needs rewiring. When a
  JavaScript static method reaches through `this`, the note also says what
  changes at the boundary: `verify` calls it with its class as the receiver,
  while the kernel receives no `this`, so the helpers and state it reaches
  that way have to move into the slice or stay in an adapter.

An incomplete draft says so at the top. One with a `TODO-type` in it won't
parse as a manifest, which is deliberate, while one that's only missing a
decision, such as a default or a possible in-place mutation, may parse
perfectly well. The notes are the contract there, so read them before
building rather than trusting the parser to stop you. A complete
draft is validated through the real manifest parser before `next` calls it
complete, and exceptions are never inferred:
if the body raises, you add `(return err-i64)` yourself. JSDoc types and
type aliases aren't resolved, so a TS alias reads as ambiguous.

### accept

`accept` is where the ledger earns its keep. Two receipts have to agree
with each other, with the manifest, and with the build that's on disk now,
or nothing is recorded.

- `verify --json <out>` writes a receipt bound to the manifest's ABI
  fingerprint, the kernel hash, the exports exercised, the reference
  module, a hash of the exact reference file the driver loaded, the function
  behind each export and where that function was defined, and a hash of every
  source module that run loaded. The fuzzing compares the return value or
  the exception, and it also compares
  every list and buffer argument after the call, whether the manifest
  declared it `mut-` or not and whether both sides raised or not. A kernel
  that does nothing therefore can't pass against a function that edits its
  argument in place.
- `bench --spec <migrate.sexp> --out <build-dir> --fn <export> --json <out>`
  binds the timing to the same fingerprint and kernel, names the export
  measured, and records the setup and both statements. A free-form bench
  still works exactly as before, and it just can't back an acceptance.
- `accept` recomputes the fingerprint from the manifest, recomputes the
  kernel hash the way `pack` does, and checks the build receipt first, so
  a kernel edited after the build fails before the receipts are even read.
  It then requires an Alien backend, real cases, zero mismatches, this
  export in both receipts, and bench numbers that are finite and
  consistent with each other under the same check `scorecard` uses.
- The node's own source has to match the plan too, the receipt's reference
  hash has to match the node's file as it stands now, and the definition the
  driver tested for this export has to sit inside this node's span. Proof
  gathered against code that has since changed proves nothing about the
  recorded slice, and neither does proof for a same-named function in
  another file or in the same one.
- Every module that run loaded and that lives in the repo has to still match
  its recorded hash. A callee changed in another file after `verify`
  therefore refuses the acceptance and names that file, instead of recording
  work the cases never ran against.

`--ref-map <export>=<qualified-name>` is how `verify` aims an export at the
function itself, and one entry per export covers a slice that holds a whole
recursion cycle. That single mechanism covers a private helper
(`sum_bytes=_sum_bytes`), a static method (`sum_bytes=K.sum_bytes`), an object
method, a default export, and a slice that renames the function
(`sum_bytes=total`), while the work packet spells the exact map whenever the
drafted export isn't already the node's qualified name. A method keeps its
class or object as the receiver during the cases, since `this.w(x)` is
ordinary code. A function directly on a module gets that module as its
receiver, including an ES module namespace, so an ES module export whose
result depends on `this` isn't supported. A named CommonJS default also works
as `default`, whether or not the function carries a name of its own.

Identity still comes from what ran rather than from what you asked for, and a
name on its own wasn't enough to establish it. Python reads the callable's
code object, whose qualified name and first line survive an alias, a
rebinding, and the name `functools.wraps` copied onto a different function. A
decorator wrapper nested in the decorator, or a C wrapper such as `lru_cache`,
leads through `__wrapped__` to the decorated definition. A wrapped definition
counts only when the map uses its own qualified name, so one reached through
an alias or a subclass refuses until you name the original. A decorated static
method with a double-underscore name can't be accepted, because Python exposes
it under a mangled name; rename it first. JavaScript has no
qualified name, so the driver asks V8's inspector where the function was
defined and records that file and line beside the exported path it walked and
the runtime name. Type-stripped TypeScript reports its `.ts` file, which is
what the node's span describes.

`accept` does the matching, because it's the side that knows the nodes. It
requires the definition line to fall inside a node's span and the name
evidence to fit that same node, and it records the work only when exactly the
node you named fits. An optional implementation with an in-file fallback, a
static method exported under a private helper's name, a rebinding, and an
unnamed wrapper therefore refuse for the node that never ran, while the
definition that did run still accepts. The refusal names the line that ran,
and it doesn't send you around in a circle: when the name you asked for
already reaches the wrong definition, it says the same `--ref-map` won't help
and asks you to make the module expose the definition itself.

Those checks are deliberately strict, so it's worth saying plainly. The
reference module for an acceptance is the node's own file, and editing
anything in that file, a helper at the bottom as much as the node itself,
means rerunning `verify` before `accept` will record the work. Editing a
callee file the run loaded does the same. Rerun the bench at the same time if
the edit could have moved the baseline, since the enforced check covers the
verify receipt only. Line endings don't count as an edit. The canonical form
both drivers and the ledger hash, and the one place this document defines it,
is this: CRLF becomes LF, a lone CR stays as it is, and a nonempty file
without a final LF gains one. A checkout that rewrites endings therefore
won't void honest proof, which matches how span hashes already treat the
same rewrite.

Each Python `verify` and `bench` run also gets a bytecode cache of its own.
Python checks a shared `__pycache__` by file size and whole-second
modification time alone, so an edit inside the same second, or one that
preserves the time the way `rsync -t` and reproducible checkouts do, would
otherwise run old code while the receipt recorded the new file's hash. Node
has no equivalent cache to inherit, and its driver reads V8 coverage beside
`require.cache` instead, because the cache alone doesn't name the ESM or
type-stripped TypeScript modules a reference loaded.

A verify receipt missing any part of this binding gets named as stale rather
than as a mismatch, whether it's the reference hash, the function, where that
function was defined, or the loaded modules. Each one predates the check that needs it, and
`accept` says which and tells you to rerun `verify` against the node's own
file.

A v3, v4, or v5 receipt gets named as stale, whichever half carries it. The
tape gained substring, record, optional, and match schemas at v5, and then
bytes fields at v6, while tuples alone wouldn't have moved the version
because they write the record tape exactly. `accept` therefore says, for
example, "stale verify receipt: it carries ABI fingerprint v5 and this build
writes v6", and then
tells you to rebuild and rerun verify and bench. It doesn't report an old
receipt as a mysterious contract mismatch.

What lands in the ledger is the export, a portable spec path, the
fingerprint and kernel hash, the verify totals, the reference module, its
hash, and the qualified function that was tested, the bench medians, and a
hash of each receipt file, so the record still points at the exact proof even
after someone reruns a command. The definition site and the loaded-module hashes stay in the verify
receipt that record points at, with paths relative to the reference file,
because copying them into the ledger would bloat every acceptance in a large
repo and an absolute checkout path wouldn't travel. The spec path is relative
to the repo whenever the spec lives inside it, however you spelled either
path, and a spec outside the repo keeps the path it was given. A node that
claims `migrated` without a complete acceptance record can't be read back at
all, which keeps a hand edit from quietly inflating progress. Complete means
every field `accept` writes: dropping the bench clause, the export, or the
reference fails, and so does a reference function that isn't this node, a
backend that isn't the one this target's verify runs, a hash that isn't a
SHA-256, or bench numbers that don't agree with each other.

Pass `--export` when the slice renames the function, beside the `--ref-map`
entry that aimed that export at the node during `verify`, and note that one
`accept` records one node. A slice that covers a whole recursion cycle
gets one acceptance per member, each with its own bench receipt.

### status

`status` rescans and compares, and it exits 1 when something drifted, so
CI can hold the line without parsing text.

- Progress by call wave and by lines, for code nodes, and each call wave says
  how many of its nodes have unresolved calls. Lines are the sum of
  recorded node spans, not the size of the repo, and node spans come from
  the scanner. Decorators sit inside a span and a multi-line template
  counts through its closing backtick, but a JS closing brace on its own
  line still isn't included. One node also stands for each qualified name,
  so a `duplicate-definition` diagnostic is the warning that another
  definition exists and its edits aren't tracked.
- Seams remaining: host-to-Alien seams where pending code calls migrated
  code, edges still entirely on the host, edges entirely in Alien, and
  reverse seams where migrated code still calls pending code.
- Drift by kind: source changed under migrated slices, source changed
  under pending nodes, nodes added or no longer found, nodes that moved
  within their file, nodes whose call wave or wave reason changed, and new or removed call
  edges.

A line-ending rewrite isn't drift, because spans normalize to LF before
hashing. Cosmetic edits inside a span are, since the ledger can't tell a
comment from a behavior change, and re-planning is cheap. Edits outside
every span aren't drift at all, so a changed module constant won't show up
here even when a migrated function reads it.

## A Session, Start to Finish

```sh
alien-migrate plan --repo .
alien-migrate next --repo .
# Save the draft as alien_slices/<slice>/migrate.sexp, write the kernel, then:
alien-migrate build  --spec alien_slices/<slice>/migrate.sexp --out alien_slices/<slice>/build
alien-migrate verify --spec alien_slices/<slice>/migrate.sexp --out alien_slices/<slice>/build \
                     --ref <reference> --json alien_slices/<slice>/verify.json
alien-migrate bench  --spec alien_slices/<slice>/migrate.sexp --out alien_slices/<slice>/build \
                     --fn <export> --setup '<setup>' --baseline-stmt '<expr>' --alien-stmt '<expr>' \
                     --json alien_slices/<slice>/bench.json
alien-migrate accept --repo . --id <node-id> --spec alien_slices/<slice>/migrate.sexp \
                     --out alien_slices/<slice>/build --verify alien_slices/<slice>/verify.json \
                     --bench alien_slices/<slice>/bench.json
alien-migrate status --repo .
git add migration.sexp alien_slices/<slice>
```

Build output directories named `build` are skipped by the scanner, so
generated wrappers don't wander into the graph on the next rescan. Keep the
convention and the ledger stays about your code. Building into the source
directory itself still produces honest proof, because the drivers skip the
generated files by name rather than skipping everything under `--out`, but a
later rescan may see those wrappers as new nodes unless you exclude them.

## Scanner Coupling

The ledger consumes the static scan in [the support contract](support.md) and
doesn't reimplement any of it. Three things follow from that.

- The full `nodes` array is the graph, and `candidates` is only the display
  view. Row fields are the contract: `id`, `name`, `file`, `line`, `loc`,
  `wave`, `call_wave`, `wave_reason`, `grade`, `callees`, `callers`,
  `scc_members`, the boolean flags, plus `total_functions` and
  `skipped_files` at the top. A report without a valid call wave and reason is
  refused, because ordering it would mean guessing. Diagnostics the scanner
  adds later are ignored rather than rejected.
- Contract drafting still reads the signature itself. Scan rows now carry
  Python annotation text, but JS and TS rows leave it empty on purpose, since
  the lexer shouldn't invent type spellings. One reader per language in
  `src/am_ledger_contract.aln` keeps the drafting rules in one place.
- Waves, grades, and spans are whatever the scanner decided. The ledger
  freezes them and reports when a rescan disagrees, but it doesn't second
  guess the ordering. A ledger written before call waves existed still opens:
  its conservative wave stands in for the call wave, the reason reads
  `unknown`, and the packet asks you to re-plan.

## Real Repos, Measured

These runs used the pinned pilot checkouts, whole repositories included, on
Linux x86-64. They aren't synthetic size claims.

- **Python-Markdown:** `plan` froze 1,476 nodes (417 code and 1,059 test)
  across 9 call waves in 0.443 s. `next` took 0.079 s, and a clean `status`
  rescan took 0.451 s. Those timings are the original run's. Rescanning the
  same checkout with the v0.8.0 scanner still finds 1,476 nodes and 182 code
  nodes in call wave 0, while module data drops the unresolved ones there
  from 115 to 113, so the queue keeps confirmed leaves in front and labels
  the rest as unknowns.
- **marked:** `plan` froze 332 nodes (257 code and 75 test) across 7 call
  waves in 0.654 s. `next` took 0.447 s, and a clean `status` rescan took
  0.672 s. Call wave 0 holds 141 code nodes, with 89 unresolved.

The ledger hasn't been exercised on a webpack-sized repo. Static scan has, and
it produces a 93.4 MiB graph for webpack, but freezing and diffing 34,540 nodes
as plain text would be a different claim. This release doesn't make it.
