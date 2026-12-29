;;; examples/escape_html_pilot/escape_html_node.als -- Zero-C Pure Typed Alien-S Node-API v8 bridge
;;; for component/escape-html (Express.js HTML escaper). Reuses the --verify-ir certified
;;; html_escape.als kernel over exact UTF-16 code units (preserving lone surrogates) and exact JS
;;; '' + value default-hint coercion, with zero C, zero node_api.h, zero node-gyp.

(extern-c eh_get_cb ((env i64) (info i64) (argc (ptr i64 mut)) (argv (ptr u64 mut)) (thisp i64) (data i64)) -> i32 "napi_get_cb_info")
(extern-c eh_get_undef ((env i64) (out (ptr i64 mut))) -> i32 "napi_get_undefined")
(extern-c eh_typeof ((env i64) (val i64) (out (ptr i32 mut))) -> i32 "napi_typeof")
(extern-c eh_mk_utf8 ((env i64) (buf (ptr u8)) (n i64) (out (ptr i64 mut))) -> i32 "napi_create_string_utf8")
(extern-c eh_run_script ((env i64) (script i64) (out (ptr i64 mut))) -> i32 "napi_run_script")
(extern-c eh_call_fn ((env i64) (recv i64) (func i64) (argc i64) (argv (ptr u64)) (out (ptr i64 mut))) -> i32 "napi_call_function")
(extern-c eh_mk_ref ((env i64) (val i64) (rcnt i32) (out (ptr i64 mut))) -> i32 "napi_create_reference")
(extern-c eh_get_ref ((env i64) (ref i64) (out (ptr i64 mut))) -> i32 "napi_get_reference_value")
(extern-c eh_del_ref ((env i64) (ref i64)) -> i32 "napi_delete_reference")
(extern-c eh_set_inst ((env i64) (data i64) (fin i64) (hint i64)) -> i32 "napi_set_instance_data")
(extern-c eh_get_inst ((env i64) (out (ptr i64 mut))) -> i32 "napi_get_instance_data")
(extern-c eh_get_utf16 ((env i64) (val i64) (buf (ptr u8 mut)) (bsz i64) (out (ptr i64 mut))) -> i32 "napi_get_value_string_utf16")
(extern-c eh_mk_utf16 ((env i64) (buf (ptr u8)) (n i64) (out (ptr i64 mut))) -> i32 "napi_create_string_utf16")
(extern-c eh_throw_err ((env i64) (code i64) (msg (ptr u8))) -> i32 "napi_throw_error")
(extern-c eh_malloc ((n i64)) -> (ptr void mut) "malloc")
(extern-c eh_free ((p (ptr void mut))) -> void "free")

(extern-c eh_u16_len ((src (ptr u8)) (nbytes i64) (qstyle i64)) -> i64 "html_escape_utf16_len")
(extern-c eh_u16_write ((src (ptr u8)) (nbytes i64) (dst (ptr u8 mut)) (dbytes i64) (qstyle i64)) -> i64 "html_escape_utf16_write")

(const-cstr eh_e_oom "out of memory in escapeHtml")
(const-cstr eh_js_coerce "(function(x){return ''+x;})")

;; Finalizes the per-environment napi_ref to the JS '' + x coercer when a Node env exits.
(def- eh_fin_coercer ((env i64) (data i64) (hint i64)) -> void
  (if (!= data 0) (eh_del_ref env data)))

(static-data eh_g_fin (c-struct EhFin (fin c-ptr)) ((leaf-addr eh_fin_coercer)) :ro)

;; Coerces a non-string JS value using exact JS `'' + value` (default ToPrimitive hint, per-env cached).
(def- eh-coerce-default ((env i64) (val i64)) -> i64
  (alloca-fixed box (array i64 4) :align 8
    (ptr-put-i64! box 0 0)
    (let ((fn-val i64 0))
      (if (and (= (eh_get_inst env box) 0) (!= (ptr-load-i64 box 0) 0))
        (if (= (eh_get_ref env (ptr-load-i64 box 0) box) 0)
          (set! fn-val (ptr-load-i64 box 0))))
      (if (= fn-val 0)
        (progn
          (if (!= (eh_mk_utf8 env eh_js_coerce 27 box) 0) (return 0))
          (if (!= (eh_run_script env (ptr-load-i64 box 0) box) 0) (return 0))
          (set! fn-val (ptr-load-i64 box 0))
          (if (= (eh_mk_ref env fn-val 1 box) 0)
            (eh_set_inst env (ptr-load-i64 box 0) (load-u64 eh_g_fin 0) 0))))
      (if (!= (eh_get_undef env box) 0) (return 0))
      (let ((undef-v i64 (ptr-load-i64 box 0)))
        (alloca-fixed av (array u64 1) :align 8
          (ptr-put-u64! av 0 val)
          (if (!= (eh_call_fn env undef-v fn-val 1 av box) 0) (return 0))
          (return (ptr-load-i64 box 0)))))))

