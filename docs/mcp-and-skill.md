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

## Exposed MCP Tools (12)

- `migrate_scan`: profile a repo workload with `cProfile` / V8 + AST, returning graded seams and chatty-leaf warnings (`python`, `node`, `wasm`).
- `migrate_advise`: convert scan and optional bench JSON receipts into strategy, levers, gates, and a starter `migrate.sexp` template.
- `migrate_init`: scaffold a validated `migrate.sexp` and starter Typed Alien-S `.als` kernel from a scan JSON receipt or explicit slice name and target (`python`, `node`, `wasm`).
- `migrate_build`: compile a `migrate.sexp` slice into zero-C `abi3` / N-API / `wasm32-none` artifacts, drop-in wrappers, stubs, `.render.*`, and an ABI-fingerprinted `build_receipt.json`.
- `migrate_verify`: run semantic-cliff differential fuzzing against the reference host module (`python`, `node`, `wasm`).
- `migrate_suite_parity`: execute a repository test command under both `fallback=1` and `fallback=0`.
- `migrate_mutate`: run optional `alien-pit` mutation testing on `.aln` (with optional `--schemata`) or `.als` (via `--build-cmd` + `--test-cmd`), returning structured mutation metrics and a concise ASCII report.
- `migrate_bench`: run interleaved A/B timing reporting medians, `min`, `p95`, `CV%`, call delta, and host heap delta (`python`, `node`, `wasm`).
- `migrate_scorecard`: combine slice JSON receipts, optionally enforce `min_speedup`, and optionally emit mobile-friendly `390px` paired dark and light SVGs via `svg_dir`.
- `migrate_pack`: package verified zero-C PEP 427 `cp311-abi3` Python wheels, dual CJS+ESM Node packages, or universal Wasm npm packages.
- `migrate_render`: render `.aln` or `.als` slices into read-only host review views (`python`, `node`, `wasm`).
- `migrate_playbook`: look up concise guidance topics (`overview`, `manifest`, `alien-s`, `alien-lib`, `event-tape`, `optimize-loop`).

## Tool Safety Annotations

Only `migrate_advise` and `migrate_playbook` advertise `readOnlyHint: true`.
All other tools (`migrate_scan`, `migrate_init`, `migrate_build`, `migrate_pack`,
`migrate_verify`, `migrate_suite_parity`, `migrate_mutate`, `migrate_bench`,
`migrate_scorecard`, `migrate_render`) advertise `readOnlyHint: false` because
they execute caller-supplied workload/reference code locally or write artifacts
and review files on disk.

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
