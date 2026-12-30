(migrate-slice
  (name "wasm_escape")
  (target wasm)
  (mode alien-s)
  (source "../markupsafe_pilot/html_escape.als")
  (host-module "wasm_escape")
  (allow-fp-simd t)
  (opt "-O2")
  (verify-ir t)
  (exports
    (fn "html_escape_len"
      (c-name "html_escape_len")
      (params (src bytes) (quote_style i64))
      (return i64)
      (doc "Compute escaped UTF-8 HTML length using branchless Wasm32 SIMD128."))
    (fn "html_escape_write"
      (c-name "html_escape_write")
      (params (src bytes) (dst mut-bytes) (quote_style i64))
      (return i64)
      (doc "Single-pass HTML entity escape into a Uint8Array using Wasm32 SIMD128."))))
