;;; examples/markupsafe_pilot/html_escape.als -- Zero-GC Typed Alien-S v128 SIMD HTML escaper kernel.
;;; Compiles via `alien --alien-s --allow-fp-simd --verify-ir` across x86-64, AArch64, and Wasm32,
;;; and is shared across Python (pallets/markupsafe), Node.js (component/escape-html), and Wasm targets.

;; Branchless extra-byte lookup table for quote_style=0 (MarkupSafe: '"' -> &#34; (+4), '&'/'\'' (+4), '<'/'>' (+3)).
(const-table HTML_EX0 (array u8 256)
  (0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
   0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
   0 0 4 0 0 0 4 4 0 0 0 0 0 0 0 0
   0 0 0 0 0 0 0 0 0 0 0 0 3 0 3 0
   0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
   0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
   0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
   0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
   0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
   0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
   0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
   0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
   0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
   0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
   0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
   0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0))

;; Branchless extra-byte lookup table for quote_style=1 (escape-html: '"' -> &quot; (+5), '&'/'\'' (+4), '<'/'>' (+3)).
(const-table HTML_EX1 (array u8 256)
  (0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
   0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
   0 0 5 0 0 0 4 4 0 0 0 0 0 0 0 0
   0 0 0 0 0 0 0 0 0 0 0 0 3 0 3 0
   0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
   0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
   0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
   0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
   0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
   0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
   0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
   0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
   0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
   0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
   0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
   0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0))

;; Computes exact escaped UTF-8 output length for src (quote_style: 0 = &#34;, 1 = &quot;) using branchless 16-byte v128 SIMD.
(def html_escape_len ((src (slice u8)) (quote_style i64)) -> i64
  (let* ((n i64 (len src))
         (extra i64 0)
         (i i64 0)
         (v_amp u8x16 (v128-splat-u8 38))
         (v_lt u8x16 (v128-splat-u8 60))
         (v_gt u8x16 (v128-splat-u8 62))
         (v_dq u8x16 (v128-splat-u8 34))
         (v_sq u8x16 (v128-splat-u8 39))
         (vz u8x16 (v128-splat-u8 0))
         (dq_ex i64 (if (= quote_style 0) 4 5)))
    (while (<= (+ i 16) n)
      (let* ((c3 u8x16 vz)
             (c4 u8x16 vz)
             (cd u8x16 vz)
             (chunks i64 0))
        ;; At most 2 matches/lane/chunk -> 127 chunks * 2 = 254 <= 255 unsigned u8.
        (while (and (< chunks 127) (<= (+ i 16) n))
          (let ((v u8x16 (load-v128-u8 src i)))
            (set! c3 (v128-i8x16-sub (v128-i8x16-sub c3 (v128-i8x16-eq v v_lt)) (v128-i8x16-eq v v_gt)))
            (set! c4 (v128-i8x16-sub (v128-i8x16-sub c4 (v128-i8x16-eq v v_amp)) (v128-i8x16-eq v v_sq)))
            (set! cd (v128-i8x16-sub cd (v128-i8x16-eq v v_dq))))
          (set! i (+ i 16))
          (set! chunks (+ chunks 1)))
        (let* ((a3 i16x8 (v128-i16x8-add (v128-widen-lo-u8->i16 c3) (v128-widen-hi-u8->i16 c3)))
               (n3 i64 (v128-reduce-add-i32 (v128-i32x4-add (v128-widen-lo-i16->i32 a3) (v128-widen-hi-i16->i32 a3))))
               (a4 i16x8 (v128-i16x8-add (v128-widen-lo-u8->i16 c4) (v128-widen-hi-u8->i16 c4)))
               (n4 i64 (v128-reduce-add-i32 (v128-i32x4-add (v128-widen-lo-i16->i32 a4) (v128-widen-hi-i16->i32 a4))))
               (ad i16x8 (v128-i16x8-add (v128-widen-lo-u8->i16 cd) (v128-widen-hi-u8->i16 cd)))
               (nd i64 (v128-reduce-add-i32 (v128-i32x4-add (v128-widen-lo-i16->i32 ad) (v128-widen-hi-i16->i32 ad)))))
          (set! extra (+ extra (+ (* 3 n3) (+ (* 4 n4) (* dq_ex nd))))))))
    (if (= quote_style 0)
      (while (< i n)
        (set! extra (+ extra (table-ref HTML_EX0 (at src i))))
        (set! i (+ i 1)))
      (while (< i n)
        (set! extra (+ extra (table-ref HTML_EX1 (at src i))))
        (set! i (+ i 1))))
    (return (+ n extra))))

;; Writes HTML-escaped UTF-8 bytes from src into dst using 16-byte v128 SIMD clean-chunk copies and inline entity stores.
(def html_escape_write ((src (slice u8)) (dst (slice u8 mut)) (quote_style i64)) -> i64
  (let* ((n i64 (len src))
         (cap i64 (len dst))
         (i i64 0)
         (o i64 0)
         (v_amp u8x16 (v128-splat-u8 38))
         (v_lt u8x16 (v128-splat-u8 60))
         (v_gt u8x16 (v128-splat-u8 62))
         (v_dq u8x16 (v128-splat-u8 34))
         (v_sq u8x16 (v128-splat-u8 39)))
    (while (< i n)
      (while (<= (+ i 16) n)
        (let* ((v u8x16 (load-v128-u8 src i))
               (m u8x16 (v128-u8x16-or
                          (v128-u8x16-or (v128-i8x16-eq v v_amp) (v128-i8x16-eq v v_lt))
                          (v128-u8x16-or (v128-i8x16-eq v v_gt)
                                         (v128-u8x16-or (v128-i8x16-eq v v_dq) (v128-i8x16-eq v v_sq))))))
          (if (= (bit-or (bit-or (v128-extract-i32 m 0) (v128-extract-i32 m 1))
                         (bit-or (v128-extract-i32 m 2) (v128-extract-i32 m 3))) 0)
            (progn
              (if (> (+ o 16) cap) (return -1))
              (put-v128-u8! dst o v)
              (set! i (+ i 16))
              (set! o (+ o 16)))
            (break))))
      (let ((end i64 (if (< (+ i 16) n) (+ i 16) n)))
        (while (< i end)
          (let ((c i64 (at src i)))
            (set! i (+ i 1))
            (cond
              ((or (> c 62) (< c 34))
               (progn
                 (if (>= o cap) (return -1))
                 (put! dst o c)
                 (set! o (+ o 1))))
              ((= c 38)
               (progn
                 (if (> (+ o 5) cap) (return -1))
                 (put-u32! dst o 1886216486)
                 (put! dst (+ o 4) 59)
                 (set! o (+ o 5))))
              ((= c 60)
               (progn
                 (if (> (+ o 4) cap) (return -1))
                 (put-u32! dst o 997485606)
                 (set! o (+ o 4))))
              ((= c 62)
               (progn
                 (if (> (+ o 4) cap) (return -1))
                 (put-u32! dst o 997484326)
                 (set! o (+ o 4))))
              ((= c 39)
               (progn
                 (if (> (+ o 5) cap) (return -1))
                 (put-u32! dst o 959652646)
                 (put! dst (+ o 4) 59)
                 (set! o (+ o 5))))
              ((= c 34)
               (if (= quote_style 0)
                 (progn
                   (if (> (+ o 5) cap) (return -1))
                   (put-u32! dst o 875766566)
                   (put! dst (+ o 4) 59)
                   (set! o (+ o 5)))
                 (progn
                   (if (> (+ o 6) cap) (return -1))
                   (put-u32! dst o 1869967654)
                   (put-u16! dst (+ o 4) 15220)
                   (set! o (+ o 6)))))
              (t
               (progn
                 (if (>= o cap) (return -1))
                 (put! dst o c)
                 (set! o (+ o 1)))))))))
    (return o)))

;; Computes exact escaped UTF-16 code-unit length for LE UTF-16 bytes in src using 8-lane v128 SIMD.
(def html_escape_utf16_len ((src (slice u8)) (quote_style i64)) -> i64
  (let* ((nb i64 (len src))
         (nu i64 (/ nb 2))
         (extra i64 0)
         (i i64 0)
         (v_amp i16x8 (v128-splat-i16 38))
         (v_lt i16x8 (v128-splat-i16 60))
         (v_gt i16x8 (v128-splat-i16 62))
         (v_dq i16x8 (v128-splat-i16 34))
         (v_sq i16x8 (v128-splat-i16 39))
         (vz i16x8 (v128-splat-i16 0))
         (dq_ex i64 (if (= quote_style 0) 4 5)))
    (while (<= (+ i 8) nu)
      (let* ((c3 i16x8 vz)
             (c4 i16x8 vz)
             (cd i16x8 vz)
             (chunks i64 0))
        ;; Signed i16 accumulator holds up to 32,767; 4,096 chunks * 2 = 8,192 << 32,767.
        (while (and (< chunks 4096) (<= (+ i 8) nu))
          (let ((v u8x16 (load-v128-u8 src (* i 2))))
            (set! c3 (v128-i16x8-sub (v128-i16x8-sub c3 (v128-i16x8-eq v v_lt)) (v128-i16x8-eq v v_gt)))
            (set! c4 (v128-i16x8-sub (v128-i16x8-sub c4 (v128-i16x8-eq v v_amp)) (v128-i16x8-eq v v_sq)))
            (set! cd (v128-i16x8-sub cd (v128-i16x8-eq v v_dq))))
          (set! i (+ i 8))
          (set! chunks (+ chunks 1)))
        (let* ((s3 i64 (v128-reduce-add-i32 (v128-i32x4-add (v128-widen-lo-i16->i32 c3) (v128-widen-hi-i16->i32 c3))))
               (s4 i64 (v128-reduce-add-i32 (v128-i32x4-add (v128-widen-lo-i16->i32 c4) (v128-widen-hi-i16->i32 c4))))
               (sd i64 (v128-reduce-add-i32 (v128-i32x4-add (v128-widen-lo-i16->i32 cd) (v128-widen-hi-i16->i32 cd)))))
          (set! extra (+ extra (+ (* 3 s3) (+ (* 4 s4) (* dq_ex sd))))))))
    (if (= quote_style 0)
      (while (< i nu)
        (let ((u i64 (load-u16 src (* i 2))))
          (if (< u 256) (set! extra (+ extra (table-ref HTML_EX0 u)))))
        (set! i (+ i 1)))
      (while (< i nu)
        (let ((u i64 (load-u16 src (* i 2))))
          (if (< u 256) (set! extra (+ extra (table-ref HTML_EX1 u)))))
        (set! i (+ i 1))))
    (return (+ nu extra))))

;; Writes HTML-escaped LE UTF-16 code units from src into dst using 8-lane v128 SIMD clean-chunk copies.
(def html_escape_utf16_write ((src (slice u8)) (dst (slice u8 mut)) (quote_style i64)) -> i64
  (let* ((nu i64 (/ (len src) 2))
         (cap i64 (/ (len dst) 2))
         (i i64 0)
         (o i64 0)
         (v_amp i16x8 (v128-splat-i16 38))
         (v_lt i16x8 (v128-splat-i16 60))
         (v_gt i16x8 (v128-splat-i16 62))
         (v_dq i16x8 (v128-splat-i16 34))
         (v_sq i16x8 (v128-splat-i16 39))
         (vz i16x8 (v128-splat-i16 0)))
    (while (< i nu)
      (while (<= (+ i 8) nu)
        (let* ((v u8x16 (load-v128-u8 src (* i 2)))
               (m0 i16x8 (v128-i16x8-sub (v128-i16x8-sub vz (v128-i16x8-eq v v_amp)) (v128-i16x8-eq v v_lt)))
               (m1 i16x8 (v128-i16x8-sub (v128-i16x8-sub m0 (v128-i16x8-eq v v_gt)) (v128-i16x8-eq v v_dq)))
               (m i16x8 (v128-i16x8-sub m1 (v128-i16x8-eq v v_sq))))
          (if (= (bit-or (bit-or (v128-extract-i32 m 0) (v128-extract-i32 m 1))
                         (bit-or (v128-extract-i32 m 2) (v128-extract-i32 m 3))) 0)
            (progn
              (if (> (+ o 8) cap) (return -1))
              (put-v128-u8! dst (* o 2) v)
              (set! i (+ i 8))
              (set! o (+ o 8)))
            (break))))
      (let ((end i64 (if (< (+ i 8) nu) (+ i 8) nu)))
        (while (< i end)
          (let ((u i64 (load-u16 src (* i 2))))
            (set! i (+ i 1))
            (cond
              ((or (> u 62) (< u 34))
               (progn
                 (if (>= o cap) (return -1))
                 (put-u16! dst (* o 2) u)
                 (set! o (+ o 1))))
              ((= u 38)
               (progn
                 (if (> (+ o 5) cap) (return -1))
                 (put-u16! dst (* o 2) 38) (put-u16! dst (* (+ o 1) 2) 97)
                 (put-u16! dst (* (+ o 2) 2) 109) (put-u16! dst (* (+ o 3) 2) 112)
                 (put-u16! dst (* (+ o 4) 2) 59) (set! o (+ o 5))))
              ((= u 60)
               (progn
                 (if (> (+ o 4) cap) (return -1))
                 (put-u16! dst (* o 2) 38) (put-u16! dst (* (+ o 1) 2) 108)
                 (put-u16! dst (* (+ o 2) 2) 116) (put-u16! dst (* (+ o 3) 2) 59)
                 (set! o (+ o 4))))
              ((= u 62)
               (progn
                 (if (> (+ o 4) cap) (return -1))
                 (put-u16! dst (* o 2) 38) (put-u16! dst (* (+ o 1) 2) 103)
                 (put-u16! dst (* (+ o 2) 2) 116) (put-u16! dst (* (+ o 3) 2) 59)
                 (set! o (+ o 4))))
              ((= u 39)
               (progn
                 (if (> (+ o 5) cap) (return -1))
                 (put-u16! dst (* o 2) 38) (put-u16! dst (* (+ o 1) 2) 35)
                 (put-u16! dst (* (+ o 2) 2) 51) (put-u16! dst (* (+ o 3) 2) 57)
                 (put-u16! dst (* (+ o 4) 2) 59) (set! o (+ o 5))))
              ((= u 34)
               (if (= quote_style 0)
                 (progn
                   (if (> (+ o 5) cap) (return -1))
                   (put-u16! dst (* o 2) 38) (put-u16! dst (* (+ o 1) 2) 35)
                   (put-u16! dst (* (+ o 2) 2) 51) (put-u16! dst (* (+ o 3) 2) 52)
                   (put-u16! dst (* (+ o 4) 2) 59) (set! o (+ o 5)))
                 (progn
                   (if (> (+ o 6) cap) (return -1))
                   (put-u16! dst (* o 2) 38) (put-u16! dst (* (+ o 1) 2) 113)
                   (put-u16! dst (* (+ o 2) 2) 117) (put-u16! dst (* (+ o 3) 2) 111)
                   (put-u16! dst (* (+ o 4) 2) 116) (put-u16! dst (* (+ o 5) 2) 59)
                   (set! o (+ o 6)))))
              (t
               (progn
                 (if (>= o cap) (return -1))
                 (put-u16! dst (* o 2) u)
                 (set! o (+ o 1)))))))))
    (return o)))
