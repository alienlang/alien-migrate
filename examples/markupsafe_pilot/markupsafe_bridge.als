;;; examples/markupsafe_pilot/markupsafe_bridge.als -- Zero-C Pure Typed Alien-S CPython abi3 bridge
;;; for pallets/markupsafe (_escape_inner). Returns the input str unchanged (zero alloc) when clean,
;;; and uses a 1 KiB stack fast path (PyMem_RawMalloc overflow) when escaping entities.

(extern-c ms_malloc ((n i64)) -> (ptr void mut) "PyMem_RawMalloc")
(extern-c ms_free ((p (ptr void mut))) -> void "PyMem_RawFree")
(extern-c ms_inc_ref ((o i64)) -> void "Py_IncRef")
(extern-c ms_dec_ref ((o i64)) -> void "Py_DecRef")
(extern-c ms_err_clear () -> void "PyErr_Clear")
(extern-c ms_err_set_s ((exc i64) (msg (ptr u8))) -> void "PyErr_SetString")
(extern-c ms_err_nomem () -> i64 "PyErr_NoMemory")
(extern-c ms_err_matches ((exc i64)) -> i32 "PyErr_ExceptionMatches")
(extern-c ms_type_subtype ((a i64) (b i64)) -> i32 "PyType_IsSubtype")
(extern-c ms_uni_utf8 ((o i64) (out (ptr i64 mut))) -> i64 "PyUnicode_AsUTF8AndSize")
(extern-c ms_uni_decode ((s (ptr u8)) (n i64) (errs i64)) -> i64 "PyUnicode_DecodeUTF8")
(extern-c ms_uni_from ((s i64) (n i64)) -> i64 "PyUnicode_FromStringAndSize")
(extern-c ms_uni_replace ((s i64) (old i64) (new i64) (cnt i64)) -> i64 "PyUnicode_Replace")
(extern-c ms_uni_len ((s i64)) -> i64 "PyUnicode_GetLength")
(extern-c ms_uni_find_char ((s i64) (ch i32) (start i64) (end i64) (dir i32)) -> i64 "PyUnicode_FindChar")

(extern-c ms_escape_len ((src i64) (slen i64) (qstyle i64)) -> i64 "html_escape_len")
(extern-c ms_escape_write ((src i64) (slen i64) (dst (ptr u8 mut)) (dlen i64) (qstyle i64)) -> i64 "html_escape_write")

(extern-data ms_exc_type "PyExc_TypeError")
(extern-data ms_exc_uenc "PyExc_UnicodeEncodeError")
(extern-data ms_ty_unicode "PyUnicode_Type")

(const-cstr ms_e_argc "escape_inner(s) takes exactly 1 argument")
(const-cstr ms_e_str "expected str for parameter 's'")
(const-cstr ms_c_amp "&")
(const-cstr ms_c_amp_r "&amp;")
(const-cstr ms_c_gt ">")
(const-cstr ms_c_gt_r "&gt;")
(const-cstr ms_c_lt "<")
(const-cstr ms_c_lt_r "&lt;")
(const-cstr ms_c_sq "'")
(const-cstr ms_c_sq_r "&#39;")
(const-cstr ms_c_dq "\"")
(const-cstr ms_c_dq_r "&#34;")

;; Loads PyExc_* object pointer from extern-data symbol address.
(def- ms-load-exc ((sym-addr i64)) -> i64
  (let ((es (slice u8) (slice-from-addr sym-addr 8)))
    (return (load-u64 es 0))))

;; Checks whether o is an exact str or str subclass.
(def- ms-is-unicode ((o i64)) -> i64
  (let ((os (slice u8) (slice-from-addr o 16)))
    (let ((tp i64 (load-u64 os 8)))
      (if (= tp (extern-addr ms_ty_unicode)) (return 1))
      (if (!= (ms_type_subtype tp (extern-addr ms_ty_unicode)) 0) (return 1))
      (return 0))))

;; Replaces one ASCII single-char entity in a lone-surrogate str via CPython PyUnicode_Replace.
(def- ms-replace-one ((cur i64) (old-s (slice u8)) (new-s (slice u8)) (new-len i64)) -> i64
  (let ((o-obj i64 (ms_uni_decode old-s 1 0))
        (n-obj i64 (ms_uni_decode new-s new-len 0)))
    (if (or (= o-obj 0) (= n-obj 0))
      (progn
        (if (!= o-obj 0) (ms_dec_ref o-obj))
        (if (!= n-obj 0) (ms_dec_ref n-obj))
        (return 0)))
    (let ((res i64 (ms_uni_replace cur o-obj n-obj -1)))
      (ms_dec_ref o-obj)
      (ms_dec_ref n-obj)
      (return res))))

