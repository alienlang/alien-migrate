# markedjs/marked pilot

This pilot migrates the marked nodes the generated Node ABI can express,
from the first Wave 0 and Wave 1 helpers through substring ranges, flat
tokens, and host-run regex matches, and measures each stage end to end
through Node. The data stage runs at 0.22x on a 79 KB document with the
shipped codec, up from a dated 0.10x before it, so don't read it as a speed
recommendation. The full report, including every node
that didn't migrate and why, is in
[docs/pilot-marked.md](../../docs/pilot-marked.md).

Nothing upstream is vendored here. The runner fetches marked at commit
`91c6660ed7171f2170a164c160dc848feb71411a`, scans and plans it with the
ledger, builds `marked_helpers.als` through the generated Node-API bridge,
and stages baseline, Wave 0, chatty Wave 1, collapsed, ranges, and data
trees in the output directory. Use Node 22.18 or a later 22, the range
this pilot ran in, for built-in TypeScript type stripping by default.
Older Node can't strip types by default, and later majors are untested
here rather than known to be broken.

```sh
alien-run --lib-dir "$ALIEN_DIR/lib" --lib-dir src --lib-dir examples/marked_pilot \
  examples/marked_pilot/run_pilot.aln --out /tmp/marked-pilot \
  --alien-dir "$ALIEN_DIR" --rounds 5
```

Pass `--marked-dir` for a checkout you already have, or `--rounds 0` to
run the tests and parity checks without timing.
