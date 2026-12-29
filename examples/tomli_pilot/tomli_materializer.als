;;; examples/tomli_pilot/tomli_materializer.als -- Zero-C Pure Typed Alien-S CPython abi3 tape materializer.
;;; Materializes the flat 16-byte event tape produced by zero-GC Typed Alien-S (tomli_tape.als)
;;; directly into Python dict/list/str/int/float/bool/datetime objects via CPython Limited API (abi3).
;;; Uses stack-first buffers (zero malloc on typical TOML docs) with heap overflow for arbitrary sizes.

(struct-layout FlagMap
  (tab (ptr u64 mut))
  (cap i64)
  (used i64)
  (pending (ptr u64 mut))
  (pend_len i64)
  (pend_cap i64))

(struct-layout KeyBuf
  (items (ptr u64 mut))
  (len i64)
  (cap i64))

(struct-layout MatCtx
  (src i64)
  (n_evs i64)
  (idx i64)
  (semantic_err i64)
  (max_key_parts i64)
  (dt_date i64)
  (dt_time i64)
  (dt_datetime i64)
  (dt_timedelta i64)
  (dt_timezone i64)
  (dt_utc i64))

(struct-layout ValFrame
  (kind i64)
  (obj i64)
  (kitems (ptr u64 mut))
  (klen i64)
  (kcap i64))

(extern-c tm_malloc ((n i64)) -> (ptr void mut) "PyMem_RawMalloc")
(extern-c tm_calloc ((nm i64) (sz i64)) -> (ptr void mut) "PyMem_RawCalloc")
(extern-c tm_free ((p (ptr void mut))) -> void "PyMem_RawFree")

(extern-c tm_inc_ref ((o i64)) -> void "Py_IncRef")
(extern-c tm_dec_ref ((o i64)) -> void "Py_DecRef")
(extern-c tm_err_occ () -> i64 "PyErr_Occurred")
(extern-c tm_err_clear () -> void "PyErr_Clear")
(extern-c tm_err_set_s ((exc i64) (msg (ptr u8))) -> void "PyErr_SetString")
(extern-c tm_err_nomem () -> i64 "PyErr_NoMemory")
(extern-c tm_err_matches ((exc i64)) -> i32 "PyErr_ExceptionMatches")
(extern-c tm_type_subtype ((a i64) (b i64)) -> i32 "PyType_IsSubtype")

(extern-c tm_uni_from ((s i64) (n i64)) -> i64 "PyUnicode_FromStringAndSize")
(extern-c tm_uni_utf8 ((o i64) (out (ptr i64 mut))) -> i64 "PyUnicode_AsUTF8AndSize")
(extern-c tm_uni_decode_u8 ((s (ptr u8 mut)) (n i64) (errs i64)) -> i64 "PyUnicode_DecodeUTF8")
(extern-c tm_bool_from_l ((v i64)) -> i64 "PyBool_FromLong")
(extern-c tm_long_from_ll ((v i64)) -> i64 "PyLong_FromLongLong")
(extern-c tm_long_from_str ((s (ptr u8 mut)) (pend i64) (base i32)) -> i64 "PyLong_FromString")
(extern-c tm_long_as_l ((o i64)) -> i64 "PyLong_AsLong")
(extern-c tm_float_from_d ((v f64)) -> i64 "PyFloat_FromDouble")
(extern-c tm_str_to_d ((s (ptr u8 mut)) (pend i64) (ovf i64)) -> f64 "PyOS_string_to_double")

(extern-c tm_dict_new () -> i64 "PyDict_New")
(extern-c tm_dict_get_err ((d i64) (k i64)) -> i64 "PyDict_GetItemWithError")
(extern-c tm_dict_get_s ((d i64) (k (ptr u8))) -> i64 "PyDict_GetItemString")
(extern-c tm_dict_set ((d i64) (k i64) (v i64)) -> i32 "PyDict_SetItem")
(extern-c tm_dict_has ((d i64) (k i64)) -> i32 "PyDict_Contains")

(extern-c tm_list_new ((n i64)) -> i64 "PyList_New")
(extern-c tm_list_append ((l i64) (v i64)) -> i32 "PyList_Append")
(extern-c tm_list_size ((l i64)) -> i64 "PyList_Size")
(extern-c tm_list_get ((l i64) (i i64)) -> i64 "PyList_GetItem")
(extern-c tm_list_set ((l i64) (i i64) (v i64)) -> i32 "PyList_SetItem")

(extern-c tm_tuple_new ((n i64)) -> i64 "PyTuple_New")
(extern-c tm_tuple_set ((tup i64) (i i64) (v i64)) -> i32 "PyTuple_SetItem")
(extern-c tm_call_obj ((fn i64) (args i64)) -> i64 "PyObject_CallObject")

(extern-c tm_import_mod ((nm (ptr u8))) -> i64 "PyImport_ImportModule")
(extern-c tm_mod_dict () -> i64 "PyImport_GetModuleDict")
(extern-c tm_getattr_s ((o i64) (nm (ptr u8))) -> i64 "PyObject_GetAttrString")
(extern-c tm_get_reclim () -> i32 "Py_GetRecursionLimit")
(extern-c tm_gil_save () -> i64 "PyEval_SaveThread")
(extern-c tm_gil_restore ((ts i64)) -> void "PyEval_RestoreThread")

(extern-c tm_lex ((src i64) (slen i64) (tape (ptr u64 mut)) (tlen i64) (stk (ptr u8 mut)) (stklen i64)) -> i64 "lex_toml_tape")

(extern-data tm_exc_type "PyExc_TypeError")
(extern-data tm_exc_value "PyExc_ValueError")
(extern-data tm_exc_uenc "PyExc_UnicodeEncodeError")
(extern-data tm_ty_unicode "PyUnicode_Type")
(extern-data tm_ty_float "PyFloat_Type")
(extern-data tm_ty_dict "PyDict_Type")
(extern-data tm_ty_list "PyList_Type")

(const-cstr tm_s_argc "loads_fast(s, parse_float, fallback) takes 3 args")
(const-cstr tm_s_str_pfx "Expected str object, not '")
(const-cstr tm_s_dunder_name "__name__")
(const-cstr tm_s_tomli_parser "tomli._parser")
(const-cstr tm_s_max_keys "MAX_KEY_PARTS")
(const-cstr tm_s_datetime "datetime")
(const-cstr tm_s_date "date")
(const-cstr tm_s_time "time")
(const-cstr tm_s_timedelta "timedelta")
(const-cstr tm_s_timezone "timezone")
(const-cstr tm_s_utc "utc")

;; Per-call datetime cache lives inside MatCtx (stack-scoped; zero process-global Python refs).

;; Loads a PyExc_* exception object pointer from its extern-data symbol address.
(def- tm-load-exc ((sym-addr i64)) -> i64
  (let ((es (slice u8) (slice-from-addr sym-addr 8)))
    (return (load-u64 es 0))))

;; Calls Python callable fn(arg0, arg1) via a 2-tuple (works across all Python 3.11+ abi3).
(def- tm-call-2 ((fn i64) (a0 i64) (a1 i64)) -> i64
  (let ((tup i64 (tm_tuple_new 2)))
    (if (= tup 0) (return 0))
    (tm_inc_ref a0)
    (tm_inc_ref a1)
    (tm_tuple_set tup 0 a0)
    (tm_tuple_set tup 1 a1)
    (let ((res i64 (tm_call_obj fn tup)))
      (tm_dec_ref tup)
      (return res))))

;; Checks whether PyObject o has exact type or subtype matching type-addr.
(def- tm-is-type ((o i64) (type-addr i64)) -> i64
  (let ((os (slice u8) (slice-from-addr o 16)))
    (let ((tp i64 (load-u64 os 8)))
      (if (= tp type-addr) (return 1))
      (if (!= (tm_type_subtype tp type-addr) 0) (return 1))
      (return 0))))

;; Safely decrefs o if non-null.
(def- tm-xdecref ((o i64)) -> void
  (if (!= o 0) (tm_dec_ref o)))

;; Computes open-addressing hash for a PyObject pointer key in FlagMap.
(def- fm-hash ((p i64)) -> i64
  (let* ((x0 i64 (shr p 4))
         (x1 i64 (bit-xor x0 (shr x0 17)))
         (x2 i64 (* x1 3982152891))
         (x3 i64 (bit-xor x2 (shr x2 11))))
    (return x3)))

;; Allocates n bytes as a typed (ptr u8 mut) via PyMem_RawMalloc.
(def- alloc-u8 ((n i64)) -> (ptr u8 mut)
  (return (ptr-cast (tm_malloc n) (ptr u8 mut))))

;; Allocates n bytes as a typed (ptr u64 mut) via PyMem_RawMalloc.
(def- alloc-u64 ((n i64)) -> (ptr u64 mut)
  (return (ptr-cast (tm_malloc n) (ptr u64 mut))))

;; Allocates nm zeroed 8-byte words as a typed (ptr u64 mut) via PyMem_RawCalloc.
(def- calloc-u64 ((nm i64)) -> (ptr u64 mut)
  (return (ptr-cast (tm_calloc nm 8) (ptr u64 mut))))

;; Frees a heap (ptr u8 mut) via PyMem_RawFree.
(def- free-u8 ((p (ptr u8 mut))) -> void
  (tm_free (ptr-cast p (ptr void mut))))

;; Frees a heap (ptr u64 mut) via PyMem_RawFree.
(def- free-u64 ((p (ptr u64 mut))) -> void
  (tm_free (ptr-cast p (ptr void mut))))

;; Initializes an empty lazy FlagMap (zero heap allocations until first overflow or inline fm-or).
(def- fm-init-empty ((fm (ptr FlagMap mut) :borrowed) (init-cap i64) (init-pcap i64)) -> void
  (field-put! FlagMap tab fm (null-ptr (ptr u64 mut)))
  (field-put! FlagMap cap fm init-cap)
  (field-put! FlagMap used fm 0)
  (field-put! FlagMap pending fm (null-ptr (ptr u64 mut)))
  (field-put! FlagMap pend_len fm 0)
  (field-put! FlagMap pend_cap fm init-pcap))

;; Frees any heap-overflow buffers owned by FlagMap fm.
(def- fm-free ((fm (ptr FlagMap mut) :borrowed)) -> void
  (let ((tab (ptr u64 mut) (field-get FlagMap tab fm))
        (pend (ptr u64 mut) (field-get FlagMap pending fm)))
    (if (not (ptr-null? tab)) (call-leaf free-u64 tab))
    (if (not (ptr-null? pend)) (call-leaf free-u64 pend))))

;; Looks up flag bits in raw open-addressing table tab of power-of-two capacity cap.
(def- fm-tab-get ((tab (ptr u64) :borrowed) (cap i64) (p i64)) -> i64
  (let ((mask i64 (- cap 1))
        (h i64 (bit-and (call-leaf fm-hash p) (- cap 1))))
    (while (= 1 1)
      (let ((k i64 (ptr-load-u64 tab (* h 2))))
        (if (= k 0) (return 0))
        (if (= k p) (return (ptr-load-u64 tab (+ (* h 2) 1))))
        (set! h (bit-and (+ h 1) mask))))
    (return 0)))

