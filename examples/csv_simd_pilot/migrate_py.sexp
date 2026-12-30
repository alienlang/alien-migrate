(migrate-slice
  (name "csv_simd_py")
  (target python)
  (mode alien-s)
  (source "csv_tape.als")
  (host-module "csv_simd_py")
  (fallback-env "ALIEN_MIGRATE_FALLBACK")
  (allow-fp-simd t)
  (opt "-O2")
  (verify-ir t)
  (exports
    (fn "csv_scan_tape"
      (c-name "csv_scan_tape")
      (params (src bytes) (out mut-bytes))
      (return i64)
      (doc "Scan RFC-4180 CSV into a flat 2-i64-per-field tape via portable v128 SIMD."))
    (fn "csv_count_rows"
      (c-name "csv_count_rows")
      (params (src bytes))
      (return i64)
      (gil-release t)
      (doc "Count logical RFC-4180 CSV rows in one GIL-free v128 SIMD pass."))
    (fn "csv_sum_col_i64"
      (c-name "csv_sum_col_i64")
      (params (src bytes) (col_idx i64) (out_sum mut-bytes))
      (return i64)
      (doc "Sum integer column col_idx into 8-byte little-endian out_sum; returns 0 or negative error code."))))
