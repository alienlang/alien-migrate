# Blocker Log: Python-Markdown Wave 0 and Wave 1


This log names every Wave-0 and Wave-1 node in the shipped `markdown` package that the
[pilot](pilot-markdown.md) didn't migrate, with the first reason that stopped it. I
assigned one primary reason per node so the counts add up, but most nodes have several.
A block processor that takes an element usually also mutates a `list[str]`, for example,
and I've noted that in the reasoning rather than counting it twice.

The scan found 62 Wave-0 nodes and 168 Wave-1 nodes, which is 230 in total. The pilot
migrated 26 of them, so this file accounts for the other 204. I've ordered the groups by
how many nodes each gap blocks, and the two groups worth building first say so where
they appear.

## Current state after v0.8.0

The groups below are still the pilot's record, with the first reason each node
stopped at the time. This section is the only part I've updated, because
rewriting those reasons would hide which gap actually mattered. Sixteen of the
204 nodes have since moved in the v0.8.0 rerun, on top of
`NormalizeWhitespace.run` in v0.7.0, which brings the pilot to 43 of 230.
Moving a node didn't always help, and
[the pilot report](pilot-markdown.md) keeps the slower stages in view.

- **Codepoint indices, 2 of 8:** `InlineProcessor.__findPlaceholder` takes a
  match tape from a pattern the shim runs at the codepoint index, and
  `DelimiterProcessor.is_break` takes one placeholder as a substring range.
  The two `_HTMLParser` methods still delegate to the standard library.
  `line_offset` and `check_for_whole_start_tag` keep identity-keyed caches,
  and a range would make Python slice the document suffix on each extension
  or tag check. `find_code_spans` needs a mutable dict of run lists, while
  `_isLinkScanned` is an identity cache by design.
- **Match consumers, 5 of the 78-node object group:** the two simple-text
  handlers, `EscapeInlineProcessor.handleMatch`, and both unescape match
  consumers now take groups and spans. Element-returning handlers don't count
  as moved, since a flat record still can't hold an element tree, and the
  shifted-match accessors would re-encode the whole match on every read.
  `get_class_and_title` needs Unicode case work, the smarty handler stores
  through the stash, and footnote and wikilink handlers mutate receiver
  state or call a configured builder.
- **Lists, 3 more of 10:** `TableProcessor._split` and
  `OListProcessor.get_items` moved, as did `_handle_key_value` inside the
  attribute scanner. `is_block_level` isn't unlocked in any useful sense,
  since its mutable list would cross on each of thousands of calls and
  `lower` needs Unicode. Variable numeric lists, config dicts, nested
  token lists, and the metadata dict account for the rest.
- **Second returns, 6 of 10:** `BlockProcessor.detab`,
  `InlineProcessor.__makePlaceholder`, the three remaining attribute
  handlers, and `get_attrs_and_remainder` moved. The three `evalId` methods
  still need Unicode lower, and `_getMeta` reads optional metadata that
  callers can replace.

Two shapes still don't exist, and the record stage had to work around both.
A record can't hold a list beside a scalar, so an attribute remainder rides
as a final record and an ordered list's start number rides on its first item.
Attribute lists now use the tuple record form that landed later on
2026-12-31, although the kind field stayed, because upstream returns tuples
from three handlers and a list from the fourth and a tuple list can't say
that on its own. With native encode and decode beside it, the node went from
0.20x to 1.93x on captured inputs, and stage 6 reached 1.01x core and 1.03x
with extensions. The placeholder search is still a bad crossing at 0.18x.

The remaining groups haven't changed in substance. Mutable receivers,
registry dispatch, element trees, general dicts and sets, the host's own
work, and nodes with no computation still account for most of the log, and
no data type in this release pretends to address them. The scanner also
returns the whole graph now and separates `call_wave` from the conservative
waves used here.


## No object or handle type: 78 nodes, 806 upstream lines

This is the biggest group, and it is also the least promising one to attack first. Most of these nodes take an `etree.Element` or a `re.Match`, so a handle type would only help if the kernel could also read and mutate the tree behind the handle. That is a host-object protocol, and it isn't a small ABI addition.