;; Inserts or ORs flag bit into raw table tab of capacity cap, returning 1 if a new slot was added else 0.
(def- fm-tab-or ((tab (ptr u64 mut) :borrowed) (cap i64) (p i64) (bit i64)) -> i64
  (let ((mask i64 (- cap 1))
        (h i64 (bit-and (call-leaf fm-hash p) (- cap 1))))
    (while (= 1 1)
      (let ((k i64 (ptr-load-u64 tab (* h 2))))
        (if (= k 0)
          (progn
            (ptr-put-u64! tab (* h 2) p)
            (ptr-put-u64! tab (+ (* h 2) 1) bit)
            (return 1)))
        (if (= k p)
          (progn
            (ptr-put-u64! tab (+ (* h 2) 1) (bit-or (ptr-load-u64 tab (+ (* h 2) 1)) bit))
            (return 0)))
        (set! h (bit-and (+ h 1) mask))))
    (return 0)))

;; Looks up flag bits in root FlagMap (read-only over both fm and stack stab).
(def- fm-get-root ((fm (ptr FlagMap) :borrowed) (stab (ptr u64) :borrowed) (p i64)) -> i64
  (if (= (field-get FlagMap used fm) 0) (return 0))
  (let ((htab (ptr u64 mut) (field-get FlagMap tab fm))
        (cap i64 (field-get FlagMap cap fm)))
    (if (ptr-null? htab)
      (return (call-leaf fm-tab-get stab cap p))
      (return (call-leaf fm-tab-get htab cap p)))))

;; Allocates a doubled heap table and rehashes read-only otab[0..cap) into it (zero multi-ptr calls).
(def- fm-alloc-rehash ((otab (ptr u64) :borrowed) (cap i64)) -> (ptr u64 mut)
  (let* ((ncap i64 (* cap 2))
         (ntab (ptr u64 mut) (call-leaf calloc-u64 (* ncap 2))))
    (if (ptr-null? ntab) (progn (tm_err_nomem) (return ntab)))
    (let ((i i64 0) (mask i64 (- ncap 1)))
      (while (< i cap)
        (let ((k i64 (ptr-load-u64 otab (* i 2))))
          (if (!= k 0)
            (let ((fl i64 (ptr-load-u64 otab (+ (* i 2) 1)))
                  (h i64 (bit-and (call-leaf fm-hash k) mask)))
              (while (!= (ptr-load-u64 ntab (* h 2)) 0)
                (set! h (bit-and (+ h 1) mask)))
              (ptr-put-u64! ntab (* h 2) k)
              (ptr-put-u64! ntab (+ (* h 2) 1) fl))))
        (set! i (+ i 1))))
    (return ntab)))

;; Inserts or ORs flag bit into heap-backed FlagMap fm (grows heap table when >= 50% full).
(def- fm-or-heap ((fm (ptr FlagMap mut) :borrowed) (p i64) (bit i64)) -> i64
  (let ((htab (ptr u64 mut) (field-get FlagMap tab fm))
        (cap i64 (field-get FlagMap cap fm))
        (used i64 (field-get FlagMap used fm)))
    (if (>= (* used 2) cap)
      (let ((ntab (ptr u64 mut) (call-leaf fm-alloc-rehash htab cap)))
        (if (ptr-null? ntab) (return -1))
        (call-leaf free-u64 htab)
        (field-put! FlagMap tab fm ntab)
        (field-put! FlagMap cap fm (* cap 2))
        (set! htab ntab)
        (set! cap (* cap 2))))
    (let ((added i64 (call-leaf fm-tab-or htab cap p bit)))
      (field-put! FlagMap used fm (+ used added))
      (return 0))))

;; Looks up flag bits in a lazy heap-only inline-table FlagMap (zero allocations if empty).
(def- fm-get-lazy ((fm (ptr FlagMap) :borrowed) (p i64)) -> i64
  (let ((htab (ptr u64 mut) (field-get FlagMap tab fm)))
    (if (ptr-null? htab) (return 0))
    (return (call-leaf fm-tab-get htab (field-get FlagMap cap fm) p))))

;; Bitwise-ORs flag bit into a lazy heap-only inline-table FlagMap (allocates 32 slots on first insert).
(def- fm-or-lazy ((fm (ptr FlagMap mut) :borrowed) (p i64) (bit i64)) -> i64
  (let ((htab (ptr u64 mut) (field-get FlagMap tab fm)))
    (if (ptr-null? htab)
      (let ((nt (ptr u64 mut) (call-leaf calloc-u64 64)))
        (if (ptr-null? nt) (progn (tm_err_nomem) (return -1)))
        (field-put! FlagMap tab fm nt)
        (field-put! FlagMap cap fm 32)))
    (return (call-leaf fm-or-heap fm p bit))))

;; Allocates a doubled heap array and copies read-only s[0..n) into it.
(def- u64-alloc-copy ((s (ptr u64) :borrowed) (n i64) (nc i64)) -> (ptr u64 mut)
  (let ((np (ptr u64 mut) (call-leaf alloc-u64 (* nc 8))))
    (if (ptr-null? np) (progn (tm_err_nomem) (return np)))
    (let ((i i64 0))
      (while (< i n) (ptr-put-u64! np i (ptr-load-u64 s i)) (set! i (+ i 1))))
    (return np)))

;; Appends pointer p to heap-backed pending list in fm (growing heap list if full).
(def- fm-add-pend-heap ((fm (ptr FlagMap mut) :borrowed) (p i64)) -> i64
  (let ((plen i64 (field-get FlagMap pend_len fm))
        (pcap i64 (field-get FlagMap pend_cap fm))
        (hpend (ptr u64 mut) (field-get FlagMap pending fm)))
    (if (= plen pcap)
      (let* ((nc i64 (* pcap 2))
             (np (ptr u64 mut) (call-leaf u64-alloc-copy hpend plen nc)))
        (if (ptr-null? np) (return -1))
        (call-leaf free-u64 hpend)
        (field-put! FlagMap pending fm np)
        (field-put! FlagMap pend_cap fm nc)
        (set! hpend np)))
    (ptr-put-u64! hpend plen p)
    (field-put! FlagMap pend_len fm (+ plen 1))
    (return 0)))

;; Initializes a stack-first KeyBuf (heap items starts null; stack sbuf holds up to 8 key parts).
(def- kb-init-stack ((kb (ptr KeyBuf mut) :borrowed)) -> void
  (field-put! KeyBuf items kb (null-ptr (ptr u64 mut)))
  (field-put! KeyBuf len kb 0)
  (field-put! KeyBuf cap kb 8))

;; Decrefs all stored key PyObjects in stack sbuf (read-only) or heap items and frees heap buffer if allocated.
(def- kb-free-stack ((kb (ptr KeyBuf mut) :borrowed) (sbuf (ptr u64) :borrowed)) -> void
  (let ((hitems (ptr u64 mut) (field-get KeyBuf items kb))
        (n i64 (field-get KeyBuf len kb))
        (i i64 0))
    (if (ptr-null? hitems)
      (while (< i n) (tm_dec_ref (ptr-load-u64 sbuf i)) (set! i (+ i 1)))
      (progn
        (while (< i n) (tm_dec_ref (ptr-load-u64 hitems i)) (set! i (+ i 1)))
        (call-leaf free-u64 hitems)))
    (field-put! KeyBuf len kb 0)))

;; Appends owned PyObject key k to heap-backed KeyBuf kb (growing if needed).
(def- kb-push-heap ((kb (ptr KeyBuf mut) :borrowed) (k i64)) -> i64
  (let ((n i64 (field-get KeyBuf len kb))
        (cap i64 (field-get KeyBuf cap kb))
        (items (ptr u64 mut) (field-get KeyBuf items kb)))
    (if (= n cap)
      (let* ((nc i64 (* cap 2))
             (ni (ptr u64 mut) (call-leaf u64-alloc-copy items n nc)))
        (if (ptr-null? ni) (progn (tm_dec_ref k) (return -1)))
        (call-leaf free-u64 items)
        (field-put! KeyBuf items kb ni)
        (field-put! KeyBuf cap kb nc)
        (set! items ni)))
    (ptr-put-u64! items n k)
    (field-put! KeyBuf len kb (+ n 1))
    (return 0)))

;; Initializes a heap-backed KeyBuf (used only when an inline table suspends across a nested value).
(def- kb-init-heap ((kb (ptr KeyBuf mut) :borrowed)) -> i64
  (let ((buf (ptr u64 mut) (call-leaf alloc-u64 64)))
    (if (ptr-null? buf) (progn (tm_err_nomem) (return -1)))
    (field-put! KeyBuf items kb buf)
    (field-put! KeyBuf len kb 0)
    (field-put! KeyBuf cap kb 8)
    (return 0)))

;; Decrefs all keys and frees a heap-backed KeyBuf.
(def- kb-free-heap ((kb (ptr KeyBuf mut) :borrowed)) -> void
  (let ((items (ptr u64 mut) (field-get KeyBuf items kb))
        (n i64 (field-get KeyBuf len kb))
        (i i64 0))
    (if (not (ptr-null? items))
      (progn
        (while (< i n) (tm_dec_ref (ptr-load-u64 items i)) (set! i (+ i 1)))
        (call-leaf free-u64 items)))
    (field-put! KeyBuf len kb 0)))

;; Returns numeric hex digit value 0..15 or -1 if byte c is not hex.
(def- hex-val ((c i64)) -> i64
  (if (and (>= c 48) (<= c 57)) (return (- c 48)))
  (if (and (>= c 97) (<= c 102)) (return (+ (- c 97) 10)))
  (if (and (>= c 65) (<= c 70)) (return (+ (- c 65) 10)))
  (return -1))

;; Encodes Unicode scalar value cp into dst starting at index oi and returns new oi.
(def- encode-utf8 ((cp i64) (dst (ptr u8 mut) :borrowed) (oi i64)) -> i64
  (if (< cp 128)
    (progn (ptr-put-u8! dst oi cp) (return (+ oi 1))))
  (if (< cp 2048)
    (progn
      (ptr-put-u8! dst oi (bit-or 192 (shr cp 6)))
      (ptr-put-u8! dst (+ oi 1) (bit-or 128 (bit-and cp 63)))
      (return (+ oi 2))))
  (if (< cp 65536)
    (progn
      (ptr-put-u8! dst oi (bit-or 224 (shr cp 12)))
      (ptr-put-u8! dst (+ oi 1) (bit-or 128 (bit-and (shr cp 6) 63)))
      (ptr-put-u8! dst (+ oi 2) (bit-or 128 (bit-and cp 63)))
      (return (+ oi 3))))
  (ptr-put-u8! dst oi (bit-or 240 (shr cp 18)))
  (ptr-put-u8! dst (+ oi 1) (bit-or 128 (bit-and (shr cp 12) 63)))
  (ptr-put-u8! dst (+ oi 2) (bit-or 128 (bit-and (shr cp 6) 63)))
  (ptr-put-u8! dst (+ oi 3) (bit-or 128 (bit-and cp 63)))
  (return (+ oi 4)))

