# Static Scan Support Contract

This document defines exactly what `alien-migrate scan` claims to understand
in its static, leaf-first call-graph mode. It is the scope contract for users
and for review alike: if a construct isn't claimed here, the scanner doesn't
owe anyone a stricter parser for it. What the scanner does owe everyone is an
explanation, so a construct it recognizes but can't resolve produces a
diagnostic that names the file, the line, the refused construct, and the
override to use.

- The contract covers static analysis only. Static scan never executes target
  code, and profiled scan (`--workload`) makes no construct claims at all.
- Supported means the scanner resolves the construct, and a wrong edge or a
  missed edge inside supported scope is a bug worth fixing.
- Refused with a diagnostic means the scanner recognizes the construct,
  refuses to guess, and says why. A refused call keeps its function out of
  Wave 0, because an unconfirmed callee can't support a leaf claim.
- Unsupported means the scanner doesn't claim to detect the construct. It
  may be ignored, over-approximated, or attributed to an enclosing function,
  and the known blind spots are listed below rather than hardened against.
- Contrived inputs stay out of scope by documentation. Mutated config
  objects, shadowed built-ins, adversarial escaping, and similar cases need
  an entry in the unsupported list or a diagnostic, not new parser rules.

## Diagnostics and Results

Every static scan report carries a complete `diagnostics` array in JSON, and
the text report prints the first 100 while naming the total. Silently
dropping an explanation would recreate the exact problem this contract
exists to remove, so the display bound is stated rather than implied.

- `kind` is one of `alias-map-unreadable`, `unresolved-import`,
  `unresolved-call`, `unresolved-class-base`, `dynamic-construct`,
  `unsupported-construct`, `duplicate-definition`, or `skipped-file`.
- `file` and `line` locate the construct with a repo-relative path and a
  one-based line. Import diagnostics point at the import or `require` site,
  call diagnostics point at the call site, and alias-map diagnostics point
  at the config construct the scanner couldn't read.
- `construct` names what was refused, such as `import "lodash"` or a computed
  alias value. `reason` explains the refusal in plain language, and it cites
  the matching config or opaque alias map when the scanner knows one.
- `override` gives the explicit declaration to add when one can help. When no
  declaration can help, the field says so and names the manual step instead.
- Duplicate diagnostics for the same file, line, kind, and construct collapse
  into one entry, since the Python and JS walkers visit some sites twice.

The scan also reports `resolver_coverage` with `imports`, `in_repo`,
`external`, `unresolved`, and `resolved_percent`. For JS and TS, an import
is one static import declaration or one literal `require` site. For Python,
an import is one imported binding, with a star import counting once. The
percent is resolved imports (in-repo plus confirmed external) over all
imports, and it's 100.0 when a repo has no imports to resolve.

The JSON graph is complete, whatever the repo's size. Only the human view
keeps a cap, and it says so in its shape rather than hiding the rest.

- `nodes` holds every node the scan found, in the same row shape and
  migration order as `candidates`, so its length always equals
  `total_functions`. Callees, callers, and `scc_members` are never cut, and
  every id they name is itself a row in `nodes`. One node stands for each
  qualified name in a file, though, so a repeated definition isn't a second
  node. A Python property and its setter, a TS getter and its setter, and
  plain redefinitions are unsupported as separate nodes: each collision gets
  a `duplicate-definition` diagnostic naming the other line, `total_functions`
  counts graph nodes rather than definitions, and edits to the definition
  that didn't stand aren't tracked by the ledger. Python keeps the later
  definition and JS keeps the earlier one, which is what the diagnostic says.
  Rename or split the definitions when each one needs its own node.
- `line` and `loc` bound the source span a consumer hashes or shows.
  Decorators sit inside it in both languages. A JS or TS block body ends at
  its last body token, so a closing brace on its own line isn't included,
  while an expression body ends at its last expression token. A multi-line
  string or template literal counts through its closing quote or backtick,
  with or without a semicolon, so a template that ends a body isn't cut at
  its last interpolation.
- `actionable_units` holds every actionable component, each wave lists all
  of its functions, and `diagnostics` is whole. `candidates` keeps the first
  25 rows as the display view that the text report and older consumers use,
  and the text report shows the first 100 diagnostics beside their total.
  Scan JSON past 1 MiB is the scanner's own compact output rather than a
  pretty-printed copy, since a large repo's whole graph outgrows what pretty
  printing can hold in one string. MCP goes one step further and never puts
  the graph in a reply at all: static `migrate_scan` returns a bounded summary
  and writes the compact graph only to a `json_out` file you asked for, as
  [docs/mcp-and-skill.md](mcp-and-skill.md) describes.
