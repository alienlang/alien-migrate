# Repository Agent Instructions

This repository follows the canonical Alien engineering standards defined in
`alienlang/alien`. Read the upstream instructions and relevant role playbooks
before making changes:

- [Alien AGENTS.md](https://github.com/alienlang/alien/blob/main/AGENTS.md)
- [Performance playbook](https://github.com/alienlang/alien/blob/main/docs/agent-roles/perf.md)
- [Compiler playbook](https://github.com/alienlang/alien/blob/main/docs/agent-roles/compiler.md)
- [Reviewer playbook](https://github.com/alienlang/alien/blob/main/docs/agent-roles/reviewer.md)
- [Language migration playbook](https://github.com/alienlang/alien/blob/main/docs/agent-roles/burndown.md)
- [Docs and CI playbook](https://github.com/alienlang/alien/blob/main/docs/agent-roles/docs-ci.md)

## Repository-Specific Boundaries

- **Scope:** `alien-migrate` is an experimental multi-target piecemeal
  codebase-to-Alien migration tool. Python (`--target python`) is the first
  implemented host target; future host targets plug into the same
  `scan` / `build` / `render` / `verify` / `bench` / `scorecard` CLI and
  `(migrate-slice (target <lang>) ...)` manifest format.
- **Pure-Alien Repo:** Keep all tracked source code, bridge emitters, scripts,
  and tests in Pure Alien (`.aln` or Typed Alien-S `.als`). Host-language
  bridges (such as CPython C-API `.c` shims, `.py` wrappers, `.pyi` stubs, and
  rendered `.render.py` views) are generated into build output directories at
  runtime, never tracked as hand-written C or Python source files.
- **Verification commands:**
  - `make ALIEN_DIR=/path/to/alien check`
  - `make ALIEN_DIR=/path/to/alien test`
  - Optional live `hukkin/tomli` pilot:
    `alien-run --lib-dir "$ALIEN_DIR/lib" --lib-dir src --lib-dir examples/tomli_pilot examples/tomli_pilot/run_pilot.aln --tomli-dir /path/to/tomli --out /tmp/tomli-out --alien-dir "$ALIEN_DIR"`

## Mandatory Upstreaming Policy

- General-purpose improvements to the Alien language, compiler, standard
  library, `alien-render` (for example Typed Alien-S `.als` rendering support),
  runtime, or shared developer tooling MUST be upstreamed to
  `https://github.com/alienlang/alien`.
- Do not fork or keep private copies of general Alien compiler, stdlib, or
  runtime fixes in this repository. Pin the upstream commit SHA in `ALIEN_REV`
  and update it once the upstream fix lands on `alienlang/alien` `main`.

## Hooks, Checks, and Commit Discipline

- Run `make ALIEN_DIR=/path/to/alien install-hooks` once per clone or worktree
  to install the immutable trusted hook snapshot and Alien toolchain outside
  the working tree.
- Run `make ALIEN_DIR=/path/to/alien check` and `make ALIEN_DIR=/path/to/alien test`
  before pushing.
- NEVER pass `--no-verify` or bypass `pre-commit` / `pre-push` checks.
- Use clean 7-bit ASCII English everywhere: zero em dashes, zero en dashes,
  and zero Markdown or HTML tables.
- Keep every source file at or below 3,000 physical lines, every function at
  or below 150 lines (target 80-100) with a 1-2 line `;;` docblock directly
  above it, and every directory at or below 50 direct tracked files.
- Format all `.aln` and `.als` files with `alien-fmt --check`.

## Canonical Commit Identity and Review Trailers

- Author and Committer identity:
  `Yariv Sadan <12111+yariv@users.noreply.github.com>`
  (or an email explicitly allowlisted via `ALIEN_ALLOWED_AUTHOR_EMAILS`).
- Bot-authored commits must include:
  `Co-authored-by: alienlang-bot[bot] <373006809+alienlang-bot[bot]@users.noreply.github.com>`
- Every push to `main` requires an independent review trailer on each
  introduced commit in exact format:
  `Reviewed-By: <model>[, ...] (0C/0H/0M[/NL])`
  (for example `Reviewed-By: gemini-4-neon, claude-opus-5-6, gpt-6.2-sol (0C/0H/0M)`).
- Pin the exact upstream `alienlang/alien` commit SHA in `ALIEN_REV` so local
  development and CI build against the same verified toolchain revision.
