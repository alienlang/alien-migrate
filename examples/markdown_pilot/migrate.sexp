(migrate-slice
  (name "markdown_kernels")
  (target python)
  (mode alien-s)
  (source "markdown_kernels.als")
  (host-module "markdown_kernels")
  (fallback-env "ALIEN_MIGRATE_FALLBACK")
  (opt "-O2")
  (verify-ir t)
  (allow-fp-simd t)
  (exports
    (fn "escape_cdata_ser"
      (c-name "escape_cdata_ser")
      (params (src str))
      (return str-out))
    (fn "escape_attrib"
      (c-name "escape_attrib")
      (params (src str))
      (return str-out))
    (fn "escape_attrib_html"
      (c-name "escape_attrib_html")
      (params (src str))
      (return str-out))
    (fn "escape_cdata_toc"
      (c-name "escape_cdata_toc")
      (params (src str))
      (return str-out))
    (fn "code_escape"
      (c-name "code_escape")
      (params (src str))
      (return str-out))
    (fn "fenced_escape"
      (c-name "fenced_escape")
      (params (src str))
      (return str-out))
    (fn "code_unescape"
      (c-name "code_unescape")
      (params (src str))
      (return str-out))
    (fn "footnote_post"
      (c-name "footnote_post")
      (params (src str) (backlink str))
      (return str-out))
    (fn "and_substitute"
      (c-name "and_substitute")
      (params (src str))
      (return str-out))
    (fn "build_url"
      (c-name "build_url")
      (params (label str))
      (return str-out))
    (fn "dequote"
      (c-name "dequote")
      (params (src str))
      (return str-out))
    (fn "loose_detab"
      (c-name "loose_detab")
      (params (src str) (width i64))
      (return str-out))
    (fn "footnote_detab"
      (c-name "footnote_detab")
      (params (src str))
      (return str-out))
    (fn "blockquote_clean"
      (c-name "blockquote_clean")
      (params (src str))
      (return str-out))
    (fn "sanitize_name"
      (c-name "sanitize_name")
      (params (src str))
      (return str-out))
    (fn "codeblock_test"
      (c-name "codeblock_test")
      (params (src str) (width i64))
      (return bool))
    (fn "emptyblock_test"
      (c-name "emptyblock_test")
      (params (src str))
      (return bool))
    (fn "setext_test"
      (c-name "setext_test")
      (params (src str))
      (return bool))
    (fn "hashheader_test"
      (c-name "hashheader_test")
      (params (src str))
      (return bool))
    (fn "isheader"
      (c-name "isheader")
      (params (tag str))
      (return bool))
    (fn "set_level_tag"
      (c-name "set_level_tag")
      (params (tag str) (base i64))
      (return str-out))
    (fn "get_placeholder"
      (c-name "get_placeholder")
      (params (key i64))
      (return str-out))
    (fn "get_version"
      (c-name "get_version")
      (params (a i64) (b i64) (c i64) (kind i64) (d i64))
      (return str-out))
    (fn "rule_of_3"
      (c-name "rule_of_3")
      (params (opener i64) (closer i64))
      (return bool))
    (fn "is_blocked"
      (c-name "is_blocked")
      (params (opener_amb i64) (opener_len i64) (closer i64) (ambiguous i64))
      (return bool))
    (fn "parse_bool"
      (c-name "parse_bool")
      (params (src str) (fail i64) (preserve i64))
      (return i64))
    (fn "block_detab"
      (c-name "block_detab")
      (params (src str) (width i64))
      (return (pair str-out str-out)))
    (fn "table_split"
      (c-name "table_split")
      (params (src str))
      (return str-list-out))
    (fn "get_items"
      (c-name "get_items")
      (params (src str) (tab i64) (ol i64))
      (return (record-list Item (text str) (starts (optional str)))))
    (fn "attrs_and_remainder"
      (c-name "attrs_and_remainder")
      (params (src str))
      (return (record-list Attr (key (optional str)) (value (optional str)) (kind i64))))
    (fn "simple_text_inline"
      (c-name "simple_text_inline")
      (params (m match))
      (return (record Handle (ok bool) (text (optional str)) (start i64) (end i64))))
    (fn "simple_text_pattern"
      (c-name "simple_text_pattern")
      (params (m match))
      (return (record Handle (ok bool) (text (optional str)) (start i64) (end i64))))
    (fn "escape_inline"
      (c-name "escape_inline")
      (params (m match) (chars str-list))
      (return (record Handle (ok bool) (text (optional str)) (start i64) (end i64))))
    (fn "unescape_match"
      (c-name "unescape_match")
      (params (m match))
      (return (record Handle (ok bool) (text (optional str)) (start i64) (end i64))))
    (fn "find_placeholder"
      (c-name "find_placeholder")
      (params (m match) (index i64))
      (return (record Handle (ok bool) (text (optional str)) (start i64) (end i64))))
    (fn "is_break"
      (c-name "is_break")
      (params (src substr) (breaks str-list))
      (return bool))
    (fn "make_placeholder"
      (c-name "make_placeholder")
      (params (count i64))
      (return (pair str-out str-out)))
    (fn "normalize_whitespace"
      (c-name "normalize_whitespace")
      (params (lines str-list) (tab i64))
      (return str-list-out))) )