;; Decodes escaped TOML basic string bytes from s-addr[0..n) into out, returning decoded length or -1 on error.
(def- decode-escaped-into ((s-addr i64) (n i64) (multiline i64) (out (ptr u8 mut) :borrowed)) -> i64
  (let ((s (slice u8) (slice-from-addr s-addr n)))
    (let ((oi i64 0)
          (i i64 0))
      (while (< i n)
        (let ((c i64 (at s i)))
          (set! i (+ i 1))
          (cond
            ((!= c 92) (progn (ptr-put-u8! out oi c) (set! oi (+ oi 1))))
            ((>= i n) (return -1))
            (t
             (let ((e i64 (at s i)))
               (set! i (+ i 1))
               (cond
                 ((and (!= multiline 0) (or (= e 32) (= e 9) (= e 10)))
                  (progn
                    (if (!= e 10)
                      (progn
                        (while (and (< i n) (or (= (at s i) 32) (= (at s i) 9))) (set! i (+ i 1)))
                        (if (or (>= i n) (!= (at s i) 10)) (return -1))
                        (set! i (+ i 1))))
                    (while (and (< i n) (or (= (at s i) 32) (= (at s i) 9) (= (at s i) 10)))
                      (set! i (+ i 1)))))
                 ((= e 98) (progn (ptr-put-u8! out oi 8) (set! oi (+ oi 1))))
                 ((= e 116) (progn (ptr-put-u8! out oi 9) (set! oi (+ oi 1))))
                 ((= e 110)
                  (progn (ptr-put-u8! out oi 10) (set! oi (+ oi 1))))
                 ((= e 102)
                  (progn (ptr-put-u8! out oi 12) (set! oi (+ oi 1))))
                 ((= e 114)
                  (progn (ptr-put-u8! out oi 13) (set! oi (+ oi 1))))
                 ((= e 101)
                  (progn (ptr-put-u8! out oi 27) (set! oi (+ oi 1))))
                 ((= e 34) (progn (ptr-put-u8! out oi 34) (set! oi (+ oi 1))))
                 ((= e 92) (progn (ptr-put-u8! out oi 92) (set! oi (+ oi 1))))
                 ((or (= e 120) (= e 117) (= e 85))
                  (let ((hlen i64 (if (= e 120) 2 (if (= e 117) 4 8))))
                    (if (> (+ i hlen) n) (return -1))
                    (let ((cp i64 0) (k i64 0))
                      (while (< k hlen)
                        (let ((d i64 (call-leaf hex-val (at s (+ i k)))))
                          (if (< d 0) (return -1))
                          (set! cp (bit-or (shl cp 4) d)))
                        (set! k (+ k 1)))
                      (set! i (+ i hlen))
                      (if (or (and (>= cp 55296) (<= cp 57343)) (> cp 1114111)) (return -1))
                      (set! oi (call-leaf encode-utf8 cp out oi)))))
                 (t (return -1))))))))
      (return oi))))

;; Decodes an escaped TOML basic string using a 512-byte stack fast path (heap fallback for long strings).
(def- decode-escaped-str ((s-addr i64) (n i64) (multiline i64)) -> i64
  (if (<= (+ n 4) 512)
    (alloca-fixed sbuf (array u8 512) :align 8
      (let ((oi i64 (call-leaf decode-escaped-into s-addr n multiline sbuf)))
        (if (< oi 0) (return 1))
        (return (tm_uni_decode_u8 sbuf oi 0))))
    (let ((out (ptr u8 mut) (call-leaf alloc-u8 (+ n 4))))
      (if (ptr-null? out) (return (tm_err_nomem)))
      (let ((oi i64 (call-leaf decode-escaped-into s-addr n multiline out)))
        (if (< oi 0) (progn (call-leaf free-u8 out) (return 1)))
        (let ((res i64 (tm_uni_from (ptr-addr out) oi)))
          (call-leaf free-u8 out)
          (return res))))))

;; Lazily imports Python's datetime module into the per-call MatCtx (safe across subinterpreters & monkeypatches).
(def- dt-ensure-init ((mc (ptr MatCtx mut) :borrowed)) -> i64
  (if (!= (field-get MatCtx dt_date mc) 0) (return 0))
  (let ((mod i64 (tm_import_mod tm_s_datetime)))
    (if (= mod 0) (return -1))
    (let ((d i64 (tm_getattr_s mod tm_s_date))
          (tm i64 (tm_getattr_s mod tm_s_time))
          (dt i64 (tm_getattr_s mod tm_s_datetime))
          (td i64 (tm_getattr_s mod tm_s_timedelta))
          (tz i64 (tm_getattr_s mod tm_s_timezone)))
      (tm_dec_ref mod)
      (if (or (= d 0) (= tm 0) (= dt 0) (= td 0) (= tz 0))
        (progn
          (call-leaf tm-xdecref d) (call-leaf tm-xdecref tm) (call-leaf tm-xdecref dt)
          (call-leaf tm-xdecref td) (call-leaf tm-xdecref tz)
          (return -1)))
      (let ((utc i64 (tm_getattr_s tz tm_s_utc)))
        (if (= utc 0)
          (progn
            (tm_dec_ref d) (tm_dec_ref tm) (tm_dec_ref dt) (tm_dec_ref td) (tm_dec_ref tz)
            (return -1)))
        (field-put! MatCtx dt_date mc d)
        (field-put! MatCtx dt_time mc tm)
        (field-put! MatCtx dt_datetime mc dt)
        (field-put! MatCtx dt_timedelta mc td)
        (field-put! MatCtx dt_timezone mc tz)
        (field-put! MatCtx dt_utc mc utc)
        (return 0)))))

;; Releases any per-call datetime references held in MatCtx before returning to Python.
(def- dt-free ((mc (ptr MatCtx mut) :borrowed)) -> void
  (call-leaf tm-xdecref (field-get MatCtx dt_date mc))
  (call-leaf tm-xdecref (field-get MatCtx dt_time mc))
  (call-leaf tm-xdecref (field-get MatCtx dt_datetime mc))
  (call-leaf tm-xdecref (field-get MatCtx dt_timedelta mc))
  (call-leaf tm-xdecref (field-get MatCtx dt_timezone mc))
  (call-leaf tm-xdecref (field-get MatCtx dt_utc mc)))

;; Parses a fixed-width unsigned decimal integer of length cnt starting at pos in slice s, or -1 on error.
(def- parse-fixed-u ((s (slice u8)) (pos i64) (cnt i64)) -> i64
  (let ((v i64 0) (i i64 0))
    (while (< i cnt)
      (let ((b i64 (at s (+ pos i))))
        (if (or (< b 48) (> b 57)) (return -1))
        (set! v (+ (* v 10) (- b 48))))
      (set! i (+ i 1)))
    (return v)))

;; Parses RFC 3339 HH:MM[:SS[.frac]] from slice s at start into out5[0..4] (hh, mm, ss, us, end_pos).
(def- parse-time-part ((s (slice u8)) (n i64) (start i64) (out5 (ptr i64 mut) :borrowed)) -> i64
  (if (or (> (+ start 5) n) (!= (at s (+ start 2)) 58)) (return -1))
  (let ((hh i64 (call-leaf parse-fixed-u s start 2))
        (mm i64 (call-leaf parse-fixed-u s (+ start 3) 2)))
    (if (or (< hh 0) (< mm 0) (> hh 23) (> mm 59)) (return -1))
    (let ((i i64 (+ start 5)) (ss i64 0) (us i64 0))
      (if (and (< i n) (= (at s i) 58))
        (progn
          (if (> (+ i 3) n) (return -1))
          (set! ss (call-leaf parse-fixed-u s (+ i 1) 2))
          (if (or (< ss 0) (> ss 59)) (return -1))
          (set! i (+ i 3))
          (if (and (< i n) (= (at s i) 46))
            (progn
              (set! i (+ i 1))
              (if (or (>= i n) (< (at s i) 48) (> (at s i) 57)) (return -1))
              (let ((frac i64 0) (scale i64 100000))
                (while (and (< i n) (>= (at s i) 48) (<= (at s i) 57))
                  (if (> scale 0)
                    (progn
                      (set! frac (+ frac (* (- (at s i) 48) scale)))
                      (set! scale (/ scale 10))))
                  (set! i (+ i 1)))
                (set! us frac))))))
      (ptr-put-i64! out5 0 hh)
      (ptr-put-i64! out5 1 mm)
      (ptr-put-i64! out5 2 ss)
      (ptr-put-i64! out5 3 us)
      (ptr-put-i64! out5 4 i)
      (return 0))))

;; Calls fn with 3 integer arguments (handles ValueError as semantic fallback sentinel 1).
(def- dt-call-3i ((fn i64) (a i64) (b i64) (c i64)) -> i64
  (let ((tup i64 (tm_tuple_new 3))
        (oa i64 (tm_long_from_ll a))
        (ob i64 (tm_long_from_ll b))
        (oc i64 (tm_long_from_ll c)))
    (if (or (= tup 0) (= oa 0) (= ob 0) (= oc 0))
      (progn (call-leaf tm-xdecref tup) (call-leaf tm-xdecref oa) (call-leaf tm-xdecref ob) (call-leaf tm-xdecref oc) (return 0)))
    (tm_tuple_set tup 0 oa)
    (tm_tuple_set tup 1 ob)
    (tm_tuple_set tup 2 oc)
    (let ((res i64 (tm_call_obj fn tup)))
      (tm_dec_ref tup)
      (if (and (= res 0) (!= (tm_err_matches (call-leaf tm-load-exc (extern-addr tm_exc_value))) 0))
        (progn (tm_err_clear) (return 1)))
      (return res))))

;; Calls fn with 4 integer arguments (handles ValueError as sentinel 1).
(def- dt-call-4i ((fn i64) (a i64) (b i64) (c i64) (d i64)) -> i64
  (let ((tup i64 (tm_tuple_new 4))
        (oa i64 (tm_long_from_ll a))
        (ob i64 (tm_long_from_ll b))
        (oc i64 (tm_long_from_ll c))
        (od i64 (tm_long_from_ll d)))
    (if (or (= tup 0) (= oa 0) (= ob 0) (= oc 0) (= od 0))
      (progn (call-leaf tm-xdecref tup) (call-leaf tm-xdecref oa) (call-leaf tm-xdecref ob)
             (call-leaf tm-xdecref oc) (call-leaf tm-xdecref od) (return 0)))
    (tm_tuple_set tup 0 oa)
    (tm_tuple_set tup 1 ob)
    (tm_tuple_set tup 2 oc)
    (tm_tuple_set tup 3 od)
    (let ((res i64 (tm_call_obj fn tup)))
      (tm_dec_ref tup)
      (if (and (= res 0) (!= (tm_err_matches (call-leaf tm-load-exc (extern-addr tm_exc_value))) 0))
        (progn (tm_err_clear) (return 1)))
      (return res))))