- Wave 0, `blockprocessors.py:74 BlockProcessor.__init__`: the boundary is a live Python object (self, parser: BlockParser).
- Wave 0, `blockprocessors.py:78 BlockProcessor.lastChild`: takes or returns an ElementTree element (self, parent: etree.Element -> etree.Element | None), and the ABI has no object or handle type.
- Wave 0, `extensions/abbr.py:98 AbbrTreeprocessor.create_element`: takes or returns an ElementTree element (self, title: str, text: str, tail: str -> etree.Element), and the ABI has no object or handle type.
- Wave 0, `extensions/footnotes.py:448 FootnotePostTreeprocessor.__init__`: the boundary is a live Python object (self, footnotes: FootnoteExtension).
- Wave 0, `extensions/footnotes.py:501 FootnoteTreeprocessor.__init__`: the boundary is a live Python object (self, footnotes: FootnoteExtension).
- Wave 0, `extensions/footnotes.py:524 FootnoteReorderingProcessor.__init__`: the boundary is a live Python object (self, footnotes: FootnoteExtension).
- Wave 0, `extensions/footnotes.py:561 FootnotePostprocessor.__init__`: the boundary is a live Python object (self, footnotes: FootnoteExtension).
- Wave 0, `extensions/tables.py:121 TableProcessor._build_empty_row`: takes or returns an ElementTree element (self, parent: etree.Element, align: Sequence[str | None] -> None), and the ABI has no object or handle type.
- Wave 0, `inlinepatterns.py:197 Pattern.__init__`: the boundary is a live Python object (self, pattern: str, md: Markdown | None=None).
- Wave 0, `inlinepatterns.py:214 Pattern.getCompiledRegExp`: returns a compiled re.Pattern.
- Wave 0, `inlinepatterns.py:263 InlineProcessor.__init__`: the boundary is a live Python object (self, pattern: str, md: Markdown | None=None).
- Wave 0, `inlinepatterns.py:395 SubstituteTagPattern.handleMatch`: takes or returns an ElementTree element (self, m: re.Match[str] -> etree.Element), and the ABI has no object or handle type.
- Wave 0, `inlinepatterns.py:639 ShiftedMatch.__init__`: takes a re.Match (self, m: re.Match[str], offset: int -> None), and the ABI has no object or handle type.
- Wave 0, `treeprocessors.py:80 InlineProcessor.__init__`: the boundary is a live Python object (self, md: Markdown).
- Wave 0, `util.py:201 Processor.__init__`: the boundary is a live Python object (self, md: Markdown | None=None).
- Wave 1, `blockparser.py:83 BlockParser.__init__`: the boundary is a live Python object (self, md: Markdown).
- Wave 1, `blockprocessors.py:221 ListIndentProcessor.create_item`: takes or returns an ElementTree element (self, parent: etree.Element, block: str -> None), and the ABI has no object or handle type.
- Wave 1, `blockprocessors.py:226 ListIndentProcessor.get_level`: takes or returns an ElementTree element (self, parent: etree.Element, block: str -> tuple[int, etree.Element]), and the ABI has no object or handle type.
- Wave 1, `blockprocessors.py:349 OListProcessor.__init__`: the boundary is a live Python object (self, parser: BlockParser).
- Wave 1, `blockprocessors.py:513 SetextHeaderProcessor.run`: takes or returns an ElementTree element (self, parent: etree.Element, blocks: list[str] -> None), and the ABI has no object or handle type.
- Wave 1, `blockprocessors.py:536 HRProcessor.test`: stores a re.Match on the receiver for run to consume.
- Wave 1, `blockprocessors.py:544 HRProcessor.run`: takes or returns an ElementTree element (self, parent: etree.Element, blocks: list[str] -> None), and the ABI has no object or handle type.
- Wave 1, `blockprocessors.py:567 EmptyBlockProcessor.run`: takes or returns an ElementTree element (self, parent: etree.Element, blocks: list[str] -> None), and the ABI has no object or handle type.
- Wave 1, `blockprocessors.py:598 ReferenceProcessor.run`: takes or returns an ElementTree element (self, parent: etree.Element, blocks: list[str] -> bool), and the ABI has no object or handle type.
- Wave 1, `blockprocessors.py:633 ParagraphProcessor.run`: takes or returns an ElementTree element (self, parent: etree.Element, blocks: list[str] -> None), and the ABI has no object or handle type.
- Wave 1, `core.py:250 Markdown.registerExtension`: the boundary is a live Python object (self, extension: Extension -> Markdown).
- Wave 1, `extensions/abbr.py:93 AbbrTreeprocessor.__init__`: the boundary is a live Python object (self, md: Markdown | None=None, abbrs: dict | None=None).
- Wave 1, `extensions/abbr.py:105 AbbrTreeprocessor.iter_element`: takes or returns an ElementTree element (self, el: etree.Element, parent: etree.Element | None=None -> None), and the ABI has no object or handle type.
- Wave 1, `extensions/abbr.py:147 AbbrBlockprocessor.__init__`: the boundary is a live Python object (self, parser: BlockParser, abbrs: dict).
- Wave 1, `extensions/abbr.py:154 AbbrBlockprocessor.run`: takes or returns an ElementTree element (self, parent: etree.Element, blocks: list[str] -> bool), and the ABI has no object or handle type.
- Wave 1, `extensions/abbr.py:193 AbbrInlineProcessor.handleMatch`: takes or returns an ElementTree element (self, m: re.Match[str], data: str -> tuple[etree.Element, int, int]), and the ABI has no object or handle type.
- Wave 1, `extensions/admonition.py:65 AdmonitionProcessor.__init__`: the boundary is a live Python object (self, parser: blockparser.BlockParser).
- Wave 1, `extensions/admonition.py:179 AdmonitionProcessor.get_class_and_title`: takes a re.Match (self, match: re.Match[str] -> tuple[str, str | None]), and the ABI has no object or handle type.
- Wave 1, `extensions/def_list.py:106 DefListIndentProcessor.create_item`: takes or returns an ElementTree element (self, parent: etree.Element, block: str -> None), and the ABI has no object or handle type.
- Wave 1, `extensions/fenced_code.py:77 FencedBlockPreprocessor.__init__`: the boundary is a live Python object (self, md: Markdown, config: dict[str, Any]).
- Wave 1, `extensions/footnotes.py:175 FootnoteExtension.findFootnotesPlaceholder`: takes or returns an ElementTree element (self, root: etree.Element -> tuple[etree.Element, etree.Element, bool] | None), and the ABI has no object or handle type.
- Wave 1, `extensions/footnotes.py:313 FootnoteBlockProcessor.__init__`: the boundary is a live Python object (self, footnotes: FootnoteExtension).
- Wave 1, `extensions/footnotes.py:418 FootnoteInlineProcessor.__init__`: the boundary is a live Python object (self, pattern: str, footnotes: FootnoteExtension).
- Wave 1, `extensions/footnotes.py:422 FootnoteInlineProcessor.handleMatch`: takes or returns an ElementTree element (self, m: re.Match[str], data: str -> tuple[etree.Element | None, int | None, int | None]), and the ABI has no object or handle type.
- Wave 1, `extensions/footnotes.py:451 FootnotePostTreeprocessor.add_duplicates`: takes or returns an ElementTree element (self, li: etree.Element, duplicates: int -> None), and the ABI has no object or handle type.
- Wave 1, `extensions/footnotes.py:471 FootnotePostTreeprocessor.get_num_duplicates`: takes or returns an ElementTree element (self, li: etree.Element -> int), and the ABI has no object or handle type.
- Wave 1, `extensions/footnotes.py:504 FootnoteTreeprocessor.run`: takes or returns an ElementTree element (self, root: etree.Element -> None), and the ABI has no object or handle type.
- Wave 1, `extensions/footnotes.py:536 FootnoteReorderingProcessor.reorder_footnotes`: takes or returns an ElementTree element (self, parent: etree.Element -> None), and the ABI has no object or handle type.
- Wave 1, `extensions/legacy_attrs.py:58 LegacyAttrs.handleAttributes`: takes or returns an ElementTree element (self, el: etree.Element, txt: str -> str), and the ABI has no object or handle type.
- Wave 1, `extensions/md_in_html.py:83 HTMLExtractorExtra.get_element`: takes or returns an ElementTree element (self -> etree.Element), and the ABI has no object or handle type.
- Wave 1, `extensions/md_in_html.py:429 MarkdownInHTMLPostprocessor.stash_to_string`: takes or returns an ElementTree element (self, text: str | etree.Element -> str), and the ABI has no object or handle type.
- Wave 1, `extensions/smarty.py:165 SubstituteTextPattern.__init__`: takes or returns an ElementTree element (self, pattern: str, replace: Sequence[int | str | etree.Element], md: Markdown), and the ABI has no object or handle type.
- Wave 1, `extensions/smarty.py:171 SubstituteTextPattern.handleMatch`: takes a re.Match (self, m: re.Match[str], data: str -> tuple[str, int, int]), and the ABI has no object or handle type.
- Wave 1, `extensions/smarty.py:184 SmartyInlineProcessor.__init__`: the boundary is a live Python object (self, md: Markdown, closing_quotes: dict[str, str]).
- Wave 1, `extensions/tables.py:44 TableProcessor.__init__`: the boundary is a live Python object (self, parser: blockparser.BlockParser, config: dict[str, Any]).
- Wave 1, `extensions/toc.py:179 remove_fnrefs`: takes or returns an ElementTree element (root: etree.Element -> etree.Element), and the ABI has no object or handle type.
- Wave 1, `extensions/toc.py:335 TocTreeprocessor.add_anchor`: takes or returns an ElementTree element (self, c: etree.Element, elem_id: str -> None), and the ABI has no object or handle type.
- Wave 1, `extensions/toc.py:347 TocTreeprocessor.add_permalink`: takes or returns an ElementTree element (self, c: etree.Element, elem_id: str -> None), and the ABI has no object or handle type.
- Wave 1, `extensions/toc.py:363 TocTreeprocessor.build_toc_div`: takes or returns an ElementTree element (self, toc_list: list -> etree.Element), and the ABI has no object or handle type.
- Wave 1, `extensions/wikilinks.py:75 WikiLinksInlineProcessor.handleMatch`: takes or returns an ElementTree element (self, m: re.Match[str], data: str -> tuple[etree.Element | str, int, int]), and the ABI has no object or handle type.
- Wave 1, `htmlparser.py:156 HTMLExtractor.__init__`: the boundary is a live Python object (self, md: Markdown, *args, **kwargs).
- Wave 1, `inlinepatterns.py:304 SimpleTextPattern.handleMatch`: takes a re.Match (self, m: re.Match[str] -> str), and the ABI has no object or handle type.
- Wave 1, `inlinepatterns.py:311 SimpleTextInlineProcessor.handleMatch`: takes a re.Match (self, m: re.Match[str], data: str -> tuple[str, int, int]), and the ABI has no object or handle type.
- Wave 1, `inlinepatterns.py:319 EscapeInlineProcessor.handleMatch`: takes a re.Match (self, m: re.Match[str], data: str -> tuple[str | None, int, int]), and the ABI has no object or handle type.
- Wave 1, `inlinepatterns.py:354 SimpleTagPattern.handleMatch`: takes or returns an ElementTree element (self, m: re.Match[str] -> etree.Element), and the ABI has no object or handle type.
- Wave 1, `inlinepatterns.py:383 SimpleTagInlineProcessor.handleMatch`: takes or returns an ElementTree element (self, m: re.Match[str], data: str -> tuple[etree.Element, int, int]), and the ABI has no object or handle type.
- Wave 1, `inlinepatterns.py:402 SubstituteTagInlineProcessor.handleMatch`: takes or returns an ElementTree element (self, m: re.Match[str], data: str -> tuple[etree.Element, int, int]), and the ABI has no object or handle type.
- Wave 1, `inlinepatterns.py:478 DoubleTagPattern.handleMatch`: takes or returns an ElementTree element (self, m: re.Match[str] -> etree.Element), and the ABI has no object or handle type.
- Wave 1, `inlinepatterns.py:499 DoubleTagInlineProcessor.handleMatch`: takes or returns an ElementTree element (self, m: re.Match[str], data: str -> tuple[etree.Element, int, int]), and the ABI has no object or handle type.
- Wave 1, `inlinepatterns.py:646 ShiftedMatch.start`: returns self.m.start(group) + offset, so it needs the re.Match.
- Wave 1, `inlinepatterns.py:651 ShiftedMatch.end`: returns self.m.end(group) + offset, so it needs the re.Match.
- Wave 1, `inlinepatterns.py:656 ShiftedMatch.group`: returns self.m.group(group), so it needs the re.Match.
- Wave 1, `inlinepatterns.py:990 DelimiterProcessor.add_region`: the boundary is a live Python object (self, delim: Delimiter, a: int, b: int, c: int, d: int, size: int -> None).
- Wave 1, `inlinepatterns.py:1182 LinkInlineProcessor.__init__`: the boundary is a live Python object (self, pattern: str, md: Markdown | None=None).
- Wave 1, `inlinepatterns.py:1516 ReferenceInlineProcessor.makeTag`: takes or returns an ElementTree element (self, href: str, title: str, text: str -> etree.Element), and the ABI has no object or handle type.
- Wave 1, `postprocessors.py:39 build_postprocessors`: the boundary is a live Python object (md: Markdown, **kwargs: Any -> util.Registry[Postprocessor]).
- Wave 1, `postprocessors.py:127 UnescapePostprocessor.unescape`: takes a re.Match (self, m: re.Match[str] -> str), and the ABI has no object or handle type.
- Wave 1, `preprocessors.py:37 build_preprocessors`: the boundary is a live Python object (md: Markdown, **kwargs: Any -> util.Registry[Preprocessor]).
- Wave 1, `treeprocessors.py:39 build_treeprocessors`: the boundary is a live Python object (md: Markdown, **kwargs: Any -> util.Registry[Treeprocessor]).
- Wave 1, `treeprocessors.py:114 InlineProcessor.__stashNode`: takes or returns an ElementTree element (self, node: etree.Element | str, type: str -> str), and the ABI has no object or handle type.
- Wave 1, `treeprocessors.py:338 InlineProcessor.__build_ancestors`: takes or returns an ElementTree element (self, parent: etree.Element | None, parents: list[str] -> None), and the ABI has no object or handle type.
- Wave 1, `treeprocessors.py:429 PrettifyTreeprocessor._prettifyETree`: takes or returns an ElementTree element (self, elem: etree.Element -> None), and the ABI has no object or handle type.
- Wave 1, `treeprocessors.py:470 UnescapeTreeprocessor._unescape`: takes a re.Match (self, m: re.Match[str] -> str), and the ABI has no object or handle type.

