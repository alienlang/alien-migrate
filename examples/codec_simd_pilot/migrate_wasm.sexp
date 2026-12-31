(migrate-slice
  (name "codec_simd_wasm")
  (target wasm)
  (mode alien-s)
  (source "codec_simd.als")
  (host-module "codec_simd_wasm")
  (opt "-O2")
  (verify-ir t)
  (allow-fp-simd t)
  (exports
    (fn "b64_encode"
      (c-name "b64_encode")
      (params (src bytes))
      (return str-out))
    (fn "b64_decode"
      (c-name "b64_decode")
      (params (src str))
      (return bytes-out))
    (fn "url_percent_encode"
      (c-name "url_percent_encode")
      (params (src bytes))
      (return str-out))))
