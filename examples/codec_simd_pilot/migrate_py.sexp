(migrate-slice
  (name "codec_simd_py")
  (target python)
  (mode alien-s)
  (source "codec_simd.als")
  (host-module "codec_simd_py")
  (fallback-env "CODEC_SIMD_FALLBACK")
  (opt "-O2")
  (verify-ir t)
  (allow-fp-simd t)
  (exports
    (fn "b64_encode"
      (c-name "b64_encode")
      (params (src bytes))
      (return str-out)
      (gil-release t))
    (fn "b64_decode"
      (c-name "b64_decode")
      (params (src str))
      (return bytes-out)
      (gil-release t))
    (fn "url_percent_encode"
      (c-name "url_percent_encode")
      (params (src bytes))
      (return str-out)
      (gil-release t))))