## No mutable receiver: 34 nodes, 246 upstream lines

Constructors, resets and setters land here because the ABI has no receiver. I'd treat the count as inflated rather than urgent, since most of these nodes hold a few assignments and moving them would buy nothing.

- Wave 0, `blockparser.py:67 State.isstate`: reads the receiver, which is itself a list; the ABI has no receiver or list type.
- Wave 0, `extensions/footnotes.py:136 FootnoteExtension.reset`: reads or writes receiver state, and the ABI has no receiver.
- Wave 0, `extensions/footnotes.py:213 FootnoteExtension.setFootnote`: reads or writes receiver state, and the ABI has no receiver.
- Wave 0, `extensions/meta.py:56 MetaExtension.reset`: reads or writes receiver state, and the ABI has no receiver.
- Wave 0, `extensions/toc.py:529 TocExtension.reset`: reads or writes receiver state, and the ABI has no receiver.
- Wave 0, `htmlparser.py:315 HTMLExtractor.clear_inline_tags`: reads or writes receiver state, and the ABI has no receiver.
- Wave 0, `htmlparser.py:503 HTMLExtractor.get_starttag_text`: returns a name-mangled receiver field and nothing else; no receiver type.
- Wave 0, `inlinepatterns.py:231 Pattern.type`: returns self.__class__.__name__, which needs the receiver class.
- Wave 0, `util.py:219 HtmlStash.__init__`: a constructor whose work is receiver fields, plus any super call it makes; the ABI has no receiver.
- Wave 0, `util.py:244 HtmlStash.reset`: reads or writes receiver state, and the ABI has no receiver.
- Wave 0, `util.py:310 Registry.__init__`: a constructor whose work is receiver fields, plus any super call it makes; the ABI has no receiver.
- Wave 0, `util.py:345 Registry.__len__`: returns len(self._priority); no receiver type.
- Wave 0, `util.py:348 Registry.__repr__`: formats the receiver class name and list(self).
- Wave 1, `blockparser.py:59 State.set`: appends to the receiver list.
- Wave 1, `blockparser.py:63 State.reset`: pops the receiver list.
- Wave 1, `core.py:292 Markdown.set_output_format`: looks up a serializer callable in a dict, stores it, and raises a formatted KeyError.
- Wave 1, `extensions/abbr.py:56 AbbrExtension.reset`: reads or writes receiver state, and the ABI has no receiver.
- Wave 1, `extensions/abbr.py:62 AbbrExtension.reset_glossary`: reads or writes receiver state, and the ABI has no receiver.
- Wave 1, `extensions/abbr.py:189 AbbrInlineProcessor.__init__`: a constructor whose work is receiver fields, plus any super call it makes; the ABI has no receiver.
- Wave 1, `extensions/footnotes.py:217 FootnoteExtension.addFootnoteRef`: appends to self.footnote_order when the id is new.
- Wave 1, `htmlparser.py:169 HTMLExtractor.reset`: reads or writes receiver state, and the ABI has no receiver.
- Wave 1, `htmlparser.py:321 HTMLExtractor._count_inline_tag`: updates receiver dicts and a counter.
- Wave 1, `htmlparser.py:352 HTMLExtractor.handle_data`: appends to receiver lists and may clear the inline stack.
- Wave 1, `inlinepatterns.py:341 SimpleTagPattern.__init__`: a constructor whose work is receiver fields, plus any super call it makes; the ABI has no receiver.
- Wave 1, `inlinepatterns.py:370 SimpleTagInlineProcessor.__init__`: a constructor whose work is receiver fields, plus any super call it makes; the ABI has no receiver.
- Wave 1, `inlinepatterns.py:410 BacktickInlineProcessor.__init__`: a constructor whose work is receiver fields, plus any super call it makes; the ABI has no receiver.
- Wave 1, `inlinepatterns.py:618 Delimiter.reset`: clears receiver stack and caches.
- Wave 1, `inlinepatterns.py:625 Delimiter.pop`: pops a receiver stack and rewrites a searched dict, returning a five-tuple.
- Wave 1, `inlinepatterns.py:713 DelimiterProcessor.remove`: mutates token lists and recompiles the pattern.
- Wave 1, `inlinepatterns.py:725 DelimiterProcessor.reset`: clears receiver caches and resets each delimiter.
- Wave 1, `test_tools.py:108 recursionlimit.__init__`: a constructor whose work is receiver fields, plus any super call it makes; the ABI has no receiver.
- Wave 1, `util.py:226 HtmlStash.store`: appends a string or an element to the receiver list and bumps a counter; only its placeholder leaf could migrate.
- Wave 1, `util.py:252 HtmlStash.store_tag`: appends a dict to the receiver and bumps a counter.
- Wave 1, `util.py:402 Registry._sort`: sorts the receiver priority list in place.