;; Escapes <= 256 UTF-16 code units in sbuf into stack obuf without zeroing obuf on clean inputs.
(def- eh-write-small ((env i64) (sbuf (ptr u8) :borrowed) (nu i64) (out-u i64)) -> i64
  (alloca-fixed obuf (array u8 3100) :align 8
    (alloca-fixed res (array i64 1) :align 8
      (let ((w i64 (eh_u16_write sbuf (* nu 2) obuf (* out-u 2) 1)))
        (if (< w 0) (return 0))
        (if (!= (eh_mk_utf16 env obuf w res) 0) (return 0))
        (return (ptr-load-i64 res 0))))))

;; Escapes UTF-16 input in stack buffer sbuf (<= 256 code units) with zero obuf zeroing on clean strings.
(def- eh-escape-small ((env i64) (str-val i64) (nu i64)) -> i64
  (alloca-fixed sbuf (array u8 520) :align 8
    (alloca-fixed rlen (array i64 1) :align 8
      (if (!= (eh_get_utf16 env str-val sbuf (+ nu 1) rlen) 0) (return 0))
      (let ((out-u i64 (eh_u16_len sbuf (* nu 2) 1)))
        (if (= out-u nu) (return str-val))
        (return (call-leaf eh-write-small env sbuf nu out-u))))))

;; Escapes arbitrarily large UTF-16 strings (> 256 code units) using heap buffers with clean free on every exit.
(def- eh-escape-large ((env i64) (str-val i64) (nu i64)) -> i64
  (let ((in-buf (ptr u8 mut) (ptr-cast (eh_malloc (* (+ nu 1) 2)) (ptr u8 mut))))
    (if (ptr-null? in-buf) (progn (eh_throw_err env 0 eh_e_oom) (return 0)))
    (alloca-fixed rlen (array i64 1) :align 8
      (if (!= (eh_get_utf16 env str-val in-buf (+ nu 1) rlen) 0)
        (progn (eh_free (ptr-cast in-buf (ptr void mut))) (return 0)))
      (let ((out-u i64 (eh_u16_len in-buf (* nu 2) 1)))
        (if (= out-u nu)
          (progn (eh_free (ptr-cast in-buf (ptr void mut))) (return str-val)))
        (let ((out-buf (ptr u8 mut) (ptr-cast (eh_malloc (* (+ out-u 1) 2)) (ptr u8 mut))))
          (if (ptr-null? out-buf)
            (progn (eh_free (ptr-cast in-buf (ptr void mut))) (eh_throw_err env 0 eh_e_oom) (return 0)))
          (let ((w i64 (eh_u16_write in-buf (* nu 2) out-buf (* out-u 2) 1)))
            (eh_free (ptr-cast in-buf (ptr void mut)))
            (if (< w 0) (progn (eh_free (ptr-cast out-buf (ptr void mut))) (return 0)))
            (alloca-fixed res (array i64 1) :align 8
              (let ((rc i32 (eh_mk_utf16 env out-buf w res)))
                (eh_free (ptr-cast out-buf (ptr void mut)))
                (if (!= rc 0) (return 0))
                (return (ptr-load-i64 res 0))))))))))

;; Node-API callback entrypoint for escapeHtml(value) matching component/escape-html semantics.
(def am_napifn_escape_html ((env i64) (info i64)) -> i64
  (attrs (link-name "am_napifn_escape_html"))
  (alloca-fixed argc (array i64 1) :align 8
    (alloca-fixed argv (array u64 1) :align 8
      (alloca-fixed ty (array i32 1) :align 4
        (alloca-fixed sv (array i64 1) :align 8
          (alloca-fixed slen-b (array i64 1) :align 8
            (ptr-put-i64! argc 0 1)
            (if (!= (eh_get_cb env info argc argv 0 0) 0) (return 0))
            (let ((raw-v i64 0))
              (if (= (ptr-load-i64 argc 0) 0)
                (progn
                  (if (!= (eh_get_undef env sv) 0) (return 0))
                  (set! raw-v (ptr-load-i64 sv 0)))
                (set! raw-v (ptr-load-u64 argv 0)))
              (if (!= (eh_typeof env raw-v ty) 0) (return 0))
              (let ((str-v i64 raw-v))
                (if (!= (ptr-load-i32 ty 0) 4)
                  (progn
                    (set! str-v (call-leaf eh-coerce-default env raw-v))
                    (if (= str-v 0) (return 0))))
                (if (!= (eh_get_utf16 env str-v (null-ptr (ptr u8 mut)) 0 slen-b) 0) (return 0))
                (let ((nu i64 (ptr-load-i64 slen-b 0)))
                  (if (= nu 0) (return str-v))
                  (if (<= nu 256)
                    (return (call-leaf eh-escape-small env str-v nu))
                    (return (call-leaf eh-escape-large env str-v nu))))))))))))
