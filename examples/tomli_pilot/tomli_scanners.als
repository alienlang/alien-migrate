;;; examples/tomli_pilot/tomli_scanners.als -- Slice 1 of hukkin/tomli piecemeal migration.
;;; Drop-in zero-GC Typed Alien-S scanners for whitespace, comments, bare keys, and strings.

;; Returns 1 if byte c is illegal in single-line TOML strings and comments, else 0.
(def- illegal-single-p ((c i64)) -> i64
  (if (or (= c 127) (and (< c 32) (!= c 9)))
    (return 1))
  (return 0))

;; Returns 1 if byte c is a valid TOML bare key byte [A-Za-z0-9_-], else 0.
(def- bare-key-p ((c i64)) -> i64
  (if (or (and (>= c 97) (<= c 122))
          (and (>= c 65) (<= c 90))
          (and (>= c 48) (<= c 57))
          (= c 45)
          (= c 95))
    (return 1))
  (return 0))

;; Skips ASCII spaces (0x20) and horizontal tabs (0x09) starting at pos.
(def skip_ws ((src (slice u8)) (pos i64)) -> i64
  (let* ((n i64 (len src))
         (i i64 (if (< pos 0) 0 pos)))
    (while (< i n)
      (let* ((c i64 (at src i)))
        (if (and (!= c 32) (!= c 9))
          (return i)))
      (set! i (+ i 1)))
    (return i)))

;; Skips ASCII spaces, tabs, and newlines (0x0A) starting at pos.
(def skip_ws_nl ((src (slice u8)) (pos i64)) -> i64
  (let* ((n i64 (len src))
         (i i64 (if (< pos 0) 0 pos)))
    (while (< i n)
      (let* ((c i64 (at src i)))
        (if (and (!= c 32) (!= c 9) (!= c 10))
          (return i)))
      (set! i (+ i 1)))
    (return i)))

;; Skips TOML bare key bytes [A-Za-z0-9_-] starting at pos.
(def skip_bare_key ((src (slice u8)) (pos i64)) -> i64
  (let* ((n i64 (len src))
         (i i64 (if (< pos 0) 0 pos)))
    (while (< i n)
      (if (= (call-leaf bare-key-p (at src i)) 0)
        (return i))
      (set! i (+ i 1)))
    (return i)))

;; Skips a '#' comment through newline (exclusive), returning -(err_pos + 1) on illegal char.
(def skip_comment ((src (slice u8)) (pos i64)) -> i64
  (let* ((n i64 (len src))
         (i i64 (if (< pos 0) 0 pos)))
    (if (or (>= i n) (!= (at src i) 35))
      (return i))
    (set! i (+ i 1))
    (while (< i n)
      (let* ((c i64 (at src i)))
        (if (= c 10)
          (return i))
        (if (!= (call-leaf illegal-single-p c) 0)
          (return (- 0 (+ i 1)))))
      (set! i (+ i 1)))
    (return i)))

;; Skips interleaved whitespace, newlines, and '#' comments; returns -(err_pos + 1) on illegal char.
(def skip_comments_and_array_ws ((src (slice u8)) (pos i64)) -> i64
  (let* ((n i64 (len src))
         (i i64 (if (< pos 0) 0 pos)))
    (while (< i n)
      (let* ((c i64 (at src i)))
        (cond
          ((or (= c 32) (= c 9) (= c 10)) (set! i (+ i 1)))
          ((= c 35)
           (progn
             (set! i (+ i 1))
             (while (< i n)
               (let* ((cc i64 (at src i)))
                 (if (= cc 10)
                   (progn
                     (set! i (+ i 1))
                     (break)))
                 (if (!= (call-leaf illegal-single-p cc) 0)
                   (return (- 0 (+ i 1)))))
               (set! i (+ i 1)))))
          (t (return i)))))
    (return i)))

;; Scans a single-line literal string after opening quote; returns closing quote index, -1 on EOF, or -(err+2).
(def scan_literal_str ((src (slice u8)) (pos i64)) -> i64
  (let* ((n i64 (len src))
         (i i64 (if (< pos 0) 0 pos)))
    (while (< i n)
      (let* ((c i64 (at src i)))
        (if (= c 39)
          (return i))
        (if (!= (call-leaf illegal-single-p c) 0)
          (return (- 0 (+ i 2)))))
      (set! i (+ i 1)))
    (return -1)))

;; Scans a plain unescaped single-line basic string after opening quote; returns closing '"' or -1 for slow path.
(def scan_basic_str_plain ((src (slice u8)) (pos i64)) -> i64
  (let* ((n i64 (len src))
         (i i64 (if (< pos 0) 0 pos)))
    (while (< i n)
      (let* ((c i64 (at src i)))
        (if (= c 34)
          (return i))
        (if (or (= c 92) (!= (call-leaf illegal-single-p c) 0))
          (return -1)))
      (set! i (+ i 1)))
    (return -1)))