## The callees are data: 22 nodes, 453 upstream lines

These nodes dispatch through registries, import modules, or compile patterns that callers configured. No ABI type fixes them, because the call graph isn't in the source. `Markdown.convert` and `BlockParser.parseBlocks` matter most here, since they're the loops that decide where the time goes.

- Wave 0, `extensions/extra.py:56 ExtraExtension.__init__`: takes **kwargs and stores the dict.
- Wave 0, `inlinepatterns.py:580 Delimiter._build_patterns`: compiles three configurable regexes with re.compile and stores them on the receiver.
- Wave 1, `blockparser.py:138 BlockParser.parseBlocks`: dispatches processor.test and processor.run from a Registry over a mutable list[str]; this is the block loop.
- Wave 1, `blockprocessors.py:170 ListIndentProcessor.__init__`: variadic arguments (self, *args).
- Wave 1, `core.py:197 Markdown.build_extension`: imports modules, loads entry points and calls arbitrary classes with **configs.
- Wave 1, `core.py:265 Markdown.reset`: clears receiver state and calls reset on each registered extension that has one.
- Wave 1, `core.py:328 Markdown.convert`: the whole pipeline: it dispatches registered processors, so its callees are data, not code the scanner can see.
- Wave 1, `extensions/attr_list.py:229 AttrListExtension.extendMarkdown`: registers processors on the Markdown instance.
- Wave 1, `extensions/codehilite.py:116 CodeHilite.__init__`: takes **options and stores them.
- Wave 1, `extensions/extra.py:60 ExtraExtension.extendMarkdown`: registers extensions on the Markdown instance.
- Wave 1, `extensions/extra.py:65 makeExtension`: constructs an extension from **kwargs.
- Wave 1, `extensions/legacy_attrs.py:76 LegacyAttrExtension.extendMarkdown`: registers processors on the Markdown instance.
- Wave 1, `extensions/legacy_attrs.py:88 makeExtension`: constructs an extension from **kwargs.
- Wave 1, `extensions/md_in_html.py:440 MarkdownInHtmlExtension.extendMarkdown`: registers processors on the Markdown instance.
- Wave 1, `extensions/meta.py:43 MetaExtension.extendMarkdown`: registers a preprocessor on the Markdown instance.
- Wave 1, `extensions/toc.py:155 run_postprocessors`: calls pp.run for each registered postprocessor.
- Wave 1, `inlinepatterns.py:557 Delimiter.__init__`: stores tags and compiles patterns through _build_patterns.
- Wave 1, `inlinepatterns.py:738 DelimiterProcessor.literal`: substitutes with self.compiled_re, which is rebuilt whenever tokens change.
- Wave 1, `inlinepatterns.py:907 DelimiterProcessor.find_breaks`: reads self.md.treeprocessors and builds receiver caches from the stash.
- Wave 1, `test_tools.py:61 TestCase.assertMarkdownRenders`: constructs Markdown with **kwargs and asserts.
- Wave 1, `test_tools.py:147 LegacyTestMeta.__new__`: a metaclass that synthesizes test methods from data files.
- Wave 1, `util.py:111 deprecated`: a decorator factory returning a wrapper callable.

