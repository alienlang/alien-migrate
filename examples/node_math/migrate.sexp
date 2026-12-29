(migrate-slice
  (name "node_math")
  (target node)
  (mode alien-s)
  (source "../math_stats/stats_s.als")
  (host-module "node_math")
  (fallback-env "ALIEN_MIGRATE_FALLBACK")
  (allow-fp-simd t)
  (opt "-O2")
  (verify-ir t)
  (exports
    (fn "sum_bytes"
      (c-name "sum_bytes")
      (params (buf bytes))
      (return i64)
      (doc "Sum all unsigned byte values in a Buffer or Uint8Array."))
    (fn "count_byte"
      (c-name "count_byte")
      (params (buf bytes) (target i64))
      (return i64)
      (doc "Count occurrences of target byte in a Buffer or Uint8Array."))
    (fn "dot_f64"
      (c-name "dot_f64")
      (params (a f64-slice) (b f64-slice))
      (return f64)
      (doc "Compute dot product over two zero-copy Float64Array views."))
    (fn "saxpy_inplace"
      (c-name "saxpy_inplace")
      (params (alpha f64) (x f64-slice) (y mut-f64-slice))
      (return err-i64)
      (err-exc "ValueError")
      (doc "Compute y[i] += alpha * x[i] in-place over zero-copy Float64Array views."))))