;; Calls datetime(yr, mo, dy, hh, mm, ss, us[, tz]) where tz == 0 means naive datetime.
(def- dt-call-dt ((fn i64) (yr i64) (mo i64) (dy i64) (hh i64) (mm i64) (ss i64) (us i64) (tz i64)) -> i64
  (let* ((nt i64 (if (= tz 0) 7 8))
         (tup i64 (tm_tuple_new nt))
         (o0 i64 (tm_long_from_ll yr)) (o1 i64 (tm_long_from_ll mo)) (o2 i64 (tm_long_from_ll dy))
         (o3 i64 (tm_long_from_ll hh)) (o4 i64 (tm_long_from_ll mm)) (o5 i64 (tm_long_from_ll ss))
         (o6 i64 (tm_long_from_ll us)))
    (if (or (= tup 0) (= o0 0) (= o1 0) (= o2 0) (= o3 0) (= o4 0) (= o5 0) (= o6 0))
      (progn (call-leaf tm-xdecref tup) (call-leaf tm-xdecref o0) (call-leaf tm-xdecref o1)
             (call-leaf tm-xdecref o2) (call-leaf tm-xdecref o3) (call-leaf tm-xdecref o4)
             (call-leaf tm-xdecref o5) (call-leaf tm-xdecref o6) (return 0)))
    (tm_tuple_set tup 0 o0) (tm_tuple_set tup 1 o1) (tm_tuple_set tup 2 o2)
    (tm_tuple_set tup 3 o3) (tm_tuple_set tup 4 o4) (tm_tuple_set tup 5 o5) (tm_tuple_set tup 6 o6)
    (if (!= tz 0) (progn (tm_inc_ref tz) (tm_tuple_set tup 7 tz)))
    (let ((res i64 (tm_call_obj fn tup)))
      (tm_dec_ref tup)
      (if (and (= res 0) (!= (tm_err_matches (call-leaf tm-load-exc (extern-addr tm_exc_value))) 0))
        (progn (tm_err_clear) (return 1)))
      (return res))))

;; Parses RFC 3339 date, local time, local datetime, or offset datetime into Python datetime objects.
(def- make-datetime-obj ((mc (ptr MatCtx mut) :borrowed) (s-addr i64) (n i64)) -> i64
  (if (< (call-leaf dt-ensure-init mc) 0) (return 0))
  (let ((s (slice u8) (slice-from-addr s-addr n)))
    (alloca-fixed tp
      (array i64 5)
      :align
      8
      (if (and (>= n 5) (= (at s 2) 58))
        (progn
          (if (or (< (call-leaf parse-time-part s n 0 tp) 0) (!= (ptr-load-i64 tp 4) n)) (return 1))
          (return (call-leaf dt-call-4i (field-get MatCtx dt_time mc)
                    (ptr-load-i64 tp 0) (ptr-load-i64 tp 1) (ptr-load-i64 tp 2) (ptr-load-i64 tp 3)))))
      (if (or (< n 10) (!= (at s 4) 45) (!= (at s 7) 45)) (return 1))
      (let ((yr i64 (call-leaf parse-fixed-u s 0 4))
            (mo i64 (call-leaf parse-fixed-u s 5 2))
            (dy i64 (call-leaf parse-fixed-u s 8 2)))
        (if (or (< yr 0) (< mo 1) (> mo 12) (< dy 1) (> dy 31)) (return 1))
        (if (= n 10)
          (return (call-leaf dt-call-3i (field-get MatCtx dt_date mc) yr mo dy)))
        (let ((sep i64 (at s 10)))
          (if (and (!= sep 84) (!= sep 116) (!= sep 32)) (return 1)))
        (if (< (call-leaf parse-time-part s n 11 tp) 0) (return 1))
        (let ((pos i64 (ptr-load-i64 tp 4)))
          (if (= pos n)
            (return (call-leaf dt-call-dt (field-get MatCtx dt_datetime mc) yr mo dy (ptr-load-i64 tp 0)
                      (ptr-load-i64 tp 1) (ptr-load-i64 tp 2) (ptr-load-i64 tp 3) 0)))
          (let ((tz i64 0)
                (ch i64 (at s pos)))
            (cond
              ((and (or (= ch 90) (= ch 122)) (= (+ pos 1) n))
               (progn (set! tz (field-get MatCtx dt_utc mc)) (tm_inc_ref tz)))
              ((and (or (= ch 43) (= ch 45)) (= (+ pos 6) n) (= (at s (+ pos 3)) 58))
               (let ((oh i64 (call-leaf parse-fixed-u s (+ pos 1) 2))
                     (om i64 (call-leaf parse-fixed-u s (+ pos 4) 2)))
                 (if (or (< oh 0) (< om 0) (> oh 23) (> om 59)) (return 1))
                 (let* ((secs i64 (+ (* oh 3600) (* om 60)))
                        (signed i64 (if (= ch 45) (- 0 secs) secs))
                        (td i64 (call-leaf dt-call-3i (field-get MatCtx dt_timedelta mc) 0 signed 0)))
                   (if (or (= td 0) (= td 1)) (return td))
                   (let ((tztup i64 (tm_tuple_new 1)))
                     (if (= tztup 0) (progn (tm_dec_ref td) (return 0)))
                     (tm_tuple_set tztup 0 td)
                     (set! tz (tm_call_obj (field-get MatCtx dt_timezone mc) tztup))
                     (tm_dec_ref tztup)
                     (if (= tz 0) (return 0))))))
              (t (return 1)))
            (let ((res i64 (call-leaf dt-call-dt (field-get MatCtx dt_datetime mc) yr mo dy (ptr-load-i64 tp 0)
                             (ptr-load-i64 tp 1) (ptr-load-i64 tp 2) (ptr-load-i64 tp 3) tz)))
              (tm_dec_ref tz)
              (return res))))))))

;; Copies non-'_' bytes from s-addr[0..n) into NUL-terminated dst.
(def- copy-strip-us ((s-addr i64) (n i64) (dst (ptr u8 mut) :borrowed)) -> void
  (let ((s (slice u8) (slice-from-addr s-addr n)))
    (let ((i i64 0) (j i64 0))
      (while (< i n)
        (let ((b i64 (at s i)))
          (if (!= b 95) (progn (ptr-put-u8! dst j b) (set! j (+ j 1)))))
        (set! i (+ i 1)))
      (ptr-put-u8! dst j 0))))

;; Materializes an underscore-containing or arbitrary-precision integer (128-byte stack fast path).
(def- make-bigint-obj ((s-addr i64) (n i64)) -> i64
  (if (<= (+ n 1) 128)
    (alloca-fixed sbuf (array u8 128) :align 1
      (call-leaf copy-strip-us s-addr n sbuf)
      (return (tm_long_from_str sbuf 0 0)))
    (let ((tmp (ptr u8 mut) (call-leaf alloc-u8 (+ n 1))))
      (if (ptr-null? tmp) (return (tm_err_nomem)))
      (call-leaf copy-strip-us s-addr n tmp)
      (let ((res i64 (tm_long_from_str tmp 0 0)))
        (call-leaf free-u8 tmp)
        (return res)))))

;; Materializes a TOML float literal (128-byte stack fast path, zero malloc).
(def- make-float-obj ((s-addr i64) (n i64)) -> i64
  (if (<= (+ n 1) 128)
    (alloca-fixed sbuf (array u8 128) :align 1
      (call-leaf copy-strip-us s-addr n sbuf)
      (let ((dv f64 (tm_str_to_d sbuf 0 0)))
        (if (!= (tm_err_occ) 0) (return 0))
        (return (tm_float_from_d dv))))
    (let ((tmp (ptr u8 mut) (call-leaf alloc-u8 (+ n 1))))
      (if (ptr-null? tmp) (return (tm_err_nomem)))
      (call-leaf copy-strip-us s-addr n tmp)
      (let ((dv f64 (tm_str_to_d tmp 0 0)))
        (call-leaf free-u8 tmp)
        (if (!= (tm_err_occ) 0) (return 0))
        (return (tm_float_from_d dv))))))

;; Reads tomli._parser.MAX_KEY_PARTS (bounded by sys.getrecursionlimit()) for exact parity.
(def- effective-max-key-parts () -> i64
  (let ((lim i64 (tm_get_reclim))
        (mods i64 (tm_mod_dict)))
    (if (!= mods 0)
      (let ((mp i64 (tm_dict_get_s mods tm_s_tomli_parser)))
        (if (!= mp 0)
          (let ((mk i64 (tm_getattr_s mp tm_s_max_keys)))
            (if (!= mk 0)
              (let ((v i64 (tm_long_as_l mk)))
                (tm_dec_ref mk)
                (if (!= (tm_err_occ) 0)
                  (tm_err_clear)
                  (if (and (> v 0) (< v lim)) (set! lim v))))
              (tm_err_clear))))))
    (if (> lim 0) (return lim) (return 1))))

;; Reads tag (low 32 bits) of tape event at index idx.
(def- ev-tag ((evs (ptr u64) :borrowed) (idx i64)) -> i64
  (return (bit-and (ptr-load-u64 evs (* idx 2)) 4294967295)))

;; Reads meta (high 32 bits) of tape event at index idx.
(def- ev-meta ((evs (ptr u64) :borrowed) (idx i64)) -> i64
  (return (shr (ptr-load-u64 evs (* idx 2)) 32)))

;; Reads 64-bit payload val of tape event at index idx.
(def- ev-val ((evs (ptr u64) :borrowed) (idx i64)) -> i64
  (return (ptr-load-u64 evs (+ (* idx 2) 1))))

;; Materializes a single key segment (tag 5 plain, tag 6 escaped) into a Python str (1 = semantic error).
(def- mat-key-val ((src i64) (tag i64) (meta i64) (val i64)) -> i64
  (if (= tag 5)
    (return (tm_uni_from (+ src val) meta)))
  (return (call-leaf decode-escaped-str (+ src val) meta 0)))

;; Collects consecutive key segments into stack-first KeyBuf kb + sbuf (zero malloc for <= 8 parts).
(def- collect-keys-stack ((mc (ptr MatCtx mut) :borrowed) (evs (ptr u64) :borrowed)
                          (kb (ptr KeyBuf mut) :borrowed) (sbuf (ptr u64 mut) :borrowed)) -> i64
  (let ((nevs i64 (field-get MatCtx n_evs mc))
        (maxk i64 (field-get MatCtx max_key_parts mc))
        (src i64 (field-get MatCtx src mc)))
    (while (< (field-get MatCtx idx mc) nevs)
      (let ((cidx i64 (field-get MatCtx idx mc)))
        (let ((tag i64 (call-leaf ev-tag evs cidx)))
          (if (and (!= tag 5) (!= tag 6))
            (if (> (field-get KeyBuf len kb) 0) (return 0) (return -1)))
          (if (>= (field-get KeyBuf len kb) maxk)
            (progn (field-put! MatCtx semantic_err mc 1) (return -1)))
          (let ((meta i64 (call-leaf ev-meta evs cidx))
                (val i64 (call-leaf ev-val evs cidx)))
            (field-put! MatCtx idx mc (+ cidx 1))
            (let ((k i64 (call-leaf mat-key-val src tag meta val)))
              (if (= k 1) (progn (field-put! MatCtx semantic_err mc 1) (return -1)))
              (if (= k 0) (return -1))
              (let ((n i64 (field-get KeyBuf len kb))
                    (hi (ptr u64 mut) (field-get KeyBuf items kb)))
                (if (ptr-null? hi)
                  (if (< n 8)
                    (progn (ptr-put-u64! sbuf n k) (field-put! KeyBuf len kb (+ n 1)))
                    (let ((ni (ptr u64 mut) (call-leaf u64-alloc-copy sbuf n 16)))
                      (if (ptr-null? ni) (progn (tm_dec_ref k) (return -1)))
                      (ptr-put-u64! ni n k)
                      (field-put! KeyBuf items kb ni)
                      (field-put! KeyBuf cap kb 16)
                      (field-put! KeyBuf len kb (+ n 1))))
                  (if (< (call-leaf kb-push-heap kb k) 0) (return -1)))))))))
    (if (> (field-get KeyBuf len kb) 0) (return 0) (return -1))))