## No dict or set type: 13 nodes, 162 upstream lines

Config dicts, stash dicts and caches. A dict type would unlock a few of these, but several values are untyped or hold elements, so the useful subset is smaller than the count suggests.

- Wave 0, `extensions/__init__.py:60 Extension.getConfig`: looks up self.config and returns Any, so it needs a dict type and an untyped return.
- Wave 0, `extensions/md_in_html.py:54 HTMLExtractorExtra.block_level_tags`: returns set[str] built from the live Markdown instance.
- Wave 1, `extensions/__init__.py:76 Extension.getConfigs`: returns dict[str, Any].
- Wave 1, `extensions/abbr.py:66 AbbrExtension.load_glossary`: the boundary includes a dict or set (self, dictionary: dict[str, str]).
- Wave 1, `extensions/footnotes.py:222 FootnoteExtension.get_separator`: returns self.getConfig("SEPARATOR") out of the config dict.
- Wave 1, `extensions/md_in_html.py:60 HTMLExtractorExtra.block_tags`: set arithmetic over four receiver sets.
- Wave 1, `extensions/toc.py:59 unique`: mutates a MutableSet[str] and an optional dict[str, int] cache.
- Wave 1, `extensions/wikilinks.py:71 WikiLinksInlineProcessor.__init__`: the boundary includes a dict or set (self, pattern: str, config: dict[str, Any]).
- Wave 1, `inlinepatterns.py:235 Pattern.unescape`: substitutes placeholders from the stashed_nodes dict, whose values may be elements.
- Wave 1, `inlinepatterns.py:522 HtmlInlineProcessor.unescape`: recurses through the stash dict and the Markdown serializer.
- Wave 1, `inlinepatterns.py:1367 LinkInlineProcessor._findUnclosedLinks`: returns set[int] of codepoint indices.
- Wave 1, `inlinepatterns.py:1425 LinkInlineProcessor._findBracketEnds`: returns dict[int, int] of codepoint indices.
- Wave 1, `util.py:315 Registry.__contains__`: tests a dict by key or by value, taking str | T.