;; Fallback path for lone-surrogate Python str objects (preserves subclass identity when clean).
(def- ms-escape-surrogate ((s-obj i64)) -> i64
  (let ((n i64 (ms_uni_len s-obj)))
    (if (< n 0) (return 0))
    (let ((f1 i64 (ms_uni_find_char s-obj 38 0 n 1))
          (f2 i64 (ms_uni_find_char s-obj 62 0 n 1))
          (f3 i64 (ms_uni_find_char s-obj 60 0 n 1))
          (f4 i64 (ms_uni_find_char s-obj 39 0 n 1))
          (f5 i64 (ms_uni_find_char s-obj 34 0 n 1)))
      (if (or (= f1 -2) (= f2 -2) (= f3 -2) (= f4 -2) (= f5 -2)) (return 0))
      (if (and (= f1 -1) (= f2 -1) (= f3 -1) (= f4 -1) (= f5 -1))
        (progn (ms_inc_ref s-obj) (return s-obj)))))
  (let ((r1 i64 (call-leaf ms-replace-one s-obj ms_c_amp ms_c_amp_r 5)))
    (if (= r1 0) (return 0))
    (let ((r2 i64 (call-leaf ms-replace-one r1 ms_c_gt ms_c_gt_r 4)))
      (ms_dec_ref r1)
      (if (= r2 0) (return 0))
      (let ((r3 i64 (call-leaf ms-replace-one r2 ms_c_lt ms_c_lt_r 4)))
        (ms_dec_ref r2)
        (if (= r3 0) (return 0))
        (let ((r4 i64 (call-leaf ms-replace-one r3 ms_c_sq ms_c_sq_r 5)))
          (ms_dec_ref r3)
          (if (= r4 0) (return 0))
          (let ((r5 i64 (call-leaf ms-replace-one r4 ms_c_dq ms_c_dq_r 5)))
            (ms_dec_ref r4)
            (return r5)))))))

;; Escapes a small string (<= 256 output bytes) on the stack without zeroing stack space on clean inputs.
(def- ms-escape-small ((raw-addr i64) (slen i64) (out-len i64)) -> i64
  (alloca-fixed sbuf (array u8 256) :align 8
    (let ((w i64 (ms_escape_write raw-addr slen sbuf out-len 0)))
      (if (< w 0) (return 0))
      (return (ms_uni_decode sbuf w 0)))))

;; METH_FASTCALL entrypoint for markupsafe_alien.escape_inner(s: str) -> str.
(def am_pyfn_escape_inner ((self i64) (args (ptr u64)) (nargs i64)) -> i64
  (attrs (link-name "am_pyfn_escape_inner"))
  (if (!= nargs 1)
    (progn (ms_err_set_s (call-leaf ms-load-exc (extern-addr ms_exc_type)) ms_e_argc) (return 0)))
  (let ((s-obj i64 (ptr-load-u64 args 0)))
    (if (= (call-leaf ms-is-unicode s-obj) 0)
      (progn (ms_err_set_s (call-leaf ms-load-exc (extern-addr ms_exc_type)) ms_e_str) (return 0)))
    (alloca-fixed slen-box (array i64 1) :align 8
      (let ((raw-addr i64 (ms_uni_utf8 s-obj slen-box)))
        (if (= raw-addr 0)
          (if (!= (ms_err_matches (call-leaf ms-load-exc (extern-addr ms_exc_uenc))) 0)
            (progn (ms_err_clear) (return (call-leaf ms-escape-surrogate s-obj)))
            (return 0)))
        (let* ((slen i64 (ptr-load-i64 slen-box 0))
               (out-len i64 (ms_escape_len raw-addr slen 0)))
          (if (= out-len slen)
            (progn (ms_inc_ref s-obj) (return s-obj)))
          (if (<= out-len 256)
            (return (call-leaf ms-escape-small raw-addr slen out-len))
            (let ((hbuf (ptr u8 mut) (ptr-cast (ms_malloc out-len) (ptr u8 mut))))
              (if (ptr-null? hbuf) (return (ms_err_nomem)))
              (let ((w i64 (ms_escape_write raw-addr slen hbuf out-len 0)))
                (if (< w 0) (progn (ms_free (ptr-cast hbuf (ptr void mut))) (return 0)))
                (let ((res i64 (ms_uni_from (ptr-addr hbuf) w)))
                  (ms_free (ptr-cast hbuf (ptr void mut)))
                  (return res))))))))))
