(migrate-slice
  (name "escape_html_alien")
  (target node)
  (mode alien-s)
  (source "../markupsafe_pilot/html_escape.als")
  (host-module "escape_html_alien")
  (fallback-env "ALIEN_MIGRATE_FALLBACK")
  (opt "-O2")
  (verify-ir t)
  (allow-fp-simd t)
  (als-extra "escape_html_node.als")
  (exports
    (fn "html_escape_len"
      (c-name "html_escape_len")
      (params (src bytes) (quote_style i64))
      (return i64)
      (doc "Compute escaped UTF-8 length using branchless table sum."))
    (fn "escapeHtml"
      (c-name "html_escape_len")
      (custom-als "am_napifn_escape_html")
      (params (str str))
      (return i64)
      (ts-sig "(str: unknown): string")
      (doc "Drop-in zero-C Node-API replacement for component/escape-html."))))
