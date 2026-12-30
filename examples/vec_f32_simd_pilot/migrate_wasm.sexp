(migrate-slice
  (name "vec_f32_wasm")
  (target wasm)
  (mode alien-s)
  (source "vec_f32.als")
  (allow-fp-simd t)
  (verify-ir t)
  (opt "-O2")
  (exports
    (fn "cosine_sim_f32"
      (c-name "cosine_sim_f32")
      (params (a f32-slice) (b f32-slice))
      (return f32)
      (doc "Single-pass v128 f32x4 SIMD cosine similarity over two float32 embeddings."))
    (fn "saxpy_f32"
      (c-name "saxpy_f32")
      (params (alpha f32) (x f32-slice) (y mut-f32-slice))
      (return err-i64)
      (err-exc "ValueError")
      (doc "Single-pass v128 f32x4 SIMD in-place SAXPY (y += alpha * x)."))
    (fn "quantize_u8_f32"
      (c-name "quantize_u8_f32")
      (params (src f32-slice) (out mut-bytes) (scale f32) (zp i32))
      (return u32)
      (doc "v128 f32x4 SIMD asymmetric float32-to-uint8 embedding quantizer."))))