- Each row also carries `params`, a list of name, annotation, and kind, plus
  `return_annotation`. Python annotation text comes from the AST exactly as
  written, including `vararg`, `kwonly`, and `kwarg` kinds. JS and TS rows
  name the simple parameters but leave annotation text empty, because
  rebuilding a type from lexer tokens would invent spellings the source
  didn't use, so a consumer that needs TS types should read the header.
- No other result limit exists, and nothing truncates silently. The bounds
  that remain are all refusals with names: a source file over 4 MiB, a
  recognized config over 1 MiB, and a symlink each get a diagnostic and
  count in `skipped_files` where that applies, an alias value nested past 64
  levels makes its map opaque with a diagnostic, and Python re-export chains
  stop resolving past 32 import hops from the importing file to the
  definition, surfacing as unresolved diagnostics. A module reached through
  a star re-export is the one exception, which the Python section spells out.
- A few lexer bounds can make a JS or TS declaration unreadable rather than
  wrong in a claimed way, so they're documented here instead of diagnosed:
  a type annotation the walker skips ends after 96 tokens, a generic angle
  bracket matches within 48 tokens, and a destructured `require` pattern
  spans at most 4,096 tokens. Declarations that run past those bounds aren't
  supported scope. Recognizing an un-named config script also looks only
  2,000 characters into a `resolve` object for its `alias`.
- Profiled scan isn't a graph and keeps its display caps of 15 candidates and
  5 coalescing seams. Those numbers describe a ranked sample of a workload,
  and consumers shouldn't treat them as an inventory.

Wave and grade rules stay conservative throughout, and Wave 1 deserves a
warning before anyone treats it as a queue. A wave mixes true call depth
with ignorance: an unresolved call lifts its component to at least Wave 1,
and that lift propagates to callers. In the Python-Markdown pilot, 145 of
168 Wave-1 nodes carried an unresolved call, and `Markdown.convert` itself
sat in Wave 1 beside the escapers because its callees are registered
processors, which is to say data. Marked showed the same shape from the
other side, where call-free helpers reached Wave 1 on unproven method calls
alone.

- `wave` keeps that conservative meaning, since a node with unconfirmed
  callees shouldn't be offered as a leaf. `call_wave` is the true depth of
  the confirmed call graph alone, with no unresolved lift, and
  `wave_reason` says which force placed the node: `leaf`,
  `unresolved-calls`, `callees`, or `callees-and-unresolved-calls`. A
  consumer building a work queue should order by `call_wave` and treat
  `unresolved-calls` nodes as unknowns to verify, not as the first ring of
  callers. Actionable units carry the same two fields. The reason describes
  placement between components only, so a self-recursive function or a pure
  mutual-recursion component with no outside callees says `leaf` even though
  it isn't a pure leaf. Read `in_cycle`, `self_recursive`, `is_leaf`, and
  `leaf_count` for that claim, and don't widen the reason into one.
- `call_coverage` counts call sites as internal, external, or unresolved,
  with their total and resolved percent, alongside `internal_edges` (unique
  callee edges) and `unresolved_call_nodes`. Plain argument and reference
  mentions aren't call sites, while callbacks are, so the percent has an
  honest denominator. Repeated calls on one line are repeated sites in both
  languages, even though their diagnostics collapse, and a site with any
  unresolved branch counts as unresolved rather than resolved by its
  confirmed target.
- Pure Wave-0 leaves have zero internal callees, no unresolved calls, no
  cycle, and no async, yield, or dynamic boundary. The Wave-0 bucket is
  wider than that, since a self-recursive or grade D function with no
  callees still lands there, so the text report names both counts in the
  same line and `leaf_count` carries only the pure ones.
- Any unresolved call pushes its whole strongly connected component to at
  least Wave 1. Mutual recursion moves together, and direct recursion gets
  its own cycle note.
- Async, yield, and recognized dynamic constructs grade a function `D`, and
  a component containing a `D` function isn't an actionable unit.

## Declaring Aliases Explicitly

Alias maps in build configs only ever stop the scanner from calling a
specifier external; they don't resolve targets, as the JS section explains.
The migration config is how a user supplies the missing targets, and it
works the same way when a setup falls outside the documented grammar.

The scanner reads `alien-migrate.sexp` at the repo root when it exists, and
`scan --config <path>` points at a config somewhere else. A malformed config
fails the scan with a clear error rather than falling back to guessing.
Config symbols fold case, so `EXTERNAL` means `external`, while strings keep
the case they're written in.

```lisp
(alien-migrate
  (scan
    (aliases
      (alias "@/*" "src/*")
      (alias "react" external)
      (alias "helper" "tools.helper"))))
```

- Each entry maps one bare specifier pattern to a target string or to the
  symbol `external`. Relative specifiers (`./`, `../`) never take overrides,
  because the file system already answers where they point.
- A pattern is exact, or it contains exactly one `*`. The `*` captures the
  matching middle of a specifier, and a string target must contain exactly
  one `*` to receive that capture. An `external` target takes no capture.
