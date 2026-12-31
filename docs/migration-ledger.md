# The Migration Ledger

A scan tells you where to start. It doesn't survive the weeks that follow,
because the next person (or the next agent session) has no idea which nodes
are done, which proof backed them, or whether the source moved underneath
the work. The ledger is the file that carries that state, and you commit it
next to the code it describes.

## What Isn't Supported Yet

Read this part first, because several limits decide whether the ledger fits
your repo today.

- **Repos where the static scan finds more than 25 functions.** The v0.6.0
  scanner caps the graph rows it returns at 25 (`candidates`), plus 25
  actionable units and 12 names per wave, which was plenty for advice and
  isn't enough for a ledger. Rather than freezing a partial graph and
  losing the rest quietly, `plan` and `status` refuse by name ("found 26
  functions but returned only 25"). The ledger reads a full `nodes` array
  when the scanner emits one and falls back to `candidates` until then, and
  that choice lives in one function (`scan-rows` in `src/am_ledger.aln`), so
  lifting the cap on the scanner side is the whole fix. `plan` also refuses
  a scan that skipped a file it couldn't parse.
- **Renames, moves across files, merges, and splits.** Node identity is the
  scanner's `file:qualified-name`, which is stable while a function keeps
  its name and file, and only then. Rename it or move it to another file
  and the rescan sees a removal plus an addition, so an accepted node loses
  its state and needs fresh proof. Moving within a file is fine, because
  the source hash doesn't change. There's no rename detection, no merge
  driver for two branches that both edited the ledger, and no notion of
  one node becoming two.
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
  automatic differential fuzzing today, so it can't produce the receipt
  `accept` requires. The ledger can still plan and track the node, and it
  won't record the migration until that proof exists.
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
whole graph: stable node ids, waves in migration order, callees, callers,
recursion cycles, grades, flags, spans, and a SHA-256 of each recorded
source span. The file is plain S-expression text with a `(format 1)`
version, no timestamps, and no absolute paths, so a re-plan that changed
nothing produces no diff.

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

`next` prints the work packet for the following pending code node in wave
order, which is everything you need to start without re-reading the repo.

- The recorded source span, checked against its hash first. If the source
  drifted, `next` refuses instead of handing you a packet for what might
  be the wrong code.
- Callees with their migration state, plus warnings for grade D
  boundaries, recursion cycles that should move together, and unresolved
  calls.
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
blanks comments and literals before it looks for the parameter list.

Only unambiguous annotations become boundary types. Python `int`, `float`,
`bool`, `bytes`, and `str` map cleanly, as do TS `string`, `boolean`,
`bigint`, `Uint8Array`, `Buffer`, and the typed arrays that match a slice
type. Everything else becomes `TODO-type` with a plain note, because the
drafter would rather stop you than guess:

- A missing annotation, `Any` or `any`, unions, and `Optional[...]`, which
  don't pick one boundary type.
- TS `number`, which doesn't say integer or float, let alone the width.
- `bytearray` and `memoryview`, which don't say whether the buffer is read
  or mutated, or which format a view holds.
- Defaults, variadics, keyword-only and destructured parameters, async
  functions, decorators, and methods, where annotations simply don't state
  what the boundary would need. A method draft drops `self` and says that
  the instance state has to be extracted in a host adapter.

An incomplete draft says so at the top and won't parse as a manifest, which
is deliberate. A complete draft is validated through the real manifest
parser before `next` calls it complete, and exceptions are never inferred:
if the body raises, you add `(return err-i64)` yourself. JSDoc types and
type aliases aren't resolved, so a TS alias reads as ambiguous.

### accept

`accept` is where the ledger earns its keep. Two receipts have to agree
with each other, with the manifest, and with the build that's on disk now,
or nothing is recorded.

- `verify --json <out>` writes a receipt bound to the manifest's ABI
  fingerprint, the kernel hash, the exports exercised, and the reference
  module.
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
- The node's own source has to match the plan too. Proof gathered against
  code that has since changed proves nothing about the recorded slice.

What lands in the ledger is the export, a portable spec path, the
fingerprint and kernel hash, the verify totals, the bench medians, and a
hash of each receipt file, so the record still points at the exact proof
even after someone reruns a command. A node that claims `migrated` without
a complete acceptance record can't be read back at all, which keeps a hand
edit from quietly inflating progress.

Pass `--export` when the slice renames the function, and note that one
`accept` records one node. A slice that covers a whole recursion cycle
gets one acceptance per member, each with its own bench receipt.

### status

`status` rescans and compares, and it exits 1 when something drifted, so
CI can hold the line without parsing text.

- Progress by wave and by lines, for code nodes. Lines are the sum of
  recorded node spans, not the size of the repo, and node spans come from
  the scanner (a JS span can end before the closing brace, for instance).
- Seams remaining: host-to-Alien seams where pending code calls migrated
  code, edges still entirely on the host, edges entirely in Alien, and
  reverse seams where migrated code still calls pending code.
- Drift by kind: source changed under migrated slices, source changed
  under pending nodes, nodes added or no longer found, nodes that moved
  within their file, nodes whose wave changed, and new or removed call
  edges.

A line-ending rewrite isn't drift, because spans normalize to LF before
hashing. Cosmetic edits inside a span are, since the ledger can't tell a
comment from a behavior change, and re-planning is cheap.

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
convention and the ledger stays about your code.

## Scanner Coupling

The ledger consumes the static scan as it exists in v0.6.0 and doesn't
reimplement any of it. Three things follow from that.

- Row fields are the contract: `id`, `name`, `file`, `line`, `loc`,
  `wave`, `grade`, `callees`, `callers`, `scc_members`, the boolean flags,
  plus `total_functions` and `skipped_files` at the top. Diagnostics the
  scanner adds later are ignored rather than rejected.
- The scanner doesn't return annotation text (Python gives a typed
  parameter count, JS and TS give zero), so contract drafting reads the
  signature itself. If the scanner starts returning signatures, the
  readers in `src/am_ledger_contract.aln` are the part to retire.
- Waves, grades, and spans are whatever the scanner decided. The ledger
  freezes them and reports when a rescan disagrees, but it doesn't second
  guess the ordering.
