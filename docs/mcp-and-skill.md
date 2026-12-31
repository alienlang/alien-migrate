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

When `alien`, `python3` (3.11+), and optionally `node` are already on `PATH`,
and `alien-pit` is installed at `$HOME/.local/bin/alien-pit` or on `PATH`,
the `env` block is optional. Set `ALIEN_PIT_BIN` (or pass `--pit-bin` / `pit_bin`)
to pin a specific `alien-pit` executable.

## Exposed MCP Tools (17)

- `migrate_doctor`: read-only preflight verifying pinned Alien compiler, `alien-ir-verify`, host linker `ld`, Python `abi3`, Node N-API v8+, optional `alien-pit`, and zero-C readiness.
- `migrate_scan`: static bottom-up leaf-first call-graph scan (default when `workload` is omitted, zero execution) with Tarjan SCC cycles and wave ordering for gradual wholesale migration, or optional `cProfile`/V8 profiled scan when `workload` is supplied (`python`, `node`, `wasm`).
- `migrate_advise`: convert static or profiled scan and optional bench JSON receipts into strategy, wave plan, levers, gates, and a starter `migrate.sexp` template.
- `migrate_init`: scaffold a validated `migrate.sexp`, starter Typed Alien-S `.als` kernel, and optional runnable parity test file (`with_tests: true`).
- `migrate_build`: compile a `migrate.sexp` slice into zero-C `abi3` / N-API / `wasm32-none` artifacts, drop-in wrappers, stubs, `.render.*`, and an ABI-fingerprinted `build_receipt.json`.
- `migrate_verify`: run semantic-cliff differential fuzzing against the reference host module (`python`, `node`, `wasm`).
- `migrate_suite_parity`: execute a repository test command under both `fallback=1` and `fallback=0`.
- `migrate_mutate`: run optional `alien-pit` mutation testing on `.aln` (with optional `--schemata`) or `.als` (via `--build-cmd` + `--test-cmd`), returning structured mutation metrics and a concise ASCII report.
- `migrate_bench`: run interleaved A/B timing reporting medians, `min`, `p95`, `CV%`, call delta, and host heap delta (`python`, `node`, `wasm`).
- `migrate_scorecard`: combine slice JSON receipts, optionally enforce `min_speedup`, and optionally emit mobile-friendly `390px` paired dark and light SVGs via `svg_dir`.
- `migrate_pack`: package verified zero-C PEP 427 `cp311-abi3` Python wheels, dual CJS+ESM Node packages, universal Wasm npm packages, multi-platform assembled npm bundles (`assemble_npm`), or verified PEP 503 Python wheelhouses (`assemble_py`).
- `migrate_render`: render `.aln` or `.als` slices into read-only host review views (`python`, `node`, `wasm`).
- `migrate_plan`: freeze the static call graph and waves into a committable migration ledger (`force: true` re-plans and keeps unchanged accepted work). See [docs/migration-ledger.md](migration-ledger.md), including what the ledger doesn't support yet.
- `migrate_next`: work packet for the next node in wave order, with its source span, draft contract, tests from the graph, and how to get the rendered review view.
- `migrate_accept`: record a node as migrated only against `migrate_verify` (`json_out`) and `migrate_bench` (`spec` + `out` + `fn`) receipts that match the current build.
- `migrate_status`: rescan and report drift, seams remaining, and progress by wave and by lines; drift comes back as a tool error.
- `migrate_playbook`: look up concise guidance topics (`overview`, `manifest`, `alien-s`, `alien-lib`, `event-tape`, `optimize-loop`).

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
(`alien-migrate scan|advise|init|build|verify|parity|mutate|bench|scorecard|pack|render`).

## Testing the MCP Server

```sh
make ALIEN_DIR=../alien test-mcp
```
