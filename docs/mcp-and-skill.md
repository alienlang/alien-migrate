# MCP Server and Agent Skill Template

`alien-migrate` ships a Pure-Alien stdio JSON-RPC 2.0 MCP server
(`alien-migrate mcp`, implemented in `src/am_mcp.aln`) and a reusable Agent
Skill template (`skills/alien-migrate-optimize/SKILL.md`) so coding agents can
run closed-loop conversion and optimization automatically across Python
(`abi3`), Node.js (Node-API v8), and WebAssembly (`wasm32-none`).

## Starting the MCP Server

Build and install the native `alien-migrate` binary first:

```sh
make ALIEN_DIR=../alien install
```

Add `alien-migrate` to your MCP client configuration:

```json
{
  "mcpServers": {
    "alien-migrate": {
      "command": "alien-migrate",
      "args": ["mcp"],
      "env": {
        "ALIEN_DIR": "/path/to/alien",
        "PYTHON3": "/path/to/python3",
        "ALIEN_PIT_BIN": "/path/to/alien-pit"
      }
    }
  }
}
```

When `alien`, `python3`, and optionally `node` are already on `PATH`,
and `alien-pit` is installed at `$HOME/.local/bin/alien-pit` or on `PATH`,
the `env` block is optional. Python 3.11 and Node 18 are declared floors
nobody has watched pass yet, because their CI matrix hasn't run live.
Erasable TypeScript as its own verify reference needs type stripping by
default, which starts at 22.18 in the Node 22 line; the suite pins that 22
range, and later majors are untested. Set `ALIEN_PIT_BIN` (or pass `--pit-bin` / `pit_bin`)
to pin a specific `alien-pit` executable.

## Exposed MCP Tools (17)

- `migrate_doctor`: read-only preflight verifying pinned Alien compiler, `alien-ir-verify`, host linker `ld`, Python `abi3`, Node N-API v8+, optional `alien-pit`, and zero-C readiness.
- `migrate_scan`: static bottom-up leaf-first call-graph scan (default when `workload` is omitted, zero execution), or optional `cProfile`/V8 profiled scan when `workload` is supplied. Static scan accepts `config` and `exclude`, and it returns the bounded summary described below rather than the whole graph.
- `migrate_advise`: convert static or profiled scan and optional bench JSON receipts into strategy, wave plan, levers, gates, and a starter `migrate.sexp` template.
- `migrate_init`: scaffold a validated `migrate.sexp`, starter Typed Alien-S `.als` kernel, and optional runnable parity test file (`with_tests: true`).
- `migrate_build`: compile a `migrate.sexp` slice into zero-C `abi3` / N-API / `wasm32-none` artifacts, drop-in wrappers, stubs, `.render.*`, and an ABI-fingerprinted `build_receipt.json`.
- `migrate_verify`: run semantic-cliff differential fuzzing against the reference host module (`python`, `node`, `wasm`). Its `ref_map` aims an export at a qualified reference function (`sum_bytes=K.sum_bytes`), which covers private helpers, static methods, and renamed slices, and the receipt records what ran and where it was defined beside a hash of every source module the run loaded.
- `migrate_suite_parity`: execute a repository test command under both `fallback=1` and `fallback=0`.
- `migrate_mutate`: run optional `alien-pit` mutation testing on `.aln` (with optional `--schemata`) or `.als` (via `--build-cmd` + `--test-cmd`), returning structured mutation metrics and a concise ASCII report.
- `migrate_bench`: run interleaved A/B timing reporting medians, `min`, `p95`, `CV%`, call delta, and host heap delta (`python`, `node`, `wasm`).
- `migrate_scorecard`: combine slice JSON receipts, optionally enforce `min_speedup`, and optionally emit mobile-friendly `390px` paired dark and light SVGs via `svg_dir`.
- `migrate_pack`: package verified zero-C PEP 427 `cp311-abi3` Python wheels, dual CJS+ESM Node packages, universal Wasm npm packages, multi-platform assembled npm bundles (`assemble_npm`), or verified PEP 503 Python wheelhouses (`assemble_py`).
- `migrate_render`: render `.aln` or `.als` slices into read-only host review views (`python`, `node`, `wasm`).
- `migrate_plan`: freeze the full static call graph and call waves into a committable migration ledger (`force: true` re-plans and keeps unchanged accepted work). See [docs/migration-ledger.md](migration-ledger.md), including what the ledger doesn't support yet.
- `migrate_next`: work packet for the next node in call-wave order, with its `wave_reason`, its source span, draft contract, tests from the graph, and how to get the rendered review view.
- `migrate_accept`: record a node as migrated only against `migrate_verify` (`json_out`) and `migrate_bench` (`spec` + `out` + `fn`) receipts that match the current build, the node itself, and every in-repo module verify loaded.
- `migrate_status`: rescan and report drift, seams remaining, and progress by call wave and by lines; drift comes back as a tool error.
- `migrate_playbook`: look up concise guidance topics (`overview`, `manifest`, `alien-s`, `alien-lib`, `event-tape`, `optimize-loop`).

