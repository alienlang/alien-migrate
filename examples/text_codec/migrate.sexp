(migrate-slice
  (name "text_codec")
  (target python)
  (mode alien-lib)
  (source "codec.aln")
  (host-module "text_codec")
  (fallback-env "ALIEN_MIGRATE_FALLBACK")
  (opt "-O2")
  (exports
    (fn "count_lines_view"
      (c-name "count_lines_view")
      (params (buf bytes))
      (return i64)
      (gil-release t)
      (doc "Count newline bytes in a buffer using a zero-copy c-bytes-view."))
    (fn "hash_bytes_view"
      (c-name "hash_bytes_view")
      (params (buf bytes))
      (return i64)
      (gil-release t)
      (doc "Compute a deterministic 60-bit hash over a borrowed byte buffer."))
    (fn "clamp_val"
      (c-name "clamp_val")
      (params (x int) (lo int) (hi int))
      (return int)
      (gil-release nil)
      (doc "Clamp x into [lo, hi], raising RuntimeError when lo > hi."))))
