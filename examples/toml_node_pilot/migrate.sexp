(migrate-slice
  (name "toml_node_alien")
  (target node)
  (mode alien-s)
  (source "../tomli_pilot/tomli_tape.als")
  (host-module "toml_node_alien")
  (fallback-env "ALIEN_MIGRATE_FALLBACK")
  (opt "-O2")
  (verify-ir t)
  (allow-fp-simd t)
  (als-extra "toml_node_materializer.als")
  (exports
    (fn "lex_toml_tape"
      (c-name "lex_toml_tape")
      (params (src bytes) (tape mut-bytes) (stk mut-bytes))
      (return i64)
      (doc "Lex a full UTF-8 TOML document into a flat 16-byte event tape with zero GC."))
    (fn "tomlToJson"
      (c-name "lex_toml_tape")
      (custom-als "am_napifn_toml_parse_fast")
      (params (src str))
      (return i64)
      (ts-sig "(src: string | Uint8Array): string | null")
      (doc "Coalesced single-crossing TOML 1.0/1.1 parser sharing tomli_tape.als. Returns plain JSON string, or 0x01-prefixed JSON when datetimes (__am_d) or inf/nan (__am_f) sentinels require host revival, or null on fallback/error."))))
