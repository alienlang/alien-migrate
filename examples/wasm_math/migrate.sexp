(migrate-slice
  (name "wasm_math")
  (target wasm)
  (mode alien-s)
  (source "../math_stats/stats_s.als")
  (host-module "wasm_math")
  (allow-fp-simd t)
  (opt "-O2")
  (verify-ir t)
  (exports
    (fn "sum_bytes"
      (c-name "sum_bytes")
      (params (buf bytes))
      (return i64)
      (doc "Sum all bytes in a Uint8Array via zero-C Wasm32 SIMD128."))
    (fn "count_byte"
      (c-name "count_byte")
      (params (buf bytes) (target i64))
      (return i64)
      (doc "Count occurrences of target byte via zero-C Wasm32 SIMD128."))
    (fn "dot_f64"
      (c-name "dot_f64")
      (params (a f64-slice) (b f64-slice))
      (return f64)
      (doc "Bit-exact IEEE-754 dot product over Float64Array in Wasm32."))
    (fn "saxpy_inplace"
      (c-name "saxpy_inplace")
      (params (alpha f64) (x f64-slice) (y mut-f64-slice))
      (return i64)
      (doc "In-place y[i] = alpha * x[i] + y[i] over Float64Array in Wasm32."))))