## Nothing to move: 12 nodes, 109 upstream lines

Abstract `pass` bodies and unconditional `return True`. I didn't count these as migrated, because there's no computation to move and claiming them would inflate the result.

- Wave 0, `blockprocessors.py:108 BlockProcessor.test`: an abstract pass body; there is no computation to move, and the dispatch that picks a subclass stays in Python.
- Wave 0, `blockprocessors.py:126 BlockProcessor.run`: an abstract pass body; there is no computation to move, and the dispatch that picks a subclass stays in Python.
- Wave 0, `blockprocessors.py:595 ReferenceProcessor.test`: returns True unconditionally; no computation to move.
- Wave 0, `blockprocessors.py:630 ParagraphProcessor.test`: returns True unconditionally; no computation to move.
- Wave 0, `extensions/abbr.py:151 AbbrBlockprocessor.test`: returns True unconditionally; no computation to move.
- Wave 0, `extensions/footnotes.py:317 FootnoteBlockProcessor.test`: returns True unconditionally; no computation to move.
- Wave 0, `extensions/md_in_html.py:324 MarkdownInHtmlProcessor.test`: returns True unconditionally; no computation to move.
- Wave 0, `inlinepatterns.py:218 Pattern.handleMatch`: an abstract pass body; there is no computation to move, and the dispatch that picks a subclass stays in Python.
- Wave 0, `inlinepatterns.py:280 InlineProcessor.handleMatch`: an abstract pass body; there is no computation to move, and the dispatch that picks a subclass stays in Python.
- Wave 0, `postprocessors.py:58 Postprocessor.run`: an abstract pass body; there is no computation to move, and the dispatch that picks a subclass stays in Python.
- Wave 0, `preprocessors.py:56 Preprocessor.run`: an abstract pass body; there is no computation to move, and the dispatch that picks a subclass stays in Python.
- Wave 0, `treeprocessors.py:65 Treeprocessor.run`: an abstract pass body; there is no computation to move, and the dispatch that picks a subclass stays in Python.