- Exact entries win over wildcard entries. Among wildcards, the longest
  literal prefix before the `*` wins, and config order breaks a tie.
- For JS and TS, a string target is a repo-relative path. The scanner strips
  a leading `./`, refuses a target that escapes the repo, and then applies
  the same extension and `index` lookup it uses for relative imports.
- For Python, a string target is a dotted module name inside the repo, and
  the pattern matches absolute module names as imports name them.
- An `external` entry is the user's assertion that a specifier leaves the
  repo. It overrides alias risk, workspace membership, a missing dependency
  declaration, and Python's repo-name collision rule, so confirmed external
  leaves come back. A blanket `(alias "*" external)` is allowed, but it's
  the user's claim about their whole setup, not the scanner's.
- An entry whose string target doesn't exist doesn't resolve anything. The
  import keeps its diagnostic, and the reason says the declared target
  wasn't found.

Tests, benchmarks, and fixtures don't belong in most migration graphs, and
the scanner won't guess which directories those are. Python-Markdown has 852
test functions against a few hundred shipped ones, so scoping is the user's
call, stated once:

- `(exclude "tests" "bench/*" "*.test.ts")` in the same `(scan ...)` form
  drops matching paths, and `scan --exclude tests,bench` adds patterns for
  one run. Both sources and both languages use one glob rule, normalized
  before either scanner sees it. A comma-separated item is trimmed, leading
  `./` segments and trailing slashes come off, and a pattern then matches a
  repo-relative path or any leading directory of it. Only `*`, which crosses
  slashes, and `?`, which matches one character, are special. Brackets and
  every other character are literal, so `src/[1].py` names that file rather
  than a character class. An empty, absolute, or escaping pattern such as
  `../elsewhere` or `./../elsewhere` fails the scan from the config, the CLI,
  and MCP alike. Excluded files aren't scanned, aren't counted as skipped,
  and don't contribute configs, so an excluded test config can't demote a
  real import either.
- There's no include list. Excluding the noise keeps the default honest,
  and scanning a package directory directly still works when that's the
  real boundary.

## Python

The Python scanner uses the standard `ast` module on `.py` files, so syntax
support tracks the interpreter that runs the scan. It skips `.git`,
`__pycache__`, `.venv`, `venv`, `node_modules`, `build`, `dist`, `.tox`, and
`.mypy_cache`, and it doesn't follow symlinks.

Supported constructs:

- Direct top-level functions, async functions, classes, and the direct
  methods of those classes become graph nodes. Decorators and argument
  defaults count as part of the function that carries them, including its
  `line`/`loc` span and the calls its decorators make.
- Nested functions, lambdas, and nested classes aren't separate nodes, but
  their bodies are scanned and their calls belong to the enclosing function.
  Local scopes, parameters, and local imports are tracked per scope.
- Absolute imports, relative imports at any level inside the package, `as`
  bindings, and star imports all resolve through the repo's module index.
  The index understands packages with `__init__.py`, namespace-style
  directories, a leading `src.`
  or `lib.` prefix, package roots, and sibling modules in the same directory.
  A directory of discovered modules without `__init__.py`, where every path
  segment is an identifier, is a namespace package with no functions of its own, so `import ns` has somewhere to land and
  `files_scanned` doesn't claim a file that wasn't read. A real module file of
  the same name wins, and a skipped `__init__.py` leaves its whole subtree
  broken rather than quietly turning any of it into a namespace. The files
  underneath keep their nodes, but no import spelling reaches them, because
  importing `bad.sub` or `bad.mod` would run the skipped package first.
- Guarded module imports inside `if`, `try`, `with`, and `match` count every
  branch, because static scan can't know which branch a deployment takes.
  Re-exports through other in-repo modules resolve up to 32 import hops from
  the importing file to the definition, and import cycles terminate cleanly.
  Every direct spelling counts those hops the same way, whether the name
  arrives by a named, star, or local import, through a module attribute, or
  as a class base, because a bound that moved with the spelling would let
  import coverage claim a chain its own call refuses. The exception is a
  module that itself arrives through a star re-export, as when a star import
  brings in `m` and the call then reads `m.leaf()`. Resolving `m` doesn't
  hand its depth to the attribute chain, so that second leg starts counting
  again and the whole chain can resolve past 32 hops while coverage still
  reports 100%. Each leg stays bounded, and a chain that also matches
  another import can carry an unresolved diagnostic beside the edge it did
  find. Name the module with a direct import when the exact bound matters.