;; Collects consecutive key segments into heap-backed KeyBuf kb (for suspended inline-table frames).
(def- collect-keys-heap ((mc (ptr MatCtx mut) :borrowed) (evs (ptr u64) :borrowed)
                         (kb (ptr KeyBuf mut) :borrowed)) -> i64
  (let ((nevs i64 (field-get MatCtx n_evs mc))
        (maxk i64 (field-get MatCtx max_key_parts mc))
        (src i64 (field-get MatCtx src mc)))
    (while (< (field-get MatCtx idx mc) nevs)
      (let ((cidx i64 (field-get MatCtx idx mc)))
        (let ((tag i64 (call-leaf ev-tag evs cidx)))
          (if (and (!= tag 5) (!= tag 6))
            (if (> (field-get KeyBuf len kb) 0) (return 0) (return -1)))
          (if (>= (field-get KeyBuf len kb) maxk)
            (progn (field-put! MatCtx semantic_err mc 1) (return -1)))
          (let ((meta i64 (call-leaf ev-meta evs cidx))
                (val i64 (call-leaf ev-val evs cidx)))
            (field-put! MatCtx idx mc (+ cidx 1))
            (let ((k i64 (call-leaf mat-key-val src tag meta val)))
              (if (= k 1) (progn (field-put! MatCtx semantic_err mc 1) (return -1)))
              (if (= k 0) (return -1))
              (if (< (call-leaf kb-push-heap kb k) 0) (return -1)))))))
    (if (> (field-get KeyBuf len kb) 0) (return 0) (return -1))))

;; Inserts one dotted key/value entry into inline table tbl using lazy FlagMap lfm (decrefs v and keys).
(def- insert-inline-kv ((tbl i64) (lfm (ptr FlagMap mut) :borrowed)
                        (kaddr i64) (klen i64) (v i64)) -> i64
  (let ((ks (slice u8) (slice-from-addr kaddr (* klen 8))))
    (let ((cur i64 tbl)
          (j i64 0)
          (st i64 1))
      (while (and (< (+ j 1) klen) (= st 1))
        (if (!= (bit-and (call-leaf fm-get-lazy lfm cur) 2) 0)
          (set! st -1)
          (let* ((key i64 (load-u64 ks (* j 8)))
                 (nxt i64 (tm_dict_get_err cur key)))
            (cond
              ((= nxt 0)
               (if (!= (tm_err_occ) 0)
                 (set! st 0)
                 (let ((nd i64 (tm_dict_new)))
                   (if (or (= nd 0) (< (tm_dict_set cur key nd) 0))
                     (progn (call-leaf tm-xdecref nd) (set! st 0))
                     (progn (tm_dec_ref nd) (set! cur nd))))))
              ((or (= (call-leaf tm-is-type nxt (extern-addr tm_ty_dict)) 0)
                   (!= (bit-and (call-leaf fm-get-lazy lfm nxt) 2) 0))
               (set! st -1))
              (t (set! cur nxt)))))
        (set! j (+ j 1)))
      (if (= st 1)
        (let* ((lk i64 (load-u64 ks (* (- klen 1) 8)))
               (hask i32 (tm_dict_has cur lk)))
          (cond
            ((< hask 0) (set! st 0))
            ((> hask 0) (set! st -1))
            ((< (tm_dict_set cur lk v) 0) (set! st 0))
            (t
             (if (or (!= (call-leaf tm-is-type v (extern-addr tm_ty_dict)) 0)
                     (!= (call-leaf tm-is-type v (extern-addr tm_ty_list)) 0))
               (if (< (call-leaf fm-or-lazy lfm v 2) 0) (set! st 0)))))))
      (tm_dec_ref v)
      (let ((i i64 0))
        (while (< i klen)
          (tm_dec_ref (load-u64 ks (* i 8)))
          (set! i (+ i 1))))
      (return st))))

;; Materializes a scalar tape event (tags 7..16) into a new Python object, or 0 on error.
(def- mat-scalar ((mc (ptr MatCtx mut) :borrowed) (tag i64) (meta i64) (val i64)) -> i64
  (let ((src i64 (field-get MatCtx src mc)))
    (if (or (= tag 7) (= tag 10)) (return (tm_uni_from (+ src val) meta)))
    (if (or (= tag 8) (= tag 9))
      (let ((r i64 (call-leaf decode-escaped-str (+ src val) meta (if (= tag 9) 1 0))))
        (if (= r 1) (progn (field-put! MatCtx semantic_err mc 1) (return 0)))
        (return r)))
    (if (= tag 11) (return (tm_bool_from_l 1)))
    (if (= tag 12) (return (tm_bool_from_l 0)))
    (if (= tag 13) (return (tm_long_from_ll val)))
    (if (= tag 14) (return (call-leaf make-bigint-obj (+ src val) meta)))
    (if (= tag 15) (return (call-leaf make-float-obj (+ src val) meta)))
    (if (= tag 16)
      (let ((r i64 (call-leaf make-datetime-obj mc (+ src val) meta)))
        (if (= r 1) (progn (field-put! MatCtx semantic_err mc 1) (return 0)))
        (return r)))
    (field-put! MatCtx semantic_err mc 1)
    (return 0)))

;; Unwinds and frees frames[0..sp-1] and lfms[0..sp-1] on error inside mat-val-iter, guaranteeing zero leaks.
(def- unwind-frames ((frames (ptr ValFrame mut) :borrowed) (lfms (ptr FlagMap mut) :borrowed) (sp i64)) -> void
  (while (> sp 0)
    (set! sp (- sp 1))
    (let ((kind i64 (field-get ValFrame kind frames sp))
          (obj i64 (field-get ValFrame obj frames sp))
          (ki (ptr u64 mut) (field-get ValFrame kitems frames sp))
          (kl i64 (field-get ValFrame klen frames sp)))
      (if (= kind 2)
        (progn
          (call-leaf fm-free (ptr-add lfms sp))
          (if (not (ptr-null? ki))
            (let ((i i64 0))
              (while (< i kl) (tm_dec_ref (ptr-load-u64 ki i)) (set! i (+ i 1)))
              (call-leaf free-u64 ki)))))
      (call-leaf tm-xdecref obj))))

;; Pushes a new ARRAY (1) or lazy INLINE_TABLE (2) frame onto frames[sp] (zero malloc for inline tables).
(def- push-container-frame ((frames (ptr ValFrame mut) :borrowed)
                            (lfms (ptr FlagMap mut) :borrowed) (sp i64) (kind i64)) -> i64
  (if (> sp 32) (return -1))
  (if (= kind 1)
    (let ((arr i64 (tm_list_new 0)))
      (if (= arr 0) (return 0))
      (field-put! ValFrame kind frames sp 1)
      (field-put! ValFrame obj frames sp arr)
      (field-put! ValFrame kitems frames sp (null-ptr (ptr u64 mut)))
      (field-put! ValFrame klen frames sp 0)
      (field-put! ValFrame kcap frames sp 0)
      (return 1)))
  (let ((tbl i64 (tm_dict_new)))
    (if (= tbl 0) (return 0))
    (call-leaf fm-init-empty (ptr-add lfms sp) 0 0)
    (field-put! ValFrame kind frames sp 2)
    (field-put! ValFrame obj frames sp tbl)
    (field-put! ValFrame kitems frames sp (null-ptr (ptr u64 mut)))
    (field-put! ValFrame klen frames sp 0)
    (field-put! ValFrame kcap frames sp 0)
    (return 1)))

;; Fast path for flat scalar arrays (no 3 KB frame-stack zeroing); returns 0 and rewinds idx if nested.
(def- mat-flat-array ((mc (ptr MatCtx mut) :borrowed) (evs (ptr u64) :borrowed)) -> i64
  (let ((saved-idx i64 (field-get MatCtx idx mc))
        (nevs i64 (field-get MatCtx n_evs mc))
        (arr i64 (tm_list_new 0)))
    (if (= arr 0) (return 0))
    (field-put! MatCtx idx mc (+ saved-idx 1))
    (while (< (field-get MatCtx idx mc) nevs)
      (let* ((ci i64 (field-get MatCtx idx mc))
             (tag i64 (call-leaf ev-tag evs ci)))
        (if (= tag 18)
          (progn (field-put! MatCtx idx mc (+ ci 1)) (return arr)))
        (if (or (= tag 17) (= tag 19))
          (progn (tm_dec_ref arr) (field-put! MatCtx idx mc saved-idx) (return 1)))
        (field-put! MatCtx idx mc (+ ci 1))
        (let ((sv i64 (call-leaf mat-scalar mc tag (call-leaf ev-meta evs ci) (call-leaf ev-val evs ci))))
          (if (= sv 0) (progn (tm_dec_ref arr) (return 0)))
          (let ((rc i32 (tm_list_append arr sv)))
            (tm_dec_ref sv)
            (if (< rc 0) (progn (tm_dec_ref arr) (return 0)))))))
    (tm_dec_ref arr)
    (field-put! MatCtx semantic_err mc 1)
    (return 0)))

;; Fast path for flat single-key scalar inline tables (zero malloc, zero 3 KB frame zeroing); returns 1 if complex.
(def- mat-flat-itbl ((mc (ptr MatCtx mut) :borrowed) (evs (ptr u64) :borrowed)) -> i64
  (let ((saved-idx i64 (field-get MatCtx idx mc))
        (nevs i64 (field-get MatCtx n_evs mc))
        (src i64 (field-get MatCtx src mc))
        (tbl i64 (tm_dict_new)))
    (if (= tbl 0) (return 0))
    (field-put! MatCtx idx mc (+ saved-idx 1))
    (while (< (field-get MatCtx idx mc) nevs)
      (let* ((ci i64 (field-get MatCtx idx mc))
             (tag i64 (call-leaf ev-tag evs ci)))
        (if (= tag 20)
          (progn (field-put! MatCtx idx mc (+ ci 1)) (return tbl)))
        (if (or (!= tag 4) (>= (+ ci 2) nevs))
          (progn (tm_dec_ref tbl) (field-put! MatCtx idx mc saved-idx) (return 1)))
        (let ((kt i64 (call-leaf ev-tag evs (+ ci 1)))
              (vt i64 (call-leaf ev-tag evs (+ ci 2))))
          (if (or (and (!= kt 5) (!= kt 6)) (= vt 5) (= vt 6) (= vt 17) (= vt 19))
            (progn (tm_dec_ref tbl) (field-put! MatCtx idx mc saved-idx) (return 1)))
          (let ((k i64 (call-leaf mat-key-val src kt (call-leaf ev-meta evs (+ ci 1)) (call-leaf ev-val evs (+ ci 1)))))
            (if (= k 1) (progn (tm_dec_ref tbl) (field-put! MatCtx semantic_err mc 1) (return 0)))
            (if (= k 0) (progn (tm_dec_ref tbl) (return 0)))
            (let ((hask i32 (tm_dict_has tbl k)))
              (if (< hask 0) (progn (tm_dec_ref k) (tm_dec_ref tbl) (return 0)))
              (if (> hask 0) (progn (tm_dec_ref k) (tm_dec_ref tbl) (field-put! MatCtx semantic_err mc 1) (return 0))))
            (field-put! MatCtx idx mc (+ ci 3))
            (let ((v i64 (call-leaf mat-scalar mc vt (call-leaf ev-meta evs (+ ci 2)) (call-leaf ev-val evs (+ ci 2)))))
              (if (= v 0) (progn (tm_dec_ref k) (tm_dec_ref tbl) (return 0)))
              (let ((rc i32 (tm_dict_set tbl k v)))
                (tm_dec_ref k)
                (tm_dec_ref v)
                (if (< rc 0) (progn (tm_dec_ref tbl) (return 0)))))))))
    (tm_dec_ref tbl)
    (field-put! MatCtx semantic_err mc 1)
    (return 0)))