## Static Scan Returns a Summary, Not the Graph

A whole call graph doesn't belong in a tool reply. Webpack's static graph runs
to 97,959,005 bytes (93.4 MiB), which passes the 64 MiB Alien's JSON encoder
accepts, and pretty-printing it made the old `migrate_scan` fail on exactly the
repos where a graph matters most. Even a compact copy wouldn't help there,
since the encoder limit isn't the only problem. An agent shouldn't ingest
34,540 nodes to learn where to start.

Static `migrate_scan` therefore returns a bounded summary, whatever the repo's
size:

- Counts and coverage first: files, functions, leaves, cycles, internal edges,
  unresolved-call nodes, and import and call coverage with their denominators.
- The first 100 call waves with an unresolved-node count each, the first 100
  conservative waves as counts only, and totals by `wave_reason`. A deeper
  graph doesn't grow the reply: `call_wave_count` and `wave_count` keep the
  true totals, `call_waves_shown` and `waves_shown` say how many rows came
  back, and a `call_waves_tail` or `waves_tail` bucket collapses the rest
  into its row count, first and last wave, and node count (plus unresolved
  nodes for call waves). The tail is null when nothing dropped. Per-wave
  `unresolved_nodes` counts nodes whose own calls didn't resolve, so the rows
  and tail sum to `unresolved_call_nodes`, even when a cycle lifts a clean
  member's `wave_reason`. Order work by `call_wave`, because conservative
  Wave 1 mixes unresolved calls in with true callers.
- The scanner's 25 display candidates, stripped to scalars. A hub node's edges
  alone can run to thousands, so edges stay in the file.
- The first 100 diagnostics, plus the total and a count by kind. The text
  report shows 100 too, and the summary says how many it left out.

Pass `json_out` when you need every node, edge, actionable unit, and diagnostic.
That file is the scanner's own compact JSON, written verbatim, and the summary
names its path and byte count under `full_graph`. Hand the path to
`migrate_advise` as `scan_path` or to `migrate_init` as `scan`. Without
`json_out`, `full_graph` is null and no graph is written, because a scan
shouldn't leave artifacts in someone's repo unasked.

Profiled scan is different, and it still returns its whole result. It isn't a
graph, and its candidate and seam lists are ranked samples with small caps, so
there's nothing large to keep out of the reply. `json_out` writes that result
to a file as well.

This was measured on webpack rather than argued from sizes. The scan took
11.04 s, the reply came back at 67,897 bytes, and the file held all 34,540
nodes and 130,102 diagnostics. Webpack is only 34 call waves deep, though,
so the suite covers the wave-row bound with a synthetic 130-wave chain.

Argument refusals match the CLI, too. `static: false` without a `workload`
doesn't quietly become a static scan, and `migrate_bench` needs `spec`, `out`,
and `fn` together when it gets any of them, so it can't return a receipt that
looks bound and isn't.

## Tool Safety Annotations

Only `migrate_advise`, `migrate_playbook`, `migrate_doctor`, `migrate_next`,
and `migrate_status` advertise `readOnlyHint: true`, and the last two only
read the repo statically. All other tools (`migrate_scan`, `migrate_init`,
`migrate_build`, `migrate_pack`, `migrate_verify`, `migrate_suite_parity`,
`migrate_mutate`, `migrate_bench`, `migrate_scorecard`, `migrate_render`,
`migrate_plan`, `migrate_accept`) advertise `readOnlyHint: false` because
they can execute caller-supplied workload/reference code locally or write
artifacts, review files, or the ledger on disk.

## Exposed MCP Prompts (2)

- `convert-and-optimize`: full 6-phase closed-loop prompt taking `repo`, `workload`, and optional `target_speedup`.
- `coalesce-chatty-slice`: refactoring prompt for hoisting Grade `[C]` chatty leaves into a coarse loop or flat event tape.

## Using the Agent Skill Template

Copy `skills/alien-migrate-optimize/SKILL.md` into your project or user agent
skills directory (for example `.agents/skills/alien-migrate-optimize/SKILL.md`).
It works with both MCP tool calls (`migrate_*`) and direct CLI invocations
(`alien-migrate scan|plan|next|accept|status|advise|init|build|verify|parity|mutate|bench|scorecard|pack|render`).

## Testing the MCP Server

```sh
make ALIEN_DIR=../alien test-mcp
```