- Data Python itself puts on a module resolves as a value. A plain `.py`
  module answers for `__annotations__`, `__builtins__`, `__cached__`,
  `__dict__`, `__doc__`, `__file__`, `__loader__`, `__name__`, `__package__`,
  and `__spec__`, a package with `__init__.py` adds `__path__`, and a namespace
  package answers for the same names as a package apart from `__builtins__`
  and `__cached__`, because no file ran for it and its `__file__` is `None`.
  Those lists came from CPython's importlib bootstrap and from empty modules
  and packages on 3.12 and 3.14, where `__annotations__` and `__dict__` turn
  out to be data descriptors on the module type rather than namespace entries,
  and they don't change with the interpreter running the scan. A fixed list is
  what keeps a dunder shape from counting as proof, so `__annotate__` and the
  rest of 3.14's annotation machinery aren't in it.
- Module data the module writes itself resolves the same way when the scanner
  can read the assignment as data, which means a constant or signed number, a
  list, dict, set, or tuple, an f-string, or a comprehension bound to plain
  names, including annotated, chained, and unpacked names. A comprehension
  target doesn't leak into the module, so it isn't a module name either,
  while a walrus inside the comprehension still binds where Python puts it.
  That's what makes
  `__all__`, `__version__`, and ordinary constants usable where they're
  defined, while an annotation without a value binds nothing. Reading module
  data or passing it as a plain argument creates no edge and lifts no leaf,
  whether the name arrives by a named, relative, local, or re-exported import
  under the hop rules above, through a module or submodule attribute, or as the
  module's own `__name__` and `__file__`. An explicit definition or import of
  the same name wins over the implicit value, and a star import carries public
  names but not a private one, whether that name is data, a function, or a
  private name another module re-exported. A public alias for a private origin
  still carries, because the public name is the one the module answers for.
- Plain calls, module attribute chains such as `mod.Tool.sm()`, two-part
  `self.` and `cls.` method calls, `super().method()`, constructor calls
  through `__init__` and `__new__`, and `Class().method()` all produce edges.
  Inheritance uses memoized C3 linearization for multi-base classes.
- Plain names and attribute chains passed as callbacks to `map`, `filter`, or
  `iter`, or through a literal `key=` argument, produce edges. Resolvable
  functions passed as ordinary call arguments produce edges too,
  except for `isinstance` and `issubclass` arguments.
- A parameter annotated with a plain built-in type (`str`, `bytes`,
  `bytearray`, `list`, `dict`, `set`, `tuple`, `int`, or `float`, including
  subscripted `list[str]` and friends) is a proven receiver until something
  rebinds it. Unions, `Optional`, string annotations, and user classes don't
  prove anything, since the scanner doesn't evaluate annotations.
- Unshadowed built-ins are external, apart from `eval`, `exec`, `getattr`,
  `setattr`, and `__import__`. Methods from a fixed safe-method set are
  external when the receiver is a literal, a comprehension, or a local that
  plainly holds a literal or a `list`, `dict`, `set`, `str`, `bytes`,
  `bytearray`, `tuple`, `int`, `float`, `frozenset`, or `bool` result.
- An absolute import is confirmed external only when its top-level name
  appears nowhere in the repo as a module stem or directory name. That rule
  is deliberately strict, so an external package that shares a name with any
  repo directory needs an explicit `external` alias.

Refused with a diagnostic:

- A file with a syntax or encoding error, an unreadable file, or a file over
  4 MiB gets a `skipped-file` diagnostic. Imports of a skipped module, and
  of anything
  under a skipped `__init__.py`, then get their own unresolved diagnostics, so
  the loss is visible at both ends.
- An import whose module or named symbol can't be found in the repo and can't
  be confirmed external gets an `unresolved-import` diagnostic. That covers
  missing relative modules, a relative level that escapes past the repo or
  package root, missing names in an existing module, a re-export chain that's
  broken or past 32 hops, generated modules that aren't on disk, and C
  extensions with no Python source. Names a module `__getattr__` invents at
  runtime land here too, as do lazy attributes such as a version that only
  exists through that hook, a name Python doesn't provide on that kind of
  module, object attributes and methods such as `__class__` and `__dir__`
  where the module doesn't define them, `__warningregistry__`, and a name the
  module deletes. The `__getattr__` and `__dir__` functions themselves are
  ordinary definitions when they're written as functions, but the diagnostic
  won't invent the names they return, and a submodule still resolves by import
  when its file exists and nothing above it was skipped. Coverage resolves
  imported names rather
  than trusting the first module that mentions them, so a long chain can't
  report 100% while its call refuses. The module in `import m` still counts
  as resolved when only a name reached through it is past the bound, since
  the module really is there; the call carries the diagnostic instead.