;; Iterative fallback for deeply nested arrays or complex inline tables (up to depth 32).
(def- mat-val-nested ((mc (ptr MatCtx mut) :borrowed) (evs (ptr u64) :borrowed)) -> i64
  (alloca-fixed frames
    (array ValFrame 34)
    :align
    8
    (alloca-fixed lfms
      (array FlagMap 34)
      :align
      8
      (alloca-fixed kb
        KeyBuf
        :align
        8
        (let ((sp i64 0)
              (want i64 1)
              (cur-val i64 0)
              (failed i64 0)
              (nevs i64 (field-get MatCtx n_evs mc)))
          (while (= failed 0)
            (cond
              ((!= cur-val 0)
               (if (= sp 0)
                 (return cur-val)
                 (let* ((top i64 (- sp 1))
                        (fk i64 (field-get ValFrame kind frames top))
                        (fobj i64 (field-get ValFrame obj frames top)))
                   (if (= fk 1)
                     (let ((rc i32 (tm_list_append fobj cur-val)))
                       (tm_dec_ref cur-val)
                       (set! cur-val 0)
                       (if (< rc 0) (set! failed 1)))
                     (let ((ki (ptr u64 mut) (field-get ValFrame kitems frames top))
                           (kl i64 (field-get ValFrame klen frames top)))
                       (field-put! ValFrame kitems frames top (null-ptr (ptr u64 mut)))
                       (field-put! ValFrame klen frames top 0)
                       (let ((v i64 cur-val))
                         (set! cur-val 0)
                         (let ((ist i64 (call-leaf insert-inline-kv fobj (ptr-add lfms top) (ptr-addr ki) kl v)))
                           (call-leaf free-u64 ki)
                           (if (< ist 0) (progn (field-put! MatCtx semantic_err mc 1) (set! failed 1))
                           (if (= ist 0) (set! failed 1))))))))))
              ((= want 1)
               (if (>= (field-get MatCtx idx mc) nevs)
                 (progn (field-put! MatCtx semantic_err mc 1) (set! failed 1))
                 (let* ((ci i64 (field-get MatCtx idx mc))
                        (tag i64 (call-leaf ev-tag evs ci))
                        (meta i64 (call-leaf ev-meta evs ci))
                        (val i64 (call-leaf ev-val evs ci)))
                   (field-put! MatCtx idx mc (+ ci 1))
                   (if (or (= tag 17) (= tag 19))
                     (let ((ps i64 (call-leaf push-container-frame frames lfms sp (if (= tag 17) 1 2))))
                       (cond
                         ((< ps 0)
                          (progn (field-put! MatCtx semantic_err mc 1) (set! failed 1)))
                         ((= ps 0) (set! failed 1))
                         (t (progn (set! sp (+ sp 1)) (set! want 0)))))
                     (let ((sv i64 (call-leaf mat-scalar mc tag meta val)))
                       (if (= sv 0) (set! failed 1) (progn (set! cur-val sv) (set! want 0))))))))
              (t
               (let* ((top i64 (- sp 1))
                      (fk i64 (field-get ValFrame kind frames top))
                      (ci i64 (field-get MatCtx idx mc)))
                 (if (>= ci nevs)
                   (progn (field-put! MatCtx semantic_err mc 1) (set! failed 1))
                   (let ((tag i64 (call-leaf ev-tag evs ci)))
                     (cond
                       ((= fk 1)
                        (if (= tag 18)
                          (progn
                            (field-put! MatCtx idx mc (+ ci 1))
                            (set! cur-val (field-get ValFrame obj frames top))
                            (set! sp top))
                          (set! want 1)))
                       ((= tag 20)
                        (progn
                          (field-put! MatCtx idx mc (+ ci 1))
                          (call-leaf fm-free (ptr-add lfms top))
                          (set! cur-val (field-get ValFrame obj frames top))
                          (set! sp top)))
                       ((!= tag 4)
                        (progn (field-put! MatCtx semantic_err mc 1) (set! failed 1)))
                       (t
                        (progn
                          (field-put! MatCtx idx mc (+ ci 1))
                          (cond
                            ((< (call-leaf kb-init-heap kb) 0)
                             (set! failed 1))
                            ((< (call-leaf collect-keys-heap mc evs kb) 0)
                             (progn
                               (if (= (tm_err_occ) 0) (field-put! MatCtx semantic_err mc 1))
                               (call-leaf kb-free-heap kb)
                               (set! failed 1)))
                            (t
                             (progn
                               (field-put! ValFrame kitems frames top (field-get KeyBuf items kb))
                               (field-put! ValFrame klen frames top (field-get KeyBuf len kb))
                               (field-put! ValFrame kcap frames top (field-get KeyBuf cap kb))
                               (set! want 1)))))))))))))
          (call-leaf unwind-frames frames lfms sp)
          (return 0))))))

;; Materializes any TOML value with zero-frame-overhead fast paths for scalars, flat arrays, and flat inline tables.
(def- mat-val-iter ((mc (ptr MatCtx mut) :borrowed) (evs (ptr u64) :borrowed)) -> i64
  (let ((nevs i64 (field-get MatCtx n_evs mc))
        (ci0 i64 (field-get MatCtx idx mc)))
    (if (>= ci0 nevs) (progn (field-put! MatCtx semantic_err mc 1) (return 0)))
    (let ((tag0 i64 (call-leaf ev-tag evs ci0)))
      (cond
        ((= tag0 17)
         (let ((fa i64 (call-leaf mat-flat-array mc evs)))
           (if (!= fa 1) (return fa))))
        ((= tag0 19)
         (let ((fi i64 (call-leaf mat-flat-itbl mc evs)))
           (if (!= fi 1) (return fi))))
        (t
         (progn
           (field-put! MatCtx idx mc (+ ci0 1))
           (return (call-leaf mat-scalar mc tag0 (call-leaf ev-meta evs ci0) (call-leaf ev-val evs ci0))))))))
  (return (call-leaf mat-val-nested mc evs)))

;; Reads key j from stack-first KeyBuf kb / sbuf.
(def- kb-get-stack ((kb (ptr KeyBuf) :borrowed) (sbuf (ptr u64) :borrowed) (j i64)) -> i64
  (let ((hi (ptr u64 mut) (field-get KeyBuf items kb)))
    (if (ptr-null? hi) (return (ptr-load-u64 sbuf j)) (return (ptr-load-u64 hi j)))))

;; Helper: ORs flag bit into root FlagMap fm / stack stab (each child call receives at most 1 ptr).
(def- root-fm-or ((fm (ptr FlagMap mut) :borrowed) (stab (ptr u64 mut) :borrowed) (p i64) (bit i64)) -> i64
  (if (ptr-null? (field-get FlagMap tab fm))
    (let ((cap i64 (field-get FlagMap cap fm))
          (used i64 (field-get FlagMap used fm)))
      (if (>= (* used 2) cap)
        (let ((ntab (ptr u64 mut) (call-leaf fm-alloc-rehash stab cap)))
          (if (ptr-null? ntab) (return -1))
          (field-put! FlagMap tab fm ntab)
          (field-put! FlagMap cap fm (* cap 2))
          (return (call-leaf fm-or-heap fm p bit)))
        (let ((added i64 (call-leaf fm-tab-or stab cap p bit)))
          (field-put! FlagMap used fm (+ used added))
          (return 0))))
    (return (call-leaf fm-or-heap fm p bit))))

;; Helper: appends container pointer p to root FlagMap pending list (stack spend up to 128, then heap).
(def- root-fm-add-pend ((fm (ptr FlagMap mut) :borrowed) (spend (ptr u64 mut) :borrowed) (p i64)) -> i64
  (if (ptr-null? (field-get FlagMap pending fm))
    (let ((plen i64 (field-get FlagMap pend_len fm))
          (pcap i64 (field-get FlagMap pend_cap fm)))
      (if (< plen pcap)
        (progn
          (ptr-put-u64! spend plen p)
          (field-put! FlagMap pend_len fm (+ plen 1))
          (return 0))
        (let ((np (ptr u64 mut) (call-leaf u64-alloc-copy spend plen (* pcap 2))))
          (if (ptr-null? np) (return -1))
          (field-put! FlagMap pending fm np)
          (field-put! FlagMap pend_cap fm (* pcap 2))
          (return (call-leaf fm-add-pend-heap fm p)))))
    (return (call-leaf fm-add-pend-heap fm p))))

;; Finalizes all pending dotted-key containers as FL_EXPLICIT inside root FlagMap fm/stab/spend.
(def- root-fm-finalize ((fm (ptr FlagMap mut) :borrowed) (stab (ptr u64 mut) :borrowed)
                        (spend (ptr u64) :borrowed)) -> i64
  (let ((plen i64 (field-get FlagMap pend_len fm)))
    (if (= plen 0) (return 0))
    (let ((hpend (ptr u64 mut) (field-get FlagMap pending fm))
          (i i64 0))
      (while (< i plen)
        (let ((p i64 (if (ptr-null? hpend) (ptr-load-u64 spend i) (ptr-load-u64 hpend i))))
          (if (ptr-null? (field-get FlagMap tab fm))
            (let ((cap i64 (field-get FlagMap cap fm))
                  (used i64 (field-get FlagMap used fm)))
              (if (>= (* used 2) cap)
                (let ((ntab (ptr u64 mut) (call-leaf fm-alloc-rehash stab cap)))
                  (if (ptr-null? ntab) (return -1))
                  (field-put! FlagMap tab fm ntab)
                  (field-put! FlagMap cap fm (* cap 2))
                  (if (< (call-leaf fm-or-heap fm p 1) 0) (return -1)))
                (let ((added i64 (call-leaf fm-tab-or stab cap p 1)))
                  (field-put! FlagMap used fm (+ used added)))))
            (if (< (call-leaf fm-or-heap fm p 1) 0) (return -1))))
        (set! i (+ i 1)))
      (field-put! FlagMap pend_len fm 0)
      (return 0))))

