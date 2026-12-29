;;; examples/markupsafe_pilot/html_escape.als -- Zero-GC Typed Alien-S HTML escaper kernel.
;;; Compiles via `alien --alien-s --verify-ir` and is shared across both Python (pallets/markupsafe)
;;; and Node.js (component/escape-html) zero-C native bridges.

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

;; Computes exact escaped UTF-8 output length for src (quote_style: 0 = &#34;, 1 = &quot;) via branchless 4x-unrolled table sum.
(def html_escape_len ((src (slice u8)) (quote_style i64)) -> i64
  (let* ((n i64 (len src))
         (extra i64 0)
         (i i64 0)
         (lim4 i64 (- n 3)))
    (if (= quote_style 0)
      (progn
        (while (< i lim4)
          (set! extra (+ extra
                         (+ (+ (table-ref HTML_EX0 (at src i))
                               (table-ref HTML_EX0 (at src (+ i 1))))
                            (+ (table-ref HTML_EX0 (at src (+ i 2)))
                               (table-ref HTML_EX0 (at src (+ i 3)))))))
          (set! i (+ i 4)))
        (while (< i n)
          (set! extra (+ extra (table-ref HTML_EX0 (at src i))))
          (set! i (+ i 1))))
      (progn
        (while (< i lim4)
          (set! extra (+ extra
                         (+ (+ (table-ref HTML_EX1 (at src i))
                               (table-ref HTML_EX1 (at src (+ i 1))))
                            (+ (table-ref HTML_EX1 (at src (+ i 2)))
                               (table-ref HTML_EX1 (at src (+ i 3)))))))
          (set! i (+ i 4)))
        (while (< i n)
          (set! extra (+ extra (table-ref HTML_EX1 (at src i))))
          (set! i (+ i 1)))))
    (return (+ n extra))))

;; Writes HTML-escaped UTF-8 bytes from src into dst in one tight loop using 4-byte entity stores.
(def html_escape_write ((src (slice u8)) (dst (slice u8 mut)) (quote_style i64)) -> i64
  (let* ((n i64 (len src))
         (cap i64 (len dst))
         (i i64 0)
         (o i64 0))
    (while (< i n)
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
             (set! o (+ o 1)))))))
    (return o)))

;; Computes exact escaped UTF-16 code-unit length for little-endian UTF-16 bytes in src (preserves lone surrogates).
(def html_escape_utf16_len ((src (slice u8)) (quote_style i64)) -> i64
  (let* ((nb i64 (len src))
         (nu i64 (/ nb 2))
         (extra i64 0)
         (i i64 0))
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

;; Writes HTML-escaped little-endian UTF-16 code units from src into dst, preserving all surrogates verbatim.
(def html_escape_utf16_write ((src (slice u8)) (dst (slice u8 mut)) (quote_style i64)) -> i64
  (let* ((nu i64 (/ (len src) 2))
         (cap i64 (/ (len dst) 2))
         (i i64 0)
         (o i64 0))
    (while (< i nu)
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
             (put-u16! dst (* o 2) 38)
             (put-u16! dst (* (+ o 1) 2) 97)
             (put-u16! dst (* (+ o 2) 2) 109)
             (put-u16! dst (* (+ o 3) 2) 112)
             (put-u16! dst (* (+ o 4) 2) 59)
             (set! o (+ o 5))))
          ((= u 60)
           (progn
             (if (> (+ o 4) cap) (return -1))
             (put-u16! dst (* o 2) 38)
             (put-u16! dst (* (+ o 1) 2) 108)
             (put-u16! dst (* (+ o 2) 2) 116)
             (put-u16! dst (* (+ o 3) 2) 59)
             (set! o (+ o 4))))
          ((= u 62)
           (progn
             (if (> (+ o 4) cap) (return -1))
             (put-u16! dst (* o 2) 38)
             (put-u16! dst (* (+ o 1) 2) 103)
             (put-u16! dst (* (+ o 2) 2) 116)
             (put-u16! dst (* (+ o 3) 2) 59)
             (set! o (+ o 4))))
          ((= u 39)
           (progn
             (if (> (+ o 5) cap) (return -1))
             (put-u16! dst (* o 2) 38)
             (put-u16! dst (* (+ o 1) 2) 35)
             (put-u16! dst (* (+ o 2) 2) 51)
             (put-u16! dst (* (+ o 3) 2) 57)
             (put-u16! dst (* (+ o 4) 2) 59)
             (set! o (+ o 5))))
          ((= u 34)
           (if (= quote_style 0)
             (progn
               (if (> (+ o 5) cap) (return -1))
               (put-u16! dst (* o 2) 38)
               (put-u16! dst (* (+ o 1) 2) 35)
               (put-u16! dst (* (+ o 2) 2) 51)
               (put-u16! dst (* (+ o 3) 2) 52)
               (put-u16! dst (* (+ o 4) 2) 59)
               (set! o (+ o 5)))
             (progn
               (if (> (+ o 6) cap) (return -1))
               (put-u16! dst (* o 2) 38)
               (put-u16! dst (* (+ o 1) 2) 113)
               (put-u16! dst (* (+ o 2) 2) 117)
               (put-u16! dst (* (+ o 3) 2) 111)
               (put-u16! dst (* (+ o 4) 2) 116)
               (put-u16! dst (* (+ o 5) 2) 59)
               (set! o (+ o 6)))))
          (t
           (progn
             (if (>= o cap) (return -1))
             (put-u16! dst (* o 2) u)
             (set! o (+ o 1)))))))
    (return o)))
