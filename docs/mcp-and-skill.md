# MCP Server and Agent Skill Template

`alien-migrate` ships a Pure-Alien stdio JSON-RPC 2.0 MCP server
(`alien-migrate mcp`, implemented in `src/am_mcp.aln`) and a reusable Agent
Skill template (`skills/alien-migrate-optimize/SKILL.md`) so LLM agents can
run closed-loop conversion and optimization automatically.

## Starting the MCP Server

Build and install the native `alien-migrate` binary first:

```sh
make ALIEN_DIR=../alien install
```

Add `alien-migrate` to your MCP client configuration (Antigravity, Claude Code,
Cursor, or Codex):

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

## Exposed MCP Tools (10)

- `migrate_scan`: profile a repo workload with `cProfile` / V8 + AST, returning graded seams and chatty-leaf warnings.
- `migrate_advise`: convert scan and optional bench JSON receipts into strategy, levers, gates, and a starter `migrate.sexp` template.
- `migrate_build`: compile a `migrate.sexp` slice into zero-C abi3 / N-API native extension, drop-in wrapper, stubs, and `.render.py`.
- `migrate_verify`: run semantic-cliff differential fuzzing against the reference host module.
- `migrate_suite_parity`: execute a repository test command under both `fallback=1` and `fallback=0`.
- `migrate_mutate`: run `alien-pit` mutation testing on `.aln` (with optional `--schemata`) or `.als` (via `--build-cmd` + `--test-cmd` without `--schemata`), returning structured mutation metrics (`mutation_score_pct`, `killed`, `survived`, `meets_threshold`, `survived_mutants`) and a concise ASCII report.
- `migrate_bench`: run interleaved A/B timing reporting medians, call delta, and host heap delta.
- `migrate_scorecard`: combine slice JSON receipts and optionally enforce a `min_speedup` gate.
- `migrate_render`: render `.aln` or `.als` slices into read-only host review views.
- `migrate_playbook`: look up concise guidance topics (`overview`, `manifest`, `alien-s`, `alien-lib`, `event-tape`, `optimize-loop`).

## Exposed MCP Prompts (2)

- `convert-and-optimize`: full 6-phase closed-loop prompt taking `repo`, `workload`, and optional `target_speedup`.
- `coalesce-chatty-slice`: refactoring prompt for hoisting Grade `[C]` chatty leaves into a coarse loop or flat event tape.

## Using the Agent Skill Template

Copy `skills/alien-migrate-optimize/SKILL.md` into your agent's skills
directory (for example `$HOME/.gemini/antigravity/skills/alien-migrate-optimize/SKILL.md`
or your project `.agents/skills/alien-migrate-optimize/SKILL.md`). It works
with both MCP tool calls (`migrate_*`) and direct CLI invocations
(`alien-migrate scan|advise|build|verify|parity|mutate|bench|scorecard|render`).

## Testing the MCP Server and Mutation Gate

```sh
make ALIEN_DIR=../alien test-mcp
make ALIEN_DIR=../alien test-pit
```
