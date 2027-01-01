(migrate-slice
  (name "diff_kernels")
  (target python)
  (mode alien-s)
  (source "diff_kernels.als")
  (host-module "diff_kernels")
  (fallback-env "ALIEN_MIGRATE_FALLBACK")
  (opt "-O2")
  (verify-ir t)
  (allow-fp-simd t)
  (exports
    (fn "common_prefix"
      (c-name "common_prefix")
      (params (a str) (b str))
      (return i64))
    (fn "common_suffix"
      (c-name "common_suffix")
      (params (a str) (b str))
      (return i64))
    (fn "common_overlap"
      (c-name "common_overlap")
      (params (a str) (b str))
      (return (tuple Result (n i64))))
    (fn "half_match"
      (c-name "half_match")
      (params (a str) (b str))
      (return (optional (tuple Half (a1 str) (a2 str) (b1 str) (b2 str) (mid str)))))
    (fn "cleanup_merge"
      (c-name "cleanup_merge")
      (params (diffs (tuple-list Diff (op i64) (text str))))
      (return (tuple-list Diff (op i64) (text str))))
    (fn "cleanup_semantic"
      (c-name "cleanup_semantic")
      (params (diffs (tuple-list Diff (op i64) (text str))) (classes bytes))
      (return (tuple-list Diff (op i64) (text str))))
    (fn "cleanup_lossless"
      (c-name "cleanup_lossless")
      (params (diffs (tuple-list Diff (op i64) (text str))) (classes bytes))
      (return (tuple-list Diff (op i64) (text str))))
    (fn "cleanup_efficiency"
      (c-name "cleanup_efficiency")
      (params (diffs (tuple-list Diff (op i64) (text str))) (cost i64))
      (return (tuple-list Diff (op i64) (text str))))
    (fn "x_index"
      (c-name "x_index")
      (params (diffs (tuple-list Diff (op i64) (text str))) (loc i64))
      (return (optional i64)))
    (fn "levenshtein"
      (c-name "levenshtein")
      (params (diffs (tuple-list Diff (op i64) (text str))))
      (return (optional i64)))
    (fn "text1"
      (c-name "text1")
      (params (diffs (tuple-list Diff (op i64) (text str))))
      (return (optional str)))
    (fn "text2"
      (c-name "text2")
      (params (diffs (tuple-list Diff (op i64) (text str))))
      (return (optional str)))
    (fn "pretty_html"
      (c-name "pretty_html")
      (params (diffs (tuple-list Diff (op i64) (text str))))
      (return str-out))
    (fn "match_bitap"
      (c-name "match_bitap")
      (params (text str) (pattern str) (loc i64) (threshold f64) (dist f64))
      (return (tuple Result (n i64))))
    (fn "diff_main_kernel"
      (c-name "diff_main_kernel")
      (params (a str) (b str) (classes bytes) (check i64) (half i64)
              (budget i64) (bmode i64))
      (return (tuple-list Diff (op i64) (text str))))
    (fn "diff_bisect_kernel"
      (c-name "diff_bisect_kernel")
      (params (a str) (b str) (classes bytes) (half i64)
              (budget i64) (bmode i64))
      (return (tuple-list Diff (op i64) (text str))))))
