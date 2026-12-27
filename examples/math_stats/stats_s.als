;;; examples/math_stats/stats_s.als -- Zero-GC Typed Alien-S numeric and byte-buffer slice.
;;; Compiles via `alien --alien-s --target x86-64-none -O2 --allow-fp-simd --verify-ir`.

;; Sums all unsigned byte values in a borrowed buffer slice.
(def sum_bytes ((buf (slice u8))) -> i64
  (let* ((n i64 (len buf))
         (i i64 0)
         (acc i64 0))
    (while (< i n)
      (set! acc (+ acc (at buf i)))
      (set! i (+ i 1)))
    (return acc)))

;; Counts occurrences of byte value target (0..255) in buf.
(def count_byte ((buf (slice u8)) (target i64)) -> i64
  (let* ((n i64 (len buf))
         (i i64 0)
         (acc i64 0))
    (while (< i n)
      (if (= (at buf i) target)
        (set! acc (+ acc 1)))
      (set! i (+ i 1)))
    (return acc)))

;; Computes the IEEE-754 float64 dot product over two equal-length borrowed float64 slices.
(def dot_f64 ((a (slice f64)) (b (slice f64))) -> f64
  (let* ((na i64 (len a))
         (nb i64 (len b))
         (lim i64 (if (< na nb) na nb))
         (i i64 0)
         (acc f64 0.0))
    (while (< i lim)
      (set! acc (f64+ acc (f64* (load-f64 a i) (load-f64 b i))))
      (set! i (+ i 1)))
    (return acc)))

;; Computes y[i] = alpha * x[i] + y[i] in place; returns element count or -1 on length mismatch.
(def saxpy_inplace ((alpha f64) (x (slice f64)) (y (slice f64 mut))) -> i64
  (let* ((nx i64 (len x))
         (ny i64 (len y))
         (i i64 0))
    (if (!= nx ny)
      (return -1))
    (while (< i nx)
      (put-f64! y i (f64+ (f64* alpha (load-f64 x i)) (load-f64 y i)))
      (set! i (+ i 1)))
    (return nx)))