- Calls the resolver can't confirm get an `unresolved-call` diagnostic at the
  call site. The usual cases are methods on parameters and other unknown
  receivers, missing attributes on known classes, calls of call results or
  subscripts, callback expressions that aren't plain names or chains, and
  `**opts` unpacking into anything except a proven plain built-in. Knowing a
  module value exists doesn't make it callable, either, so calling module data
  or passing it as a callback refuses, and the scanner doesn't prove
  attributes or methods on that data, such as `m.__spec__.origin` passed as an
  argument or `m.__doc__.strip()`, or attributes of classes and functions,
  such as `C.__doc__`, when a call or argument needs them. A module's own data
  and functions get exactly that answer too, so `__spec__.origin`,
  `__doc__.strip()`, and `leaf.__doc__` refuse in the module that owns them,
  and the last of those earns no edge to `leaf` either. A partly data
  binding is still partly unresolved when it's called.
- A name a package also defines, assigns, or imports from elsewhere, beside a
  submodule of the same name, isn't supported as a chain. Python's answer
  depends on whether anything imported the submodule first, which the scanner
  doesn't track, so `CONST.leaf()` and `pkg.CONST.leaf()` get an unresolved
  diagnostic rather than an invented edge, while reading the value stays a
  plain read. Importing that submodule itself isn't a collision, so
  `import pkg.CONST` and a package that re-exports its submodule still
  resolve.
- Rebound and assignment-aliased names don't keep their original proof.
  `impl = slow`, a star import that may override a name, or a module-level
  assignment to an imported name makes later calls through that name
  unresolved rather than trusted, and a non-literal `__doc__ = len` doesn't
  keep the implicit value's proof. Module-level statement order isn't tracked,
  so a deletion anywhere at the top level removes the name even when a later
  assignment puts it back.
- A class base that isn't a plain name or attribute chain, or that doesn't
  resolve to an in-repo class or a confirmed external, gets an
  `unresolved-class-base` diagnostic.
- Bare `eval`, `exec`, `getattr`, `setattr`, and `__import__` calls, plus
  `importlib.import_module(...)`, get a `dynamic-construct` diagnostic when
  they appear inside a scanned function. The scanner grades the function `D`
  for the bare names whatever they're bound to, because proving a shadowed
  built-in safe isn't worth an unsound leaf.

Unsupported, with no detection claim:

- Module-level and class-body executable calls aren't graph nodes or edges.
  Only imports, module data and assignments that invalidate proof, and
  class-body name order are read outside function bodies.
- Definitions nested under `if`, `try`, or similar statements at module level
  aren't nodes. Conditional and version-gated definitions belong in a direct
  function or behind an explicit adapter if they need scan coverage.
- Properties, descriptors, operator methods, metaclasses, and monkey
  patching aren't calls the scanner tracks. A property or an operator can
  hide in-repo work behind an apparent leaf, so verify Wave 0 code for them.
- `sys.path` manipulation, `.pth` files, entry points, `__all__` as a star
  export list, type annotations as receiver evidence, `pyproject.toml`, and
  setup scripts aren't read. A literal `__all__` still resolves as module data,
  but it doesn't decide what a star import carries. Path setups they create
  need explicit aliases.
- Dynamic imports through any spelling other than the recognized ones above,
  `globals()` and `locals()` lookups, and functions fetched from data
  structures aren't tracked.

## JavaScript and TypeScript

The JS scanner is a linear-time lexer plus a declaration walker, not a full
parser and not a type checker. It reads `.js`, `.mjs`, `.cjs`, `.ts`, `.mts`,
`.cts`, `.jsx`, and `.tsx`, skips `.git`, `node_modules`, `build`, `dist`,
`.next`, and `coverage`, and doesn't follow symlinks.

Supported constructs:

- Top-level functions, async functions, generators, single-declarator
  `const`, `let`, and `var` arrows and function expressions, object-literal
  methods in a top-level declaration, classes with direct methods and arrow
  fields, default exports, `module.exports`, and `exports.name` become
  nodes. Decorators, overload signatures without bodies, and ambient
  declarations don't become nodes of their own, although ordinary class
  member decorators (`@twice`, `@a.b(1) @c`, a computed tail) sit inside the
  method or arrow field span they decorate. A class decorator doesn't enter
  every method span, and decorator expressions aren't call edges, so a
  decorating wrapper needs the same hand check as other hidden work.
- Static string-literal imports with default, named, renamed, namespace, or
  side-effect form resolve at the top level, and literal `require` resolves
  at the top level and inside functions. Type-only imports resolve like value
  imports, because the lexer doesn't separate type positions from values.
- Relative specifiers try the exact path first, then `.ts`, `.tsx`, `.js`,
  `.jsx`, `.mjs`, `.cjs`, `.mts`, and `.cts`, then an `index` file with the
  first six of those extensions.
- `node:` built-ins are always external. A bare built-in or a declared
  dependency (dependencies, dev, peer, or optional) is external only when
  no alias risk matches it and it isn't a workspace package or a `file:`,
  `link:`, `portal:`, `workspace:`, or relative-path dependency.