## No list type: 10 nodes, 243 upstream lines

This group is small, and it's where the real computation sits. `NormalizeWhitespace.run`, `TableProcessor._split` and `OListProcessor.get_items` are all text transforms whose only problem is `list[str]` at the boundary, so a list-of-strings type is the highest-value ABI work this pilot found.

- Wave 1, `blockprocessors.py:424 OListProcessor.get_items`: returns list[str] and mutates self.STARTSWITH.
- Wave 1, `core.py:315 Markdown.is_block_level`: tests membership in self.block_level_elements, a list[str] callers may append to, and takes Any.
- Wave 1, `extensions/__init__.py:85 Extension.getConfigInfo`: returns list[tuple[str, str]].
- Wave 1, `extensions/attr_list.py:49 _handle_key_value`: returns the list from str.split, and these four helpers are reached through a dispatch dict.
- Wave 1, `extensions/codehilite.py:43 parse_hl_lines`: returns list[int]; the ABI has fixed numeric slices, not a variable-length list return.
- Wave 1, `extensions/meta.py:63 MetaPreprocessor.run`: the boundary includes a list (self, lines: list[str] -> list[str]).
- Wave 1, `extensions/tables.py:158 TableProcessor._split`: returns list[str] from a 71-line row scanner; the computation fits, the return type does not.
- Wave 1, `extensions/toc.py:202 nest_toc_tokens`: builds and mutates nested lists and dicts.
- Wave 1, `postprocessors.py:95 RawHtmlPostprocessor.isblocklevel`: ends in self.md.is_block_level, so it needs the mutable block_level_elements list.
- Wave 1, `preprocessors.py:69 NormalizeWhitespace.run`: takes and returns list[str]; the joined transform itself is a good kernel, which makes this the clearest list[str] case.

## One return value only: 10 nodes, 85 upstream lines

`BlockProcessor.detab` is the clearest case, since it computes two strings in one pass and one `str-out` slot can't carry both. Multiple returns, or a second output buffer, would unlock it directly.

- Wave 0, `extensions/wikilinks.py:89 WikiLinksInlineProcessor._getMeta`: returns tuple[str, str, str] read from config and optional md.Meta.
- Wave 0, `treeprocessors.py:90 InlineProcessor.__makePlaceholder`: returns tuple[str, str] and reads len(self.stashed_nodes).
- Wave 1, `blockprocessors.py:85 BlockProcessor.detab`: returns tuple[str, str], the detabbed prefix and the remainder; one str-out slot cannot carry both.
- Wave 1, `extensions/attr_list.py:39 _handle_double_quote`: returns a (key, value) tuple, and these four helpers are reached through a dispatch dict.
- Wave 1, `extensions/attr_list.py:44 _handle_single_quote`: returns a (key, value) tuple, and these four helpers are reached through a dispatch dict.
- Wave 1, `extensions/attr_list.py:53 _handle_word`: returns tuple[str, str | None], and these four helpers are reached through a dispatch dict.
- Wave 1, `extensions/attr_list.py:75 get_attrs_and_remainder`: returns tuple[list[tuple[str, str | None]], str] from a regex finditer.
- Wave 1, `inlinepatterns.py:1500 ReferenceInlineProcessor.evalId`: returns tuple[str | None, int, bool] and reads self.md.references.
- Wave 1, `inlinepatterns.py:1530 ShortReferenceInlineProcessor.evalId`: returns tuple[str, int, bool], with Unicode lower on the text.
- Wave 1, `inlinepatterns.py:1550 ShortImageReferenceInlineProcessor.evalId`: returns tuple[str, int, bool], with Unicode lower on the text.