;; Processes a top-level [table] (is_aot=0) or [[array-of-tables]] (is_aot=1) header with stack-first keys.
(def- handle-header-ev ((mc (ptr MatCtx mut) :borrowed) (evs (ptr u64) :borrowed)
                        (fm (ptr FlagMap mut) :borrowed) (stab (ptr u64 mut) :borrowed)
                        (spend (ptr u64) :borrowed) (root i64) (is-aot i64)) -> i64
  (if (< (call-leaf root-fm-finalize fm stab spend) 0) (return 0))
  (alloca-fixed kb
    KeyBuf
    :align
    8
    (alloca-fixed ksbuf
      (array u64 8)
      :align
      8
      (call-leaf kb-init-stack kb)
      (let ((nevs i64 (field-get MatCtx n_evs mc))
            (out-hdr i64 0))
        (if (or (< (call-leaf collect-keys-stack mc evs kb ksbuf) 0)
                (>= (field-get MatCtx idx mc) nevs)
                (!= (call-leaf ev-tag evs (field-get MatCtx idx mc)) 3))
          (progn
            (if (= (tm_err_occ) 0) (field-put! MatCtx semantic_err mc 1))
            (call-leaf kb-free-stack kb ksbuf)
            (return 0)))
        (field-put! MatCtx idx mc (+ (field-get MatCtx idx mc) 1))
        (let ((klen i64 (field-get KeyBuf len kb))
              (cont i64 root)
              (j i64 0)
              (ok i64 1))
          (while (and (< (+ j 1) klen) (= ok 1))
            (if (!= (bit-and (call-leaf fm-get-root fm stab cont) 2) 0)
              (progn (field-put! MatCtx semantic_err mc 1) (set! ok 0))
              (let* ((key i64 (call-leaf kb-get-stack kb ksbuf j))
                     (nxt i64 (tm_dict_get_err cont key)))
                (if (= nxt 0)
                  (if (!= (tm_err_occ) 0) (set! ok 0)
                    (let ((nd i64 (tm_dict_new)))
                      (if (or (= nd 0) (< (tm_dict_set cont key nd) 0))
                        (progn (call-leaf tm-xdecref nd) (set! ok 0))
                        (progn (tm_dec_ref nd) (set! nxt nd)))))
                  (if (!= (call-leaf tm-is-type nxt (extern-addr tm_ty_list)) 0)
                    (if (!= (bit-and (call-leaf fm-get-root fm stab nxt) 2) 0)
                      (progn (field-put! MatCtx semantic_err mc 1) (set! ok 0))
                      (let ((ln i64 (tm_list_size nxt)))
                        (if (<= ln 0)
                          (progn (field-put! MatCtx semantic_err mc 1) (set! ok 0))
                          (set! nxt (tm_list_get nxt (- ln 1))))))))
                (if (= ok 1)
                  (if (or (= (call-leaf tm-is-type nxt (extern-addr tm_ty_dict)) 0)
                          (!= (bit-and (call-leaf fm-get-root fm stab nxt) 2) 0))
                    (progn (field-put! MatCtx semantic_err mc 1) (set! ok 0))
                    (set! cont nxt)))))
            (set! j (+ j 1)))
          (if (= ok 1)
            (let* ((lk i64 (call-leaf kb-get-stack kb ksbuf (- klen 1)))
                   (ex i64 (tm_dict_get_err cont lk)))
              (cond
                ((= is-aot 0)
                 (if (!= ex 0)
                   (if (or (= (call-leaf tm-is-type ex (extern-addr tm_ty_dict)) 0)
                           (!= (bit-and (call-leaf fm-get-root fm stab ex) 3) 0))
                     (field-put! MatCtx semantic_err mc 1)
                     (if (= (call-leaf root-fm-or fm stab ex 1) 0) (set! out-hdr ex)))
                   (if (= (tm_err_occ) 0)
                     (let ((nd i64 (tm_dict_new)))
                       (if (and (!= nd 0) (= (tm_dict_set cont lk nd) 0) (= (call-leaf root-fm-or fm stab nd 1) 0))
                         (set! out-hdr nd))
                       (call-leaf tm-xdecref nd)))))
                ((!= ex 0)
                 (if (or (= (call-leaf tm-is-type ex (extern-addr tm_ty_list)) 0)
                         (!= (bit-and (call-leaf fm-get-root fm stab ex) 2) 0))
                   (field-put! MatCtx semantic_err mc 1)
                   (let ((nd i64 (tm_dict_new)))
                     (if (and (!= nd 0) (= (tm_list_append ex nd) 0) (= (call-leaf root-fm-or fm stab ex 1) 0))
                       (set! out-hdr nd))
                     (call-leaf tm-xdecref nd))))
                (t
                 (if (= (tm_err_occ) 0)
                   (let ((nl i64 (tm_list_new 1)) (nd i64 (tm_dict_new)))
                     (if (and (!= nl 0) (!= nd 0))
                       (progn
                         (tm_list_set nl 0 nd)
                         (if (and (= (tm_dict_set cont lk nl) 0) (= (call-leaf root-fm-or fm stab nl 1) 0))
                           (set! out-hdr nd))
                         (tm_dec_ref nl))
                       (progn (call-leaf tm-xdecref nl) (call-leaf tm-xdecref nd)))))))))
          (call-leaf kb-free-stack kb ksbuf)
          (return out-hdr))))))

;; Processes a top-level key = value event under cur_hdr with stack-first KeyBuf (zero malloc).
(def- handle-kv-ev ((mc (ptr MatCtx mut) :borrowed) (evs (ptr u64) :borrowed)
                    (fm (ptr FlagMap mut) :borrowed) (stab (ptr u64 mut) :borrowed)
                    (spend (ptr u64 mut) :borrowed) (cur-hdr i64)) -> i64
  (alloca-fixed kb
    KeyBuf
    :align
    8
    (alloca-fixed ksbuf
      (array u64 8)
      :align
      8
      (call-leaf kb-init-stack kb)
      (if (< (call-leaf collect-keys-stack mc evs kb ksbuf) 0)
        (progn
          (if (= (tm_err_occ) 0) (field-put! MatCtx semantic_err mc 1))
          (call-leaf kb-free-stack kb ksbuf)
          (return 0)))
      (let ((v i64 (call-leaf mat-val-iter mc evs)))
        (if (= v 0) (progn (call-leaf kb-free-stack kb ksbuf) (return 0)))
        (let ((klen i64 (field-get KeyBuf len kb))
              (cont i64 cur-hdr)
              (j i64 0)
              (ok i64 1))
          (while (and (< (+ j 1) klen) (= ok 1))
            (if (!= (bit-and (call-leaf fm-get-root fm stab cont) 2) 0)
              (progn (field-put! MatCtx semantic_err mc 1) (set! ok 0))
              (let* ((key i64 (call-leaf kb-get-stack kb ksbuf j))
                     (nxt i64 (tm_dict_get_err cont key)))
                (if (= nxt 0)
                  (if (!= (tm_err_occ) 0) (set! ok 0)
                    (let ((nd i64 (tm_dict_new)))
                      (if (or (= nd 0) (< (tm_dict_set cont key nd) 0))
                        (progn (call-leaf tm-xdecref nd) (set! ok 0))
                        (progn (tm_dec_ref nd) (set! nxt nd)))))
                  (if (!= (call-leaf tm-is-type nxt (extern-addr tm_ty_list)) 0)
                    (if (!= (bit-and (call-leaf fm-get-root fm stab nxt) 3) 0)
                      (progn (field-put! MatCtx semantic_err mc 1) (set! ok 0))
                      (let ((ln i64 (tm_list_size nxt)))
                        (if (<= ln 0)
                          (progn (field-put! MatCtx semantic_err mc 1) (set! ok 0))
                          (set! nxt (tm_list_get nxt (- ln 1))))))))
                (if (= ok 1)
                  (cond
                    ((or (= (call-leaf tm-is-type nxt (extern-addr tm_ty_dict)) 0)
                         (!= (bit-and (call-leaf fm-get-root fm stab nxt) 3) 0))
                     (progn (field-put! MatCtx semantic_err mc 1) (set! ok 0)))
                    ((< (call-leaf root-fm-add-pend fm spend nxt) 0)
                     (set! ok 0))
                    (t (set! cont nxt))))))
            (set! j (+ j 1)))
          (if (= ok 1)
            (let* ((lk i64 (call-leaf kb-get-stack kb ksbuf (- klen 1)))
                   (hask i32 (tm_dict_has cont lk)))
              (cond
                ((< hask 0) (set! ok 0))
                ((> hask 0)
                 (progn (field-put! MatCtx semantic_err mc 1) (set! ok 0)))
                ((< (tm_dict_set cont lk v) 0) (set! ok 0))
                (t
                 (if (or (!= (call-leaf tm-is-type v (extern-addr tm_ty_dict)) 0)
                         (!= (call-leaf tm-is-type v (extern-addr tm_ty_list)) 0))
                   (if (< (call-leaf root-fm-or fm stab v 2) 0) (set! ok 0)))))))
          (tm_dec_ref v)
          (call-leaf kb-free-stack kb ksbuf)
          (return ok))))))

;; Scans raw UTF-8 bytes for '\r' (0x0d) using 8-byte SWAR; only allocates copy if '\r' is present.
(def- maybe-normalize-crlf ((raw-addr i64) (raw-len i64) (out-len (ptr i64 mut) :borrowed)) -> (ptr u8 mut)
  (let ((s (slice u8) (slice-from-addr raw-addr raw-len)))
    (let ((i i64 0) (has-cr i64 0) (lim8 i64 (- raw-len 7)))
      (while (and (< i lim8) (= has-cr 0))
        (let* ((w i64 (load-u64 s i))
               (x i64 (bit-xor w 940422246894996749))
               (z i64 (bit-and (bit-and (- x 72340172838076673) (bit-not x)) -9187201950435737472)))
          (if (!= z 0) (set! has-cr 1)))
        (set! i (+ i 8)))
      (while (and (< i raw-len) (= has-cr 0))
        (if (= (at s i) 13) (set! has-cr 1))
        (set! i (+ i 1)))
      (if (= has-cr 0)
        (progn (ptr-put-i64! out-len 0 raw-len) (return (null-ptr (ptr u8 mut)))))
      (let ((nb (ptr u8 mut) (call-leaf alloc-u8 (+ raw-len 1))))
        (if (ptr-null? nb)
          (progn (ptr-put-i64! out-len 0 -1) (tm_err_nomem) (return (null-ptr (ptr u8 mut)))))
        (let ((k i64 0) (j i64 0))
          (while (< k raw-len)
            (let ((b i64 (at s k)))
              (if (not (and (= b 13) (< (+ k 1) raw-len) (= (at s (+ k 1)) 10)))
                (progn (ptr-put-u8! nb j b) (set! j (+ j 1)))))
            (set! k (+ k 1)))
          (ptr-put-i64! out-len 0 j)
          (return nb))))))

