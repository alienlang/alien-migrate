# markedjs/marked pilot

This pilot migrates marked's Wave 0 and Wave 1 nodes that the generated
Node ABI can express, collapses the `findAutolinkEnd` seam, and measures
each stage end to end through Node. The full report, including every node
that didn't migrate and why, is in
[docs/pilot-marked.md](../../docs/pilot-marked.md).

Nothing upstream is vendored here. The runner fetches marked at commit
`91c6660ed7171f2170a164c160dc848feb71411a`, scans it, builds
`marked_helpers.als` through the generated Node-API bridge, and stages
baseline, Wave 0, chatty Wave 1, and collapsed trees in the output
directory. You'll need Node 22 or newer for built-in TypeScript type
stripping.

```sh
alien-run --lib-dir "$ALIEN_DIR/lib" --lib-dir src --lib-dir examples/marked_pilot \
  examples/marked_pilot/run_pilot.aln --out /tmp/marked-pilot \
  --alien-dir "$ALIEN_DIR" --rounds 5
```

Pass `--marked-dir` for a checkout you already have, or `--rounds 0` to
run the tests and parity checks without timing.