- Calls to local functions, imported bindings, namespace members,
  `this.` and `super.` methods through a single `extends` chain stated as a
  name or a two-part chain, `new` on in-repo classes, optional calls, and
  generic call syntax produce edges. Argument defaults count as part of the
  function, and nested function bodies belong to the enclosing function.
- Plain names and two-part chains passed as callbacks to the common array and
  promise methods, or as the mapping function of `Array.from`, produce edges.
  Resolvable imported names referenced as ordinary values produce edges too.
- Methods from a fixed safe-method set are external when the receiver is a
  string or regex literal, or a `const` that plainly holds a string, regex,
  array, or object literal, or a `new` on a proven built-in constructor such
  as `Map`, `Set`, `Uint8Array`, `URL`, or `TextEncoder`.
- JSX in `.jsx` and `.tsx` files treats uppercase components as calls, with
  a dotted component resolving through its first two parts. Lowercase host
  tags don't produce edges, and JSX in `.js` or `.ts` files isn't lexed as JSX.
- TypeScript type annotations, generics, and `as` or `satisfies` tails are
  skipped well enough to find the declarations around them, including a
  function type such as `const f: (s: string) => string = (s) => ...` on a
  top-level declaration or a class field. One simple shape
  does serve as receiver evidence: a parameter annotated exactly `string`,
  `number`, `boolean`, an array type such as `string[]`, or `Array<...>` is
  proven until something rebinds it, which is what keeps `rtrim(str: string)`
  a leaf instead of an unknown. Unions, intersections, aliases, and object
  types prove nothing, typed parameter counts stay at zero, and an untyped
  parameter is never trusted by method name alone, because `obj.get()` in a
  real repo is as likely to be in-repo code as a map.
- Template literals nest. The lexer tracks interpolations as a stack, so a
  template that starts directly inside one (`` `outer ${`inner`}` ``), runs
  several levels deep, or sits inside JSX keeps its own calls as edges of
  the enclosing function and leaves the functions after it intact. Two
  interpolations in a row aren't a call of the first one's result either,
  although a real one inside an interpolation still refuses, and so does a
  tagged template with an interpolation whose tag is a call, a subscript, or
  a parenthesized result. The same tag on a template without an interpolation
  isn't detected, so the call of the tag's result is missing from the graph
  with no diagnostic. This was a quietly wrong graph before it was a
  supported construct, since the lexer dropped or merged whatever followed
  and coverage still claimed 100%, and fixing it recovered 68 nodes in
  webpack that nothing had reported missing.

Refused with a diagnostic:

- An unreadable file or a file over 4 MiB gets a `skipped-file` diagnostic.
  The lexer itself doesn't reject malformed code, so a file the host runtime
  wouldn't parse can still contribute approximate nodes.
- A specifier that doesn't resolve in the repo and isn't confirmed external
  gets an `unresolved-import` diagnostic. That covers alias-mapped
  specifiers, workspace packages, undeclared bare packages, missing relative
  files, unknown `node:` names, absolute paths, URLs, and asset imports such
  as CSS, JSON, or images. A `./x.js` specifier that only has an `x.ts`
  source is unresolved too, since the scanner doesn't rewrite extensions.
- Calls the resolver can't confirm get an `unresolved-call` diagnostic at the
  call site. Unknown receivers, missing members of imported files, bindings
  whose import didn't resolve, calls of call or subscript results, and
  callback expressions that aren't plain names or chains all land here.
- A binding that gets written after its import loses its proof. Plain,
  logical, destructuring, and loop writes to an imported name make later
  calls through that name unresolved, which is how guarded fallbacks such as
  `let impl = require("node:os"); if (x) impl = slow;` stay honest.
- A class base that doesn't resolve to an in-repo class, a built-in, or a
  confirmed external import gets an `unresolved-class-base` diagnostic.
- Dynamic `import(...)`, `eval(...)`, `new Function(...)`, and bare `require`
  with a non-literal argument get a `dynamic-construct` diagnostic. Inside a
  scanned function they also keep that function out of Wave 0. A method that
  happens to be named `require`, such as `obj.require("foo")`, is an ordinary
  method call instead.
- JSX that carries a `{...}` expression inside a template interpolation
  isn't supported, and the first such expression in a file gets an
  `unsupported-construct` diagnostic. Templates and JSX keep separate lexer
  stacks, so the lexer hands the expression's closing brace to the template.
  That can drop the enclosing call edges and the functions that follow in the
  file, while import and call coverage still report 100%, so the diagnostic
  is the signal that the file's graph can't be trusted. A template inside a
  JSX expression works, JSX without an expression inside a template works,
  and braces from an object or a function body also keep the stacks apart.
  Build the element in a variable or a helper before the template when its
  calls need scan coverage.

Unsupported, with no detection claim:

- Barrel files don't re-export. `export { x } from "./y"`, `export *`, and
  CommonJS re-exports aren't edges, so an import that names a member of a
  barrel resolves only if the barrel defines it directly.