## Strings arrive as UTF-8 bytes, but Python indices count codepoints: 8 nodes, 118 upstream lines

The bridge passes UTF-8 bytes and doesn't tell the kernel the codepoint length, so a kernel can't honor a Python index without decoding the whole string first. Passing the codepoint length, or an index-mapping helper, would make these tractable.

- Wave 1, `htmlparser.py:124 _HTMLParser.parse_endtag`: takes a codepoint index and delegates to the stdlib HTMLParser.
- Wave 1, `htmlparser.py:134 _HTMLParser.parse_starttag`: takes and returns codepoint indices and delegates to the stdlib HTMLParser.
- Wave 1, `htmlparser.py:210 HTMLExtractor.line_offset`: returns and caches codepoint indices into self.rawdata, while the ABI passes UTF-8 bytes.
- Wave 1, `htmlparser.py:466 HTMLExtractor.check_for_whole_start_tag`: takes and returns codepoint indices and caches a set of them against rawdata identity.
- Wave 1, `inlinepatterns.py:421 BacktickInlineProcessor.find_code_spans`: takes a codepoint start index and returns tuple[int, int | None] of codepoint indices.
- Wave 1, `inlinepatterns.py:930 DelimiterProcessor.is_break`: takes codepoint start and end indices and tests a set of placeholder ids.
- Wave 1, `inlinepatterns.py:1354 LinkInlineProcessor._isLinkScanned`: compares codepoint lengths and caches the data string by identity.
- Wave 1, `treeprocessors.py:96 InlineProcessor.__findPlaceholder`: returns tuple[str | None, int] where the int is a codepoint index.

## The host itself is the work: 7 nodes, 119 upstream lines

Frames, recursion limits, entry points, files and an optional C library. These belong in Python.

- Wave 0, `test_tools.py:112 recursionlimit.__enter__`: calls sys.setrecursionlimit.
- Wave 0, `test_tools.py:115 recursionlimit.__exit__`: calls sys.setrecursionlimit with exception triple arguments.
- Wave 0, `test_tools.py:129 _normalize_whitespace`: calls the optional tidylib C library.
- Wave 0, `util.py:104 get_installed_extensions`: reads importlib.metadata entry points under lru_cache.
- Wave 0, `util.py:166 _get_stack_depth`: walks CPython frames with sys._getframe.
- Wave 1, `__main__.py:45 parse_options`: optparse, file reading and YAML/JSON config, returning a tuple with a dict.
- Wave 1, `util.py:177 nearing_recursion_limit`: reads sys.getrecursionlimit and the live stack depth.

## Abandoned, although the ABI could express it: 4 nodes, 30 upstream lines

I could have written these, and I chose not to. Each one says why.

- Wave 0, `postprocessors.py:105 RawHtmlPostprocessor.stash_to_string`: expressible for str, but the body is str(text), and a copy through str-out would change subclass handling for no computation.
- Wave 1, `extensions/toc.py:123 unescape`: expressible in principle, but it builds an UnescapeTreeprocessor whose RE uses Unicode \d, so a kernel would need the Unicode digit table for a call the toc path makes on headings only.
- Wave 1, `extensions/toc.py:129 strip_tags`: expressible in principle; I abandoned it because HTML_RE is the inline HTML pattern with quoted attributes, and hand-writing it risks silent divergence on headings.
- Wave 1, `inlinepatterns.py:541 HtmlInlineProcessor.backslash_unescape`: the regex comes from self.md.treeprocessors at runtime and uses Unicode \d; hard-coding today's pattern would break an extension that replaces that processor.

## The error channel carries a code, and there is no iterator: 3 nodes, 28 upstream lines

A formatted message, a class name, and a generator. The `err-i64` channel carries a code and a fixed exception type.

- Wave 0, `extensions/__init__.py:132 Extension.extendMarkdown`: its whole body raises NotImplementedError naming the subclass; the error channel carries a code, not a formatted message or a class.
- Wave 0, `serializers.py:80 _raise_serialization_error`: raises TypeError with a repr and a type name; the err channel has neither.
- Wave 1, `extensions/toc.py:296 TocTreeprocessor.iterparent`: a generator yielding element pairs; the ABI has no iterator.

## No Unicode database: 2 nodes, 17 upstream lines

`slugify` needs NFKD plus Unicode word, space and case tables. Hand-carrying those tables in a kernel would be a maintenance liability.

- Wave 0, `test_tools.py:81 TestCase.dedent`: textwrap.dedent plus str.strip over arbitrary Unicode, in shipped test tooling rather than the converter.
- Wave 1, `extensions/toc.py:40 slugify`: unicodedata.normalize NFKD plus Unicode \w, \s and lower.

## No untyped or union value: 1 nodes, 5 upstream lines

One node takes `object` and tests its class.

- Wave 0, `treeprocessors.py:48 isString`: takes object and tests isinstance against AtomicString; the ABI cannot receive an arbitrary object.