;; Runs lex_toml_tape with GIL released using stack-tape first, overflowing to heap only when > 8 KiB.
(def- run-lex-with-tape ((active-src i64) (src-len i64) (stape (ptr u64 mut) :borrowed)
                         (out-tbytes (ptr i64 mut) :borrowed)) -> (ptr u64 mut)
  (alloca-fixed stk (array u8 448) :align 8
    (let ((ts0 i64 (tm_gil_save)))
      (let ((tb0 i64 (tm_lex active-src src-len stape 8192 stk 448)))
        (tm_gil_restore ts0)
        (if (!= tb0 -2)
          (progn (ptr-put-i64! out-tbytes 0 tb0) (return (null-ptr (ptr u64 mut)))))))
    (let ((tcap i64 16384)
          (tape (ptr u64 mut) (call-leaf alloc-u64 16384)))
      (if (ptr-null? tape)
        (progn (ptr-put-i64! out-tbytes 0 -1) (tm_err_nomem) (return (null-ptr (ptr u64 mut)))))
      (let ((tbytes i64 0) (done i64 0))
        (while (= done 0)
          (let ((ts i64 (tm_gil_save)))
            (set! tbytes (tm_lex active-src src-len tape tcap stk 448))
            (tm_gil_restore ts))
          (if (!= tbytes -2)
            (set! done 1)
            (let ((ncap i64 (* tcap 2)))
              (if (> ncap 268435456)
                (progn (set! tbytes -10) (set! done 1))
                (let ((nt (ptr u64 mut) (call-leaf alloc-u64 ncap)))
                  (call-leaf free-u64 tape)
                  (if (ptr-null? nt)
                    (progn (ptr-put-i64! out-tbytes 0 -1) (tm_err_nomem) (return (null-ptr (ptr u64 mut)))))
                  (set! tape nt)
                  (set! tcap ncap))))))
        (ptr-put-i64! out-tbytes 0 tbytes)
        (return tape)))))

;; Fast path for single-segment top-level key = value (95% of TOML entries; zero KeyBuf/alloca overhead).
;; Returns inserted PyObject* v (borrowed, already owned by cur-hdr) on success, or 0 on error.
(def- handle-single-kv ((mc (ptr MatCtx mut) :borrowed) (evs (ptr u64) :borrowed)
                        (cur-hdr i64) (ki-idx i64)) -> i64
  (let* ((src i64 (field-get MatCtx src mc))
         (k i64 (tm_uni_from (+ src (call-leaf ev-val evs ki-idx)) (call-leaf ev-meta evs ki-idx))))
    (if (= k 0) (return 0))
    (field-put! MatCtx idx mc (+ ki-idx 1))
    (let ((v i64 (call-leaf mat-val-iter mc evs)))
      (if (= v 0) (progn (tm_dec_ref k) (return 0)))
      (let ((hask i32 (tm_dict_has cur-hdr k)))
        (if (< hask 0) (progn (tm_dec_ref k) (tm_dec_ref v) (return 0)))
        (if (> hask 0) (progn (tm_dec_ref k) (tm_dec_ref v) (field-put! MatCtx semantic_err mc 1) (return 0)))
        (let ((rc i32 (tm_dict_set cur-hdr k v)))
          (tm_dec_ref k)
          (tm_dec_ref v)
          (if (< rc 0) (return 0))
          (return v))))))

;; Walks the full top-level event tape using stack-first FlagMap and returns root dict.
(def- materialize-root ((src-addr i64) (evs (ptr u64) :borrowed) (n-evs i64)
                        (out-sem (ptr i64 mut) :borrowed)) -> i64
  (let ((root i64 (tm_dict_new)))
    (if (= root 0) (return 0))
    (alloca-fixed fm
      FlagMap
      :align
      8
      (alloca-fixed stab
        (array u64 256)
        :align
        8
        (alloca-fixed spend
          (array u64 32)
          :align
          8
          (call-leaf fm-init-empty fm 128 32)
          (alloca-fixed mc
            MatCtx
            :align
            8
            (field-put! MatCtx src mc src-addr)
            (field-put! MatCtx n_evs mc n-evs)
            (field-put! MatCtx idx mc 0)
            (field-put! MatCtx semantic_err mc 0)
            (field-put! MatCtx max_key_parts mc (call-leaf effective-max-key-parts))
            (field-put! MatCtx dt_date mc 0)
            (field-put! MatCtx dt_time mc 0)
            (field-put! MatCtx dt_datetime mc 0)
            (field-put! MatCtx dt_timedelta mc 0)
            (field-put! MatCtx dt_timezone mc 0)
            (field-put! MatCtx dt_utc mc 0)
            (let ((cur-hdr i64 root)
                  (stop i64 0))
              (while (and (< (field-get MatCtx idx mc) n-evs) (= stop 0))
                (let* ((ci i64 (field-get MatCtx idx mc))
                       (tag i64 (call-leaf ev-tag evs ci)))
                  (cond
                    ((= tag 21) (set! stop 1))
                    ((or (= tag 1) (= tag 2))
                     (progn
                       (field-put! MatCtx idx mc (+ ci 1))
                       (let ((nh i64 (call-leaf handle-header-ev mc evs fm stab spend root (if (= tag 2) 1 0))))
                         (if (or (= nh 0) (!= (field-get MatCtx semantic_err mc) 0) (!= (tm_err_occ) 0))
                           (set! stop 1)
                           (set! cur-hdr nh)))))
                    ((= tag 4)
                     (let ((fast i64 0) (vt i64 0))
                       (if (and (< (+ ci 2) n-evs) (= (call-leaf ev-tag evs (+ ci 1)) 5))
                         (progn
                           (set! vt (call-leaf ev-tag evs (+ ci 2)))
                           (if (and (!= vt 5) (!= vt 6)) (set! fast 1))))
                       (if (= fast 1)
                         (let ((vv i64 (call-leaf handle-single-kv mc evs cur-hdr (+ ci 1))))
                           (if (or (= vv 0) (!= (field-get MatCtx semantic_err mc) 0) (!= (tm_err_occ) 0))
                             (set! stop 1)
                             (if (or (= vt 17) (= vt 19))
                               (if (< (call-leaf root-fm-or fm stab vv 2) 0) (set! stop 1)))))
                         (progn
                           (field-put! MatCtx idx mc (+ ci 1))
                           (if (or (= (call-leaf handle-kv-ev mc evs fm stab spend cur-hdr) 0)
                                   (!= (field-get MatCtx semantic_err mc) 0)
                                   (!= (tm_err_occ) 0))
                             (set! stop 1))))))
                    (t
                     (progn (field-put! MatCtx semantic_err mc 1) (set! stop 1)))))))
            (call-leaf dt-free mc)
            (call-leaf fm-free fm)
            (ptr-put-i64! out-sem 0 (field-get MatCtx semantic_err mc))
            (if (or (!= (tm_err_occ) 0) (!= (field-get MatCtx semantic_err mc) 0))
              (progn (tm_dec_ref root) (return 0)))
            (return root)))))))

;; Raises TypeError("Expected str object, not '<type>'") using pure abi3 __name__ lookup.
(def- tm-raise-not-str ((o i64)) -> i64
  (let ((os (slice u8) (slice-from-addr o 16)))
    (let ((tp i64 (load-u64 os 8)))
      (alloca-fixed buf (array u8 160) :align 1
        (alloca-fixed nlen (array i64 1) :align 8
          (let ((pos i64 0) (pn i64 (len tm_s_str_pfx)))
            (while (and (< pos pn) (!= (at tm_s_str_pfx pos) 0))
              (ptr-put-u8! buf pos (at tm_s_str_pfx pos))
              (set! pos (+ pos 1)))
            (let ((nm-obj i64 (tm_getattr_s tp tm_s_dunder_name)))
              (if (= nm-obj 0)
                (tm_err_clear)
                (let ((na i64 (tm_uni_utf8 nm-obj nlen)))
                  (if (= na 0)
                    (tm_err_clear)
                    (let ((nl i64 (ptr-load-i64 nlen 0)))
                      (let ((cl i64 (if (< nl 120) nl 120)))
                        (if (> cl 0)
                          (let ((ns (slice u8) (slice-from-addr na nl)))
                            (if (< cl nl)
                              (while (and (> cl 0) (= (bit-and (at ns cl) 192) 128))
                                (set! cl (- cl 1))))
                            (let ((k i64 0))
                              (while (< k cl)
                                (ptr-put-u8! buf pos (at ns k))
                                (set! pos (+ pos 1))
                                (set! k (+ k 1)))))))))
                  (tm_dec_ref nm-obj))))
            (ptr-put-u8! buf pos 39)
            (ptr-put-u8! buf (+ pos 1) 0)
            (tm_err_set_s (call-leaf tm-load-exc (extern-addr tm_exc_type)) buf)
            (return 0)))))))

;; METH_FASTCALL entrypoint for tomli_tape.loads_fast(s, parse_float, fallback) -> dict.
(def am_pyfn_loads_fast ((self i64) (args (ptr u64)) (nargs i64)) -> i64
  (attrs (link-name "am_pyfn_loads_fast"))
  (if (!= nargs 3)
    (progn
      (tm_err_set_s (call-leaf tm-load-exc (extern-addr tm_exc_type)) tm_s_argc)
      (return 0)))
  (let* ((s-obj i64 (ptr-load-u64 args 0))
         (pf i64 (ptr-load-u64 args 1))
         (fb i64 (ptr-load-u64 args 2)))
    (if (= (call-leaf tm-is-type s-obj (extern-addr tm_ty_unicode)) 0)
      (return (call-leaf tm-raise-not-str s-obj)))
    (if (!= pf (extern-addr tm_ty_float))
      (return (call-leaf tm-call-2 fb s-obj pf)))
    (alloca-fixed io (array i64 3) :align 8
      (let ((raw-addr i64 (tm_uni_utf8 s-obj io)))
        (if (= raw-addr 0)
          (if (!= (tm_err_matches (call-leaf tm-load-exc (extern-addr tm_exc_uenc))) 0)
            (progn (tm_err_clear) (return (call-leaf tm-call-2 fb s-obj pf)))
            (return 0)))
        (let ((raw-len i64 (ptr-load-i64 io 0)))
          (if (> raw-len 2147483647)
            (return (call-leaf tm-call-2 fb s-obj pf)))
          (let ((norm-buf (ptr u8 mut) (call-leaf maybe-normalize-crlf raw-addr raw-len io)))
            (let ((src-len i64 (ptr-load-i64 io 0)))
              (if (< src-len 0) (return 0))
              (alloca-fixed stape (array u64 1024) :align 8
                (let* ((active-src i64 (if (ptr-null? norm-buf) raw-addr (ptr-addr norm-buf)))
                       (htape (ptr u64 mut) (call-leaf run-lex-with-tape active-src src-len stape io))
                       (tbytes i64 (ptr-load-i64 io 0)))
                  (if (and (< tbytes 0) (!= (tm_err_occ) 0))
                    (progn
                      (if (not (ptr-null? htape)) (call-leaf free-u64 htape))
                      (if (not (ptr-null? norm-buf)) (call-leaf free-u8 norm-buf))
                      (return 0)))
                  (if (< tbytes 0)
                    (progn
                      (if (not (ptr-null? htape)) (call-leaf free-u64 htape))
                      (if (not (ptr-null? norm-buf)) (call-leaf free-u8 norm-buf))
                      (return (call-leaf tm-call-2 fb s-obj pf))))
                  (let* ((nevs i64 (/ tbytes 16))
                         (root i64 (if (ptr-null? htape)
                                     (call-leaf materialize-root active-src stape nevs io)
                                     (call-leaf materialize-root active-src htape nevs io)))
                         (sem i64 (ptr-load-i64 io 0)))
                    (if (not (ptr-null? htape)) (call-leaf free-u64 htape))
                    (if (not (ptr-null? norm-buf)) (call-leaf free-u8 norm-buf))
                    (if (!= (tm_err_occ) 0) (return 0))
                    (if (!= sem 0) (return (call-leaf tm-call-2 fb s-obj pf)))
                    (return root)))))))))))