- Top-level executable calls, immediately invoked functions, and callbacks
  registered at the top level aren't nodes. Additional declarators after the
  first in one `const` statement aren't nodes either.
- Properties and getters accessed without a call, operators, proxies,
  `Reflect` operations on ordinary objects, computed member calls such as
  `obj[name]()`, and methods defined on local object literals aren't tracked
  as the calls they really are.
- Enums, namespaces, parameter properties, static blocks, computed method
  names, and declaration merging aren't modeled. Shadowed globals such as a
  local `require` or `async` binding get conservative treatment at best,
  since the lexer tracks scopes approximately rather than exactly.
- Build configs are also source files, so a config function can arrive as a
  spurious leaf. Marked's esbuild config produced exactly one, a 33rd
  Wave-0 node in a library with 32, while its ordinary tsconfig and package
  setup changed no waves at all. Exclude config files when that noise
  matters, since the scanner can't tell a config function from a helper.
- Package `exports` and `imports` maps, bundler plugins, loaders, and
  generated code that isn't on disk don't resolve specifiers. Their presence
  in a config can still mark specifiers as alias risk, as described next.

## Alias Maps in Build Configs

Alias handling has one job only: it stops the scanner from calling a mapped
specifier external. The scanner reads alias keys, never alias targets, and it
over-approximates on purpose. A mapped in-repo import therefore stays
unresolved until the user declares it in the migration config, and the import
diagnostic says exactly that.

The scanner recognizes these config files:

- `package.json`, where it reads the `alias`, `_moduleAliases`, `babel`,
  `imports`, `browser`, `resolutions`, `overrides`, `pnpm`, and `workspaces`
  sections, plus dependency declarations and workspace package names.
- `tsconfig` and `jsconfig` JSON files, `.babelrc` and `.swcrc` files,
  `bunfig` files, import maps, and files whose names carry a `config` or
  `conf` segment or a known tool prefix such as `vite`, `webpack`, `next`,
  `rollup`, `esbuild`, `rspack`, `metro`, `nuxt`, `svelte`, `astro`, `deno`,
  `babel`, or `swc`, with a JSON, JSONC, JSON5, TOML, or JS and TS extension.
- Any other JS or TS file up to 1 MiB that mentions an alias on a `resolve`
  object, or that imports a known bundler. Alias setups in scripts that never
  mention a bundler by name can escape the scanner, and that blind spot is
  unsupported rather than chased.
- Relative `extends` targets of recognized configs, followed inside the
  repo as JSON or JSONC. An extensionless target tries `.json` first and then
  `.jsonc`. TOML and JSON5 configs go through the same JS-shaped lexer, so
  only their key-shaped text counts.

Within a recognized config, every object key counts as an alias-risk key, and
a key containing `*` counts as a prefix pattern. That's broader than any one
tool's semantics, so a dependency that happens to share a name with an
unrelated config key needs an explicit alias. The tested forms the scanner
reads for keys are these:

- Inline object or array literals assigned to `alias` or
  `extraNodeModules`, including tsconfig `paths` keys, string `find` or
  `name` entries in alias arrays, and a trailing `$` exact marker.
- A local `const`, `let`, or `var` literal referenced by name, including a
  typed declaration, a shorthand property, one same-file renaming, spreads
  of literals and local literals, `Object.assign` with literal arguments, and
  conditional branches whose alias values are literals.
- An inherited bundler value such as `{...config.resolve.alias, "@": "./src"}`
  or `config.resolve.alias || {}`, where no declaration of `config` exists in
  the file. Keys added beside the inherited value are still read.
- Direct writes in ordinary shapes: `config.resolve.alias.react = "..."`,
  a string bracket assignment, `.set("k", ...)` on an inherited bundler chain
  such as webpack-chain's `config.resolve.alias.set(...)`, and literal
  arguments to `merge`, `push`, or `unshift` on an alias value. A locally
  declared `const alias = new Map()` isn't one of these shapes, even with
  literal `alias.set(...)` calls, so it makes the map opaque.
- `baseUrl` and `rootDirs`, which put any bare specifier that matches a repo
  file or directory name at risk rather than naming specific keys.

Refused with a diagnostic:

- An alias value the grammar above can't read makes the whole alias map
  opaque, and the scanner emits an `alias-map-unreadable` diagnostic at that
  construct. Imported or shared alias objects, spreads of imported values,
  function calls that build aliases, computed keys, concatenated or template
  `find` values inside an alias literal, regex `find` patterns there in any
  spelling, `concat`, `map`, or `flatMap` on an alias array, and identifiers
  written with unicode escapes all count as unreadable. A `find:` property
  elsewhere in the config, such as a test runner's, doesn't make the alias
  map opaque, although its key still counts as alias risk like every key.
- `Object.defineProperty`, `defineProperties`, `Reflect.set`, and
  `Reflect.defineProperty` calls that mention `alias` make the map opaque
  with the same diagnostic. The scanner refuses them rather than simulating
  property mutation.
- A recognized config that's unreadable or over 1 MiB, a `package.json` that
  isn't valid JSON, and an `extends` target that's missing, outside the
  repo, or a package name rather than a relative path each get an
  `alias-map-unreadable` diagnostic and make the map opaque.
- An opaque map demotes every bare specifier except `node:` built-ins, since
  the scanner can't tell which names the unread part remaps. Each affected
  import gets its own diagnostic citing the opaque config, so external
  leaves never disappear without a named cause and a suggested alias.

Unsupported alias setups include alias logic split across helpers the config
imports without naming a bundler, environment-driven alias generation, plugins
that inject aliases at build time, and mutated config objects that don't use
the ordinary write shapes above. Explicit aliases in the migration config are
the supported path for every one of them.

## Corpus Coverage

The test suite carries a small corpus of real public configs, vendored as
minimal excerpts with attribution, alongside the alias regression cases
recovered from the repository's own earlier tests. Each config case pairs the
real config with probe imports in the shapes that project uses, plus a
relative import and a `node:` built-in, and CI prints the aggregate resolver
coverage as one number.

A Python corpus uses the same style for module data. Its excerpts keep the
lines that define, import, or read the value, reduce unrelated bodies to the
names they define, and add a probe in a shape the project itself uses where
the excerpt only imports the value. The cases cover a docstring re-export, a
docstring beside a star import, package location and `__all__` reads, an
annotated generated version, and a namespace package, and one import stays
unresolved on purpose because it only exists through a module `__getattr__`.
CI prints that aggregate beside the config number.

Those numbers measure the corpus probes, not whole upstream repositories.
They're worth tracking because a change that quietly stops resolving ordinary
imports, or quietly starts trusting alias-mapped or runtime-invented ones,
moves one of them immediately.

## Exact Safe-Method Sets

A method name outside these sets isn't trusted on a literal or proven local
receiver, even when the name looks harmless. The sets live here so nobody has
to read the scanner to learn where the boundary sits.

- Python: `add`, `append`, `as_integer_ratio`, `bit_length`, `center`,
  `clear`, `close`, `conjugate`, `copy`, `count`, `decode`, `difference`,
  `discard`, `encode`, `endswith`, `extend`, `find`, `flush`, `format`,
  `from_bytes`, `fromhex`, `get`, `hex`, `index`, `insert`, `intersection`,
  `is_integer`, `isalnum`, `isalpha`, `isdigit`, `islower`, `isspace`,
  `isupper`, `items`, `join`, `keys`, `ljust`, `lower`, `lstrip`,
  `maketrans`, `pop`, `read`, `readline`, `readlines`, `remove`, `replace`,
  `reverse`, `rfind`, `rjust`, `rsplit`, `rstrip`, `seek`, `setdefault`,
  `sort`, `split`, `splitlines`, `startswith`, `strip`, `tell`, `to_bytes`,
  `translate`, `union`, `update`, `upper`, `values`, `write`, and `zfill`.
- JavaScript and TypeScript: `add`, `at`, `byteLength`, `charAt`,
  `charCodeAt`, `clear`, `codePointAt`, `concat`, `copyWithin`, `delete`,
  `endsWith`, `entries`, `every`, `exec`, `fill`, `filter`, `find`,
  `findIndex`, `flat`, `flatMap`, `forEach`, `get`, `has`, `includes`,
  `indexOf`, `join`, `keys`, `lastIndexOf`, `map`, `match`, `matchAll`,
  `padEnd`, `padStart`, `pop`, `push`, `readUInt8`, `reduce`, `reduceRight`,
  `repeat`, `replace`, `replaceAll`, `reverse`, `set`, `shift`, `slice`,
  `some`, `sort`, `splice`, `split`, `startsWith`, `subarray`, `substr`,
  `substring`, `test`, `toFixed`, `toLocaleLowerCase`, `toLocaleUpperCase`,
  `toLowerCase`, `toPrecision`, `toString`, `toUpperCase`, `trim`,
  `trimEnd`, `trimStart`, `unshift`, `valueOf`, `values`, and `writeUInt8`.
- Proven JS constructors are `Array`, `Map`, `Set`, `WeakMap`, `WeakSet`,
  `Uint8Array`, `Int8Array`, `Uint16Array`, `Int16Array`, `Uint32Array`,
  `Int32Array`, `Float32Array`, `Float64Array`, `String`, `Number`,
  `RegExp`, `Date`, `URL`, `URLSearchParams`, `TextEncoder`, and
  `TextDecoder`, and only when the name isn't shadowed in the file.
