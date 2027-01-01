;;; examples/diff_match_patch_pilot/diff_kernels.als -- Typed Alien-S kernels for diff-match-patch.
;;; One range-based engine diffs codepoints and integer line identifiers, while record
;;; kernels build the two sequences a tuple list describes and reuse the same cleanup.
;;; The slice has no heap and no clock: scratch lives in the output buffer, recursion
;;; becomes an explicit task stack, and the host passes its deadline in as a work budget.

;; Header word i of the scratch layout. Words 0-15 hold region bases, 16-30 hold
;; counts and engine state, and 40 onward are kernel temporaries documented in place.
(def- gw ((s (slice u8 mut)) (i i64)) -> i64
  (return (load-u64 s (* i 8))))

;; Stores v in header word i and returns v.
(def- sw ((s (slice u8 mut)) (i i64) (v i64)) -> i64
  (put-u64! s (* i 8) v)
  (return v))

;; Little-endian i64 at tape[off..off+8), which is how the generated tape writes words.
(def- word ((tape (slice u8)) (off i64)) -> i64
  (return (load-u64 tape off)))

;; Rounds x up to a multiple of eight, so every scratch region starts aligned.
(def- align8 ((x i64)) -> i64
  (return (bit-and (+ x 7) (bit-not 7))))

;; Lays out scratch after outcap and returns the total buffer the kernel needs.
;; A light layout keeps the line table, diff lists, and task stack tiny, because the
;; leaf kernels that use one never touch them. Sizes use byte lengths as upper bounds
;; on codepoint counts, so the sizing call doesn't have to decode anything first.
(def- layout ((s (slice u8 mut)) (na i64) (nb i64) (ncl i64) (outcap i64) (full i64)) -> i64
  (let* ((n i64 (+ na nb))
         (diffcap i64 (if (= full 0) 64 (+ (* 2 n) 512)))
         (stackcap i64 (if (!= full 1) 64 (if (> (+ n 512) 16384) 16384 (+ n 512))))
         (hashsz i64 1024)
         (p i64 (call-leaf align8 outcap)))
    (while (and (= full 1) (< hashsz (* 2 (+ n 32))))
      (set! hashsz (* hashsz 2)))
    (call-leaf sw s 8 hashsz)
    (call-leaf sw s 22 diffcap)
    (call-leaf sw s 23 stackcap)
    (call-leaf sw s 31 outcap)
    ;; Regions: A, B, line ids, line positions, unique lines, line hash, Myers and
    ;; Bitap arrays, the two diff lists, an equality stack, tasks, and Unicode classes.
    (let ((sizes i64 0) (i i64 0))
      (while (< i 16)
        (set! sizes
          (cond
            ((or (= i 0) (= i 2) (= i 4)) (if (and (!= full 1) (!= i 0)) 64 (* 4 (+ na 8))))
            ((or (= i 1) (= i 3) (= i 5)) (if (and (!= full 1) (!= i 1)) 64 (* 4 (+ nb 8))))
            ((= i 6) (if (!= full 1) 64 (* 16 (+ n 8))))
            ((= i 7) (* 4 hashsz))
            ((or (= i 9) (= i 10)) (if (= full 2) 64 (* 8 (+ n 32))))
            ((or (= i 11) (= i 12)) (* 20 diffcap))
            ((= i 13) (* 4 (+ diffcap 8)))
            ((= i 14) (* 64 stackcap))
            ((= i 15) (+ ncl 64))
            (t 0)))
        (if (!= i 8)
          (progn
            (call-leaf sw s i p)
            (set! p (call-leaf align8 (+ p sizes)))))
        (set! i (+ i 1))))
    (call-leaf sw s 16 (/ ncl 8))
    (call-leaf sw s 19 0)
    (call-leaf sw s 20 0)
    (call-leaf sw s 21 0)
    (call-leaf sw s 26 0)
    (call-leaf sw s 27 0)
    (call-leaf sw s 29 0)
    (call-leaf sw s 30 0)
    (return p)))

;; Decodes UTF-8 src[lo..hi) into codepoints at base, starting at count.
;; The generated wrapper already refused lone surrogates and invalid text, so this
;; decoder may trust the sequence shapes it finds.
(def- decode ((s (slice u8 mut)) (base i64) (src (slice u8)) (lo i64) (hi i64) (count i64)) -> i64
  (let ((i i64 lo) (n i64 count))
    (while (< i hi)
      (let ((b i64 (at src i)) (cp i64 0) (w i64 1))
        (cond
          ((< b 128) (set! cp b))
          ((< b 224)
           (progn
             (set! cp (bit-or (shl (bit-and b 31) 6) (bit-and (at src (+ i 1)) 63)))
             (set! w 2)))
          ((< b 240)
           (progn
             (set! cp (bit-or (shl (bit-and b 15) 12)
                              (bit-or (shl (bit-and (at src (+ i 1)) 63) 6)
                                      (bit-and (at src (+ i 2)) 63))))
             (set! w 3)))
          (t
           (progn
             (set! cp (bit-or (shl (bit-and b 7) 18)
                              (bit-or (shl (bit-and (at src (+ i 1)) 63) 12)
                                      (bit-or (shl (bit-and (at src (+ i 2)) 63) 6)
                                              (bit-and (at src (+ i 3)) 63)))))
             (set! w 4))))
        (put-u32! s (+ base (* 4 n)) cp)
        (set! n (+ n 1))
        (set! i (+ i w))))
    (return n)))

;; Bytes the UTF-8 form of codepoint cp takes.
(def- cp-bytes ((cp i64)) -> i64
  (cond
    ((< cp 128) (return 1))
    ((< cp 2048) (return 2))
    ((< cp 65536) (return 3))
    (t (return 4))))

;; Writes codepoint cp as UTF-8 at pos and returns the position after it.
(def- encode-cp ((s (slice u8 mut)) (pos i64) (cp i64)) -> i64
  (cond
    ((< cp 128)
     (progn (put! s pos cp) (return (+ pos 1))))
    ((< cp 2048)
     (progn
       (put! s pos (bit-or 192 (shr cp 6)))
       (put! s (+ pos 1) (bit-or 128 (bit-and cp 63)))
       (return (+ pos 2))))
    ((< cp 65536)
     (progn
       (put! s pos (bit-or 224 (shr cp 12)))
       (put! s (+ pos 1) (bit-or 128 (bit-and (shr cp 6) 63)))
       (put! s (+ pos 2) (bit-or 128 (bit-and cp 63)))
       (return (+ pos 3))))
    (t
     (progn
       (put! s pos (bit-or 240 (shr cp 18)))
       (put! s (+ pos 1) (bit-or 128 (bit-and (shr cp 12) 63)))
       (put! s (+ pos 2) (bit-or 128 (bit-and (shr cp 6) 63)))
       (put! s (+ pos 3) (bit-or 128 (bit-and cp 63)))
       (return (+ pos 4))))))

;; Codepoints in tape[lo..hi), counting leading UTF-8 bytes only.
(def- count-cps ((tape (slice u8)) (lo i64) (hi i64)) -> i64
  (let ((i i64 lo) (n i64 0))
    (while (< i hi)
      (if (!= (bit-and (at tape i) 192) 128)
        (set! n (+ n 1)))
      (set! i (+ i 1)))
    (return n)))

;; Base of one sequence: seq 0 is the two texts, seq 1 is the two line-id arrays.
(def- seq-base ((s (slice u8 mut)) (seq i64) (side i64)) -> i64
  (if (= seq 0)
    (return (call-leaf gw s side))
    (return (call-leaf gw s (+ 2 side)))))

;; Symbol i of the array at base, as an unsigned 32-bit value.
(def- sym ((s (slice u8 mut)) (base i64) (i i64)) -> i64
  (return (load-u32 s (+ base (* 4 i)))))

;; Common prefix length of two ranges, in symbols. Upstream binary-searches string
;; slices to get the same count, because CPython compares those in C.
(def- pref ((s (slice u8 mut)) (seq i64) (sa i64) (alo i64) (ahi i64)
            (sb i64) (blo i64) (bhi i64)) -> i64
  (let* ((a i64 (call-leaf seq-base s seq sa))
         (b i64 (call-leaf seq-base s seq sb))
         (n i64 (if (< (- ahi alo) (- bhi blo)) (- ahi alo) (- bhi blo)))
         (i i64 0))
    (while (and (< i n) (= (call-leaf sym s a (+ alo i)) (call-leaf sym s b (+ blo i))))
      (set! i (+ i 1)))
    (return i)))

;; Common suffix length of two ranges, in symbols.
(def- suff ((s (slice u8 mut)) (seq i64) (sa i64) (alo i64) (ahi i64)
            (sb i64) (blo i64) (bhi i64)) -> i64
  (let* ((a i64 (call-leaf seq-base s seq sa))
         (b i64 (call-leaf seq-base s seq sb))
         (n i64 (if (< (- ahi alo) (- bhi blo)) (- ahi alo) (- bhi blo)))
         (i i64 0))
    (while (and (< i n)
                (= (call-leaf sym s a (- (- ahi 1) i)) (call-leaf sym s b (- (- bhi 1) i))))
      (set! i (+ i 1)))
    (return i)))

;; First occurrence of the needle range in the haystack range, at or after start,
;; as an offset from the haystack's start, or -1. This mirrors str.find for the
;; non-empty needles the algorithm actually searches for.
(def- find-seq ((s (slice u8 mut)) (seq i64) (hs i64) (hlo i64) (hhi i64)
                (ns i64) (nlo i64) (nhi i64) (start i64)) -> i64
  (let* ((h i64 (call-leaf seq-base s seq hs))
         (n i64 (call-leaf seq-base s seq ns))
         (m i64 (- nhi nlo))
         (i i64 (+ hlo start)))
    (if (= m 0)
      (return (if (< start (- hhi hlo)) start (- hhi hlo))))
    (while (<= (+ i m) hhi)
      (let ((j i64 0))
        (while (and (< j m) (= (call-leaf sym s h (+ i j)) (call-leaf sym s n (+ nlo j))))
          (set! j (+ j 1)))
        (if (= j m)
          (return (- i hlo))))
      (set! i (+ i 1)))
    (return -1)))

;; Last occurrence of the needle range at or after start, mirroring str.rfind with
;; the start upstream actually passes, which bounds the search from below.
(def- rfind-seq ((s (slice u8 mut)) (seq i64) (hs i64) (hlo i64) (hhi i64)
                 (ns i64) (nlo i64) (nhi i64) (start i64)) -> i64
  (let ((best i64 -1) (at2 i64 start))
    (while (= 1 1)
      (let ((f i64 (call-leaf find-seq s seq hs hlo hhi ns nlo nhi at2)))
        (if (< f 0)
          (return best))
        (set! best f)
        (set! at2 (+ f 1))))
    (return best)))

;; Upstream diff_commonOverlap over two ranges: the longest suffix of the first
;; that is also a prefix of the second, found by the same growing-pattern search.
(def- overlap ((s (slice u8 mut)) (seq i64) (xs i64) (xlo0 i64) (xhi i64)
               (ys i64) (ylo i64) (yhi0 i64)) -> i64
  (let* ((xlo i64 xlo0) (yhi i64 yhi0)
         (l1 i64 (- xhi xlo0)) (l2 i64 (- yhi0 ylo)))
    (if (or (= l1 0) (= l2 0))
      (return 0))
    (if (> l1 l2)
      (set! xlo (- xhi l2)))
    (if (< l1 l2)
      (set! yhi (+ ylo l1)))
    (let ((len i64 (- xhi xlo)) (best i64 0) (length i64 1))
      (if (= (call-leaf pref s seq xs xlo xhi ys ylo yhi) len)
        (return len))
      (while (= 1 1)
        (let ((found i64 (call-leaf find-seq s seq ys ylo yhi xs (- xhi length) xhi 0)))
          (if (< found 0)
            (return best))
          (set! length (+ length found))
          (if (or (= found 0)
                  (= (call-leaf pref s seq xs (- xhi length) xhi ys ylo (+ ylo length)) length))
            (progn
              (set! best length)
              (set! length (+ length 1))))))
      (return best))))

;; Records in diff list 0 (the result) or 1 (line mode's temporary list).
(def- list-n ((s (slice u8 mut)) (list i64)) -> i64
  (return (call-leaf gw s (+ 19 list))))

;; Sets the record count of a diff list.
(def- set-list-n ((s (slice u8 mut)) (list i64) (n i64)) -> i64
  (return (call-leaf sw s (+ 19 list) n)))

;; Field f of record i: 0 operation, then the first and second sequence ranges.
;; The operation is stored biased by one, since every field is an unsigned word.
(def- rec ((s (slice u8 mut)) (list i64) (i i64) (f i64)) -> i64
  (let ((v i64 (load-u32 s (+ (+ (call-leaf gw s (+ 11 list)) (* 20 i)) (* 4 f)))))
    (if (= f 0)
      (return (- v 1))
      (return v))))

;; Stores one field of one record.
(def- set-rec-f ((s (slice u8 mut)) (list i64) (i i64) (f i64) (v i64)) -> i64
  (put-u32! s (+ (+ (call-leaf gw s (+ 11 list)) (* 20 i)) (* 4 f))
            (if (= f 0) (+ v 1) v))
  (return v))

;; Writes a whole record at i.
(def- set-rec ((s (slice u8 mut)) (list i64) (i i64) (op i64)
               (alo i64) (ahi i64) (blo i64) (bhi i64)) -> i64
  (call-leaf set-rec-f s list i 0 op)
  (call-leaf set-rec-f s list i 1 alo)
  (call-leaf set-rec-f s list i 2 ahi)
  (call-leaf set-rec-f s list i 3 blo)
  (call-leaf set-rec-f s list i 4 bhi)
  (return i))

;; Symbols in record i's text, which lives on the second side for an insertion.
(def- rec-len ((s (slice u8 mut)) (list i64) (i i64)) -> i64
  (if (= (call-leaf rec s list i 0) 1)
    (return (- (call-leaf rec s list i 4) (call-leaf rec s list i 3)))
    (return (- (call-leaf rec s list i 2) (call-leaf rec s list i 1)))))

;; Appends a record, or sets the fallback status when the list is full. The capacity
;; has real headroom over a valid diff, so filling it means the claim doesn't cover
;; this input and the shim should run upstream.
(def- append-rec ((s (slice u8 mut)) (list i64) (op i64)
                  (alo i64) (ahi i64) (blo i64) (bhi i64)) -> i64
  (let ((n i64 (call-leaf list-n s list)))
    (if (>= n (call-leaf gw s 22))
      (progn (call-leaf sw s 29 2) (return -1)))
    (call-leaf set-rec s list n op alo ahi blo bhi)
    (call-leaf set-list-n s list (+ n 1))
    (return n)))

;; Moves count records of a list from j to i as bytes, in the direction an
;; overlapping move needs. Cleanup passes delete and insert in the middle of lists
;; with thousands of records, the way a Python list does, so field-by-field record
;; copies would measure this helper rather than the boundary.
(def- move-records ((s (slice u8 mut)) (list i64) (i i64) (j i64) (count i64)) -> i64
  (let* ((base i64 (call-leaf gw s (+ 11 list)))
         (dst i64 (+ base (* 20 i))) (src i64 (+ base (* 20 j))) (n i64 (* 20 count)))
    (if (< dst src)
      (let ((k i64 0))
        (while (<= (+ k 8) n)
          (put-u64! s (+ dst k) (load-u64 s (+ src k)))
          (set! k (+ k 8)))
        (while (< k n)
          (put! s (+ dst k) (at s (+ src k)))
          (set! k (+ k 1))))
      (let ((k i64 n))
        (while (>= k 8)
          (set! k (- k 8))
          (put-u64! s (+ dst k) (load-u64 s (+ src k))))
        (while (> k 0)
          (set! k (- k 1))
          (put! s (+ dst k) (at s (+ src k)))))))
  (return i))

;; Inserts a record at i, shifting the rest up in the order that doesn't overwrite it.
(def- insert-rec ((s (slice u8 mut)) (list i64) (i i64) (op i64)
                  (alo i64) (ahi i64) (blo i64) (bhi i64)) -> i64
  (let ((n i64 (call-leaf list-n s list)))
    (if (>= n (call-leaf gw s 22))
      (progn (call-leaf sw s 29 2) (return -1)))
    (call-leaf move-records s list (+ i 1) i (- n i))
    (call-leaf set-rec s list i op alo ahi blo bhi)
    (call-leaf set-list-n s list (+ n 1))
    (return i)))

;; Deletes record i, shifting the rest down over it.
(def- delete-rec ((s (slice u8 mut)) (list i64) (i i64)) -> i64
  (let ((n i64 (call-leaf list-n s list)))
    (call-leaf move-records s list i (+ i 1) (- (- n i) 1))
    (call-leaf set-list-n s list (- n 1))
    (return i)))

;; Deletes count records starting at i in one shift, as a Python slice assignment does.
(def- delete-range ((s (slice u8 mut)) (list i64) (i i64) (count i64)) -> i64
  (let ((n i64 (call-leaf list-n s list)))
    (call-leaf move-records s list i (+ i count) (- (- n i) count))
    (call-leaf set-list-n s list (- n count))
    (return i)))

;; Pushes one engine task. Fields past the two ranges are the continuation state each
;; kind needs, and a full stack sets the fallback status instead of dropping work.
(def- push-task ((s (slice u8 mut)) (kind i64) (seq i64) (list i64)
                 (alo i64) (ahi i64) (blo i64) (bhi i64) (check i64)) -> i64
  (let ((n i64 (call-leaf gw s 21)))
    (if (>= n (call-leaf gw s 23))
      (progn (call-leaf sw s 29 2) (return -1)))
    (let ((b i64 (+ (call-leaf gw s 14) (* 64 n))) (i i64 0))
      (while (< i 16)
        (put-u32! s (+ b (* 4 i)) 0)
        (set! i (+ i 1)))
      (put-u32! s b kind)
      (put-u32! s (+ b 4) seq)
      (put-u32! s (+ b 8) list)
      (put-u32! s (+ b 12) alo)
      (put-u32! s (+ b 16) ahi)
      (put-u32! s (+ b 20) blo)
      (put-u32! s (+ b 24) bhi)
      (put-u32! s (+ b 28) check))
    (call-leaf sw s 21 (+ n 1))
    (return n)))

;; Stores an auxiliary field of task n, counting from the first field after check.
(def- set-aux ((s (slice u8 mut)) (n i64) (i i64) (v i64)) -> i64
  (if (>= n 0)
    (put-u32! s (+ (+ (call-leaf gw s 14) (* 64 n)) (+ 32 (* 4 i))) v))
  (return v))

;; Field f of the task the engine is running, which it copied into header words 80-95
;; before dispatching, so pushing children can't overwrite the frame being read.
(def- tf ((s (slice u8 mut)) (f i64)) -> i64
  (return (call-leaf gw s (+ 80 f))))

;; First cleanup-merge pass over the segment starting at lo: reorders and merges edit
;; sections, factors out the prefix and suffix an insertion shares with a deletion,
;; and merges equalities. The segment is always the tail of its list when the engine
;; calls this, which is what lets a dummy equality and an insertion at its start work
;; exactly as they do on upstream's standalone list.
(def- merge-pass1 ((s (slice u8 mut)) (seq i64) (list i64) (lo i64)) -> i64
  (let* ((n0 i64 (call-leaf list-n s list))
         (ca i64 (if (> n0 lo) (call-leaf rec s list (- n0 1) 2) 0))
         (cb i64 (if (> n0 lo) (call-leaf rec s list (- n0 1) 4) 0))
         (p i64 lo) (cd i64 0) (ci i64 0)
         (dlo i64 0) (dhi i64 0) (ilo i64 0) (ihi i64 0))
    (call-leaf append-rec s list 0 ca ca cb cb)
    (while (and (< p (call-leaf list-n s list)) (= (call-leaf gw s 29) 0))
      (let ((op i64 (call-leaf rec s list p 0)))
        (cond
          ((= op 1)
           (progn
             (if (= ci 0)
               (set! ilo (call-leaf rec s list p 3)))
             (set! ihi (call-leaf rec s list p 4))
             (set! ci (+ ci 1))
             (set! p (+ p 1))))
          ((= op -1)
           (progn
             (if (= cd 0)
               (set! dlo (call-leaf rec s list p 1)))
             (set! dhi (call-leaf rec s list p 2))
             (set! cd (+ cd 1))
             (set! p (+ p 1))))
          (t
           (progn
             (cond
               ((> (+ cd ci) 1)
                (progn
                  (if (and (> cd 0) (> ci 0))
                    (progn
                      (let ((c i64 (call-leaf pref s seq 1 ilo ihi 0 dlo dhi)))
                        (if (> c 0)
                          (progn
                            (let ((x i64 (- (- p cd) (+ ci 1))))
                              (if (and (>= x lo) (= (call-leaf rec s list x 0) 0))
                                (progn
                                  (call-leaf set-rec-f s list x 2 (+ (call-leaf rec s list x 2) c))
                                  (call-leaf set-rec-f s list x 4 (+ (call-leaf rec s list x 4) c)))
                                (progn
                                  (call-leaf insert-rec s list lo 0 dlo (+ dlo c) ilo (+ ilo c))
                                  (set! p (+ p 1)))))
                            (set! ilo (+ ilo c))
                            (set! dlo (+ dlo c)))))
                      (let ((c i64 (call-leaf suff s seq 1 ilo ihi 0 dlo dhi)))
                        (if (> c 0)
                          (progn
                            (call-leaf set-rec-f s list p 1 (- (call-leaf rec s list p 1) c))
                            (call-leaf set-rec-f s list p 3 (- (call-leaf rec s list p 3) c))
                            (set! ihi (- ihi c))
                            (set! dhi (- dhi c)))))))
                  (let* ((bc i64 (- (call-leaf rec s list p 3) (if (> ci 0) (- ihi ilo) 0)))
                         (ac i64 (call-leaf rec s list p 1))
                         (newn i64 0))
                    (set! p (- p (+ cd ci)))
                    (call-leaf delete-range s list p (+ cd ci))
                    (if (and (> ci 0) (> ihi ilo))
                      (progn
                        (call-leaf insert-rec s list p 1 ac ac ilo ihi)
                        (set! newn (+ newn 1))))
                    (if (and (> cd 0) (> dhi dlo))
                      (progn
                        (call-leaf insert-rec s list p -1 dlo dhi bc bc)
                        (set! newn (+ newn 1))))
                    (set! p (+ (+ p newn) 1)))))
               ((and (!= p lo) (= (call-leaf rec s list (- p 1) 0) 0))
                (progn
                  (call-leaf set-rec-f s list (- p 1) 2 (call-leaf rec s list p 2))
                  (call-leaf set-rec-f s list (- p 1) 4 (call-leaf rec s list p 4))
                  (call-leaf delete-rec s list p)))
               (t (set! p (+ p 1))))
             (set! cd 0)
             (set! ci 0))))))
    (if (and (> (call-leaf list-n s list) lo)
             (= (call-leaf rec-len s list (- (call-leaf list-n s list) 1)) 0))
      (call-leaf set-list-n s list (- (call-leaf list-n s list) 1)))
    (return 0)))

;; Second cleanup-merge pass: shifts a single edit sideways when doing so eliminates
;; an equality beside it. Returns whether anything moved, because upstream reruns the
;; whole merge when it did. Rotating an edit stays contiguous on its own side, and the
;; equality that absorbs it stays contiguous on the other, which is why ranges suffice.
(def- merge-pass2 ((s (slice u8 mut)) (seq i64) (list i64) (lo i64)) -> i64
  (let ((changes i64 0) (p i64 (+ lo 1)))
    (while (< p (- (call-leaf list-n s list) 1))
      (if (and (= (call-leaf rec s list (- p 1) 0) 0)
               (= (call-leaf rec s list (+ p 1) 0) 0))
        (let* ((op i64 (call-leaf rec s list p 0))
               (side i64 (if (= op 1) 1 0))
               (elo i64 (call-leaf rec s list p (+ 1 (* 2 side))))
               (ehi i64 (call-leaf rec s list p (+ 2 (* 2 side))))
               (l1 i64 (call-leaf rec-len s list (- p 1)))
               (l2 i64 (call-leaf rec-len s list (+ p 1))))
          (cond
            ((or (= l1 0)
                 (and (>= (- ehi elo) l1)
                      (= (call-leaf pref s seq side (- ehi l1) ehi 0
                                        (call-leaf rec s list (- p 1) 1)
                                        (call-leaf rec s list (- p 1) 2))
                         l1)))
             (progn
               (if (> l1 0)
                 (if (= op 1)
                   (progn
                     (call-leaf set-rec s list (+ p 1) 0
                                (call-leaf rec s list (- p 1) 1) (call-leaf rec s list (+ p 1) 2)
                                (- ehi l1) (call-leaf rec s list (+ p 1) 4))
                     (call-leaf set-rec s list p 1
                                (call-leaf rec s list (- p 1) 1) (call-leaf rec s list (- p 1) 1)
                                (call-leaf rec s list (- p 1) 3) (- ehi l1)))
                   (progn
                     (call-leaf set-rec s list (+ p 1) 0
                                (- ehi l1) (call-leaf rec s list (+ p 1) 2)
                                (call-leaf rec s list (- p 1) 3) (call-leaf rec s list (+ p 1) 4))
                     (call-leaf set-rec s list p -1
                                (call-leaf rec s list (- p 1) 1) (- ehi l1)
                                (call-leaf rec s list (- p 1) 3) (call-leaf rec s list (- p 1) 3)))))
               (call-leaf delete-rec s list (- p 1))
               (set! changes 1)))
            ((or (= l2 0)
                 (and (>= (- ehi elo) l2)
                      (= (call-leaf pref s seq side elo (+ elo l2) 0
                                        (call-leaf rec s list (+ p 1) 1)
                                        (call-leaf rec s list (+ p 1) 2))
                         l2)))
             (progn
               (if (= op 1)
                 (progn
                   (call-leaf set-rec s list p 1
                              (call-leaf rec s list (+ p 1) 2) (call-leaf rec s list (+ p 1) 2)
                              (+ elo l2) (call-leaf rec s list (+ p 1) 4))
                   (call-leaf set-rec s list (- p 1) 0
                              (call-leaf rec s list (- p 1) 1) (call-leaf rec s list (+ p 1) 2)
                              (call-leaf rec s list (- p 1) 3) (+ elo l2)))
                 (progn
                   (call-leaf set-rec s list p -1
                              (+ elo l2) (call-leaf rec s list (+ p 1) 2)
                              (call-leaf rec s list (+ p 1) 4) (call-leaf rec s list (+ p 1) 4))
                   (call-leaf set-rec s list (- p 1) 0
                              (call-leaf rec s list (- p 1) 1) (+ elo l2)
                              (call-leaf rec s list (- p 1) 3) (call-leaf rec s list (+ p 1) 4))))
               (call-leaf delete-rec s list (+ p 1))
               (set! changes 1))))))
      (set! p (+ p 1)))
    (return changes)))

;; Upstream diff_cleanupMerge over the segment starting at lo, rerunning while the
;; second pass keeps eliminating equalities.
(def- cleanup-merge ((s (slice u8 mut)) (seq i64) (list i64) (lo i64)) -> i64
  (let ((again i64 1))
    (while (and (!= again 0) (= (call-leaf gw s 29) 0))
      (call-leaf merge-pass1 s seq list lo)
      (set! again (call-leaf merge-pass2 s seq list lo))))
  (return 0))

;; Boundary classes of one codepoint: bit 0 alphanumeric, bit 1 whitespace.
;; ASCII answers don't drift between interpreters, so the kernel knows them, control
;; characters included. Anything higher comes from the distinct characters the shim
;; asked the running interpreter about, sorted for this binary search.
(def- cp-class ((s (slice u8 mut)) (cp i64)) -> i64
  (if (< cp 128)
    (cond
      ((or (and (>= cp 48) (<= cp 57)) (and (>= cp 65) (<= cp 90))
           (and (>= cp 97) (<= cp 122)))
       (return 1))
      ((or (and (>= cp 9) (<= cp 13)) (and (>= cp 28) (<= cp 32)))
       (return 2))
      (t (return 0))))
  (let ((lo i64 0) (hi i64 (call-leaf gw s 16)) (base i64 (call-leaf gw s 15)))
    (while (< lo hi)
      (let* ((mid i64 (+ lo (/ (- hi lo) 2)))
             (v i64 (load-u32 s (+ base (* 8 mid)))))
        (cond
          ((= v cp) (return (load-u32 s (+ (+ base (* 8 mid)) 4))))
          ((< v cp) (set! lo (+ mid 1)))
          (t (set! hi mid)))))
    (return 0)))

;; Whether a range ends with a blank line, which is upstream's BLANKLINEEND pattern
;; over line breaks alone. A replaced regex object never reaches this kernel.
(def- blank-end ((s (slice u8 mut)) (seq i64) (side i64) (lo i64) (hi i64)) -> i64
  (let ((b i64 (call-leaf seq-base s seq side)) (n i64 (- hi lo)))
    (if (and (>= n 2) (= (call-leaf sym s b (- hi 1)) 10)
             (or (= (call-leaf sym s b (- hi 2)) 10)
                 (and (>= n 3) (= (call-leaf sym s b (- hi 2)) 13)
                      (= (call-leaf sym s b (- hi 3)) 10))))
      (return 1))
    (return 0)))

;; Whether a range starts with a blank line, matching BLANKLINESTART the same way.
(def- blank-start ((s (slice u8 mut)) (seq i64) (side i64) (lo i64) (hi i64)) -> i64
  (let* ((b i64 (call-leaf seq-base s seq side))
         (i i64 (if (and (> hi lo) (= (call-leaf sym s b lo) 13)) (+ lo 1) lo)))
    (if (or (>= i hi) (!= (call-leaf sym s b i) 10))
      (return 0))
    (set! i (+ i 1))
    (if (and (< i hi) (= (call-leaf sym s b i) 13))
      (set! i (+ i 1)))
    (if (and (< i hi) (= (call-leaf sym s b i) 10))
      (return 1))
    (return 0)))

;; Upstream's semantic boundary score, from six for an edge down to zero inside a word.
(def- boundary-score ((s (slice u8 mut)) (seq i64) (s1 i64) (lo1 i64) (hi1 i64)
                      (s2 i64) (lo2 i64) (hi2 i64)) -> i64
  (if (or (= lo1 hi1) (= lo2 hi2))
    (return 6))
  (let* ((c1 i64 (call-leaf sym s (call-leaf seq-base s seq s1) (- hi1 1)))
         (c2 i64 (call-leaf sym s (call-leaf seq-base s seq s2) lo2))
         (k1 i64 (call-leaf cp-class s c1))
         (k2 i64 (call-leaf cp-class s c2))
         (na1 i64 (if (= (bit-and k1 1) 0) 1 0))
         (na2 i64 (if (= (bit-and k2 1) 0) 1 0))
         (w1 i64 (if (and (!= na1 0) (!= (bit-and k1 2) 0)) 1 0))
         (w2 i64 (if (and (!= na2 0) (!= (bit-and k2 2) 0)) 1 0))
         (lb1 i64 (if (and (!= w1 0) (or (= c1 13) (= c1 10))) 1 0))
         (lb2 i64 (if (and (!= w2 0) (or (= c2 13) (= c2 10))) 1 0)))
    (cond
      ((or (and (!= lb1 0) (!= (call-leaf blank-end s seq s1 lo1 hi1) 0))
           (and (!= lb2 0) (!= (call-leaf blank-start s seq s2 lo2 hi2) 0)))
       (return 5))
      ((or (!= lb1 0) (!= lb2 0)) (return 4))
      ((and (!= na1 0) (= w1 0) (!= w2 0)) (return 3))
      ((or (!= w1 0) (!= w2 0)) (return 2))
      ((or (!= na1 0) (!= na2 0)) (return 1))
      (t (return 0)))))

;; Copies records p-1 through p+1 into header words starting at at2, five words each.
(def- snap3 ((s (slice u8 mut)) (list i64) (p i64) (at2 i64)) -> i64
  (let ((i i64 0))
    (while (< i 3)
      (let ((f i64 0))
        (while (< f 5)
          (call-leaf sw s (+ at2 (+ (* 5 i) f)) (call-leaf rec s list (+ (- p 1) i) f))
          (set! f (+ f 1))))
      (set! i (+ i 1))))
  (return p))

;; Restores records p-1 through p+1 from the snapshot at header word at2.
(def- unsnap3 ((s (slice u8 mut)) (list i64) (p i64) (at2 i64)) -> i64
  (let ((i i64 0))
    (while (< i 3)
      (let ((f i64 0))
        (while (< f 5)
          (call-leaf set-rec-f s list (+ (- p 1) i) f (call-leaf gw s (+ at2 (+ (* 5 i) f))))
          (set! f (+ f 1))))
      (set! i (+ i 1))))
  (return p))

;; Combined boundary score of the three records around p, reading each text from the
;; side that owns it.
(def- score3 ((s (slice u8 mut)) (seq i64) (list i64) (p i64)) -> i64
  (let* ((op i64 (call-leaf rec s list p 0))
         (side i64 (if (= op 1) 1 0))
         (elo i64 (call-leaf rec s list p (+ 1 (* 2 side))))
         (ehi i64 (call-leaf rec s list p (+ 2 (* 2 side)))))
    (return (+ (call-leaf boundary-score s seq 0
                          (call-leaf rec s list (- p 1) 1) (call-leaf rec s list (- p 1) 2)
                          side elo ehi)
               (call-leaf boundary-score s seq side elo ehi 0
                          (call-leaf rec s list (+ p 1) 1)
                          (call-leaf rec s list (+ p 1) 2))))))

;; Upstream diff_cleanupSemanticLossless over the segment starting at lo. An edit
;; between equalities first shifts as far left as their common suffix allows, then
;; steps right a character at a time while the boundary score improves. Every shift
;; moves range boundaries only, including the odd public case where the middle record
;; is itself an equality and upstream preserves its operation.
(def- cleanup-lossless ((s (slice u8 mut)) (seq i64) (list i64) (lo i64)) -> i64
  (let ((p i64 (+ lo 1)))
    (while (< p (- (call-leaf list-n s list) 1))
      (if (and (= (call-leaf rec s list (- p 1) 0) 0)
               (= (call-leaf rec s list (+ p 1) 0) 0))
        (let* ((op i64 (call-leaf rec s list p 0))
               (side i64 (if (= op 1) 1 0))
               (orig-hi i64 (call-leaf rec s list (- p 1) 2))
               (c i64 (call-leaf suff s seq 0
                                  (call-leaf rec s list (- p 1) 1)
                                  (call-leaf rec s list (- p 1) 2)
                                  side
                                  (call-leaf rec s list p (+ 1 (* 2 side)))
                                  (call-leaf rec s list p (+ 2 (* 2 side))))))
          (call-leaf snap3 s list p 48)
          (if (> c 0)
            (cond
              ((= op 0)
               (progn
                 (call-leaf set-rec s list (+ p 1) 0
                            (- (call-leaf gw s 55) c) (call-leaf gw s 60)
                            (- (call-leaf gw s 57) c) (call-leaf gw s 62))
                 (call-leaf set-rec s list p 0
                            (- (call-leaf gw s 50) c) (- (call-leaf gw s 55) c)
                            (- (call-leaf gw s 52) c) (- (call-leaf gw s 57) c))
                 (call-leaf set-rec s list (- p 1) 0
                            (call-leaf gw s 49) (- (call-leaf gw s 50) c)
                            (call-leaf gw s 51) (- (call-leaf gw s 52) c))))
              ((= op 1)
               (progn
                 (call-leaf set-rec s list (+ p 1) 0
                            (- (call-leaf gw s 50) c) (call-leaf gw s 60)
                            (- (call-leaf gw s 57) c) (call-leaf gw s 62))
                 (call-leaf set-rec s list p 1
                            (- (call-leaf gw s 50) c) (- (call-leaf gw s 50) c)
                            (- (call-leaf gw s 52) c) (- (call-leaf gw s 57) c))
                 (call-leaf set-rec s list (- p 1) 0
                            (call-leaf gw s 49) (- (call-leaf gw s 50) c)
                            (call-leaf gw s 51) (- (call-leaf gw s 52) c))))
              (t
               (progn
                 (call-leaf set-rec s list (+ p 1) 0
                            (- (call-leaf gw s 55) c) (call-leaf gw s 60)
                            (- (call-leaf gw s 52) c) (call-leaf gw s 62))
                 (call-leaf set-rec s list p -1
                            (- (call-leaf gw s 50) c) (- (call-leaf gw s 55) c)
                            (- (call-leaf gw s 52) c) (- (call-leaf gw s 52) c))
                 (call-leaf set-rec s list (- p 1) 0
                            (call-leaf gw s 49) (- (call-leaf gw s 50) c)
                            (call-leaf gw s 51) (- (call-leaf gw s 52) c))))))
          (call-leaf snap3 s list p 64)
          (let ((best i64 (call-leaf score3 s seq list p)) (going i64 1))
            (while (!= going 0)
              (if (or (= (call-leaf rec-len s list p) 0)
                      (= (call-leaf rec-len s list (+ p 1)) 0)
                      (!= (call-leaf sym s (call-leaf seq-base s seq side)
                                     (call-leaf rec s list p (+ 1 (* 2 side))))
                          (call-leaf sym s (call-leaf seq-base s seq 0)
                                     (call-leaf rec s list (+ p 1) 1))))
                (set! going 0)
                (progn
                  (call-leaf set-rec-f s list (- p 1) 2 (+ (call-leaf rec s list (- p 1) 2) 1))
                  (call-leaf set-rec-f s list (- p 1) 4 (+ (call-leaf rec s list (- p 1) 4) 1))
                  (let ((f i64 1))
                    (while (< f 5)
                      (call-leaf set-rec-f s list p f (+ (call-leaf rec s list p f) 1))
                      (set! f (+ f 1))))
                  (call-leaf set-rec-f s list (+ p 1) 1 (+ (call-leaf rec s list (+ p 1) 1) 1))
                  (call-leaf set-rec-f s list (+ p 1) 3 (+ (call-leaf rec s list (+ p 1) 3) 1))
                  (let ((score i64 (call-leaf score3 s seq list p)))
                    (if (>= score best)
                      (progn
                        (set! best score)
                        (call-leaf snap3 s list p 64))))))))
          (if (= (call-leaf gw s 66) orig-hi)
            (call-leaf unsnap3 s list p 48)
            (progn
              (call-leaf unsnap3 s list p 64)
              (if (= (call-leaf rec-len s list (- p 1)) 0)
                (progn
                  (call-leaf delete-rec s list (- p 1))
                  (set! p (- p 1))))
              (if (= (call-leaf rec-len s list (+ p 1)) 0)
                (progn
                  (call-leaf delete-rec s list (+ p 1))
                  (set! p (- p 1))))))))
      (set! p (+ p 1))))
  (return 0))

;; Equality index i on the cleanup stack in scratch.
(def- eq-at ((s (slice u8 mut)) (i i64)) -> i64
  (return (load-u32 s (+ (call-leaf gw s 13) (* 4 i)))))

;; Pushes an equality index at stack depth i.
(def- eq-put ((s (slice u8 mut)) (i i64) (v i64)) -> i64
  (put-u32! s (+ (call-leaf gw s 13) (* 4 i)) v)
  (return v))

;; Duplicates the equality at i into a deletion before it and an insertion in its
;; place, which is how upstream eliminates a trivial equality.
(def- split-eq ((s (slice u8 mut)) (list i64) (i i64)) -> i64
  (let* ((alo i64 (call-leaf rec s list i 1)) (ahi i64 (call-leaf rec s list i 2))
         (blo i64 (call-leaf rec s list i 3)) (bhi i64 (call-leaf rec s list i 4)))
    (call-leaf insert-rec s list i -1 alo ahi blo blo)
    (call-leaf set-rec s list (+ i 1) 1 ahi ahi blo bhi))
  (return i))

;; Upstream diff_cleanupSemantic over the segment starting at lo: trivial equalities
;; go first, then the lossless boundary shifts, then overlaps between a deletion and
;; the insertion after it become equalities of their own.
(def- cleanup-semantic ((s (slice u8 mut)) (seq i64) (list i64) (lo i64)) -> i64
  (let ((changes i64 0) (eqn i64 0) (lastlen i64 0) (p i64 lo)
        (li1 i64 0) (ld1 i64 0) (li2 i64 0) (ld2 i64 0))
    (while (and (< p (call-leaf list-n s list)) (= (call-leaf gw s 29) 0))
      (if (= (call-leaf rec s list p 0) 0)
        (progn
          (call-leaf eq-put s eqn p)
          (set! eqn (+ eqn 1))
          (set! li1 li2) (set! li2 0) (set! ld1 ld2) (set! ld2 0)
          (set! lastlen (call-leaf rec-len s list p)))
        (progn
          (if (= (call-leaf rec s list p 0) 1)
            (set! li2 (+ li2 (call-leaf rec-len s list p)))
            (set! ld2 (+ ld2 (call-leaf rec-len s list p))))
          (if (and (> lastlen 0)
                   (<= lastlen (if (> li1 ld1) li1 ld1))
                   (<= lastlen (if (> li2 ld2) li2 ld2)))
            (progn
              (call-leaf split-eq s list (call-leaf eq-at s (- eqn 1)))
              (set! eqn (- eqn 1))
              (if (> eqn 0)
                (set! eqn (- eqn 1)))
              (set! p (if (> eqn 0) (call-leaf eq-at s (- eqn 1)) (- lo 1)))
              (set! li1 0) (set! ld1 0) (set! li2 0) (set! ld2 0)
              (set! lastlen 0)
              (set! changes 1)))))
      (set! p (+ p 1)))
    (if (!= changes 0)
      (call-leaf cleanup-merge s seq list lo))
    (call-leaf cleanup-lossless s seq list lo)
    (set! p (+ lo 1))
    (while (and (< p (call-leaf list-n s list)) (= (call-leaf gw s 29) 0))
      (if (and (= (call-leaf rec s list (- p 1) 0) -1)
               (= (call-leaf rec s list p 0) 1))
        (let* ((dlo i64 (call-leaf rec s list (- p 1) 1))
               (dhi i64 (call-leaf rec s list (- p 1) 2))
               (ilo i64 (call-leaf rec s list p 3))
               (ihi i64 (call-leaf rec s list p 4))
               (o1 i64 (call-leaf overlap s seq 0 dlo dhi 1 ilo ihi))
               (o2 i64 (call-leaf overlap s seq 1 ilo ihi 0 dlo dhi)))
          (cond
            ((>= o1 o2)
             (if (or (>= (* 2 o1) (- dhi dlo)) (>= (* 2 o1) (- ihi ilo)))
               (progn
                 (call-leaf insert-rec s list p 0 (- dhi o1) dhi ilo (+ ilo o1))
                 (call-leaf set-rec s list (- p 1) -1 dlo (- dhi o1)
                            (call-leaf rec s list (- p 1) 3) (call-leaf rec s list (- p 1) 3))
                 (call-leaf set-rec s list (+ p 1) 1 dhi dhi (+ ilo o1) ihi)
                 (set! p (+ p 1)))))
            ((or (>= (* 2 o2) (- dhi dlo)) (>= (* 2 o2) (- ihi ilo)))
             (progn
               (call-leaf insert-rec s list p 0 dlo (+ dlo o2) (- ihi o2) ihi)
               (call-leaf set-rec s list (- p 1) 1 dlo dlo ilo (- ihi o2))
               (call-leaf set-rec s list (+ p 1) -1 (+ dlo o2) dhi ihi ihi)
               (set! p (+ p 1)))))
          (set! p (+ p 1))))
      (set! p (+ p 1))))
  (return 0))

;; Upstream diff_cleanupEfficiency over the segment starting at lo, with the edit
;; cost the shim extracted. Its half-cost test stays exact in integers, since the shim
;; only sends an integral cost here.
(def- cleanup-efficiency ((s (slice u8 mut)) (seq i64) (list i64) (lo i64) (cost i64)) -> i64
  (let ((changes i64 0) (eqn i64 0) (lastlen i64 0) (p i64 lo)
        (prei i64 0) (pred i64 0) (posti i64 0) (postd i64 0))
    (while (and (< p (call-leaf list-n s list)) (= (call-leaf gw s 29) 0))
      (if (= (call-leaf rec s list p 0) 0)
        (progn
          (if (and (< (call-leaf rec-len s list p) cost) (or (!= posti 0) (!= postd 0)))
            (progn
              (call-leaf eq-put s eqn p)
              (set! eqn (+ eqn 1))
              (set! prei posti) (set! pred postd)
              (set! lastlen (call-leaf rec-len s list p)))
            (progn (set! eqn 0) (set! lastlen 0)))
          (set! posti 0) (set! postd 0))
        (progn
          (if (= (call-leaf rec s list p 0) -1)
            (set! postd 1)
            (set! posti 1))
          (if (and (> lastlen 0)
                   (or (and (!= prei 0) (!= pred 0) (!= posti 0) (!= postd 0))
                       (and (< (* 2 lastlen) cost)
                            (= (+ (+ prei pred) (+ posti postd)) 3))))
            (progn
              (call-leaf split-eq s list (call-leaf eq-at s (- eqn 1)))
              (set! eqn (- eqn 1))
              (set! lastlen 0)
              (if (and (!= prei 0) (!= pred 0))
                (progn (set! posti 1) (set! postd 1) (set! eqn 0))
                (progn
                  (if (> eqn 0)
                    (set! eqn (- eqn 1)))
                  (set! p (if (> eqn 0) (call-leaf eq-at s (- eqn 1)) (- lo 1)))
                  (set! posti 0) (set! postd 0)))
              (set! changes 1)))))
      (set! p (+ p 1)))
    (if (!= changes 0)
      (call-leaf cleanup-merge s seq list lo)))
  (return 0))

;; One half-match seed check. The long and short ranges and their sides sit in header
;; words 40-45, and the best common ranges go to words at2 onward, length first.
(def- half-i ((s (slice u8 mut)) (seq i64) (i i64) (at2 i64)) -> i64
  (let* ((ls i64 (call-leaf gw s 40)) (llo i64 (call-leaf gw s 41)) (lhi i64 (call-leaf gw s 42))
         (ss i64 (call-leaf gw s 43)) (slo i64 (call-leaf gw s 44)) (shi i64 (call-leaf gw s 45))
         (ll i64 (- lhi llo)) (best i64 0)
         (j i64 (call-leaf find-seq s seq ss slo shi ls (+ llo i) (+ (+ llo i) (/ ll 4)) 0)))
    (call-leaf sw s at2 0)
    (while (>= j 0)
      (let* ((p i64 (call-leaf pref s seq ls (+ llo i) lhi ss (+ slo j) shi))
             (q i64 (call-leaf suff s seq ls llo (+ llo i) ss slo (+ slo j))))
        (if (< best (+ q p))
          (progn
            (set! best (+ q p))
            (call-leaf sw s at2 best)
            (call-leaf sw s (+ at2 1) (- i q))
            (call-leaf sw s (+ at2 2) (+ i p))
            (call-leaf sw s (+ at2 3) (- j q))
            (call-leaf sw s (+ at2 4) (+ j p)))))
      (set! j (call-leaf find-seq s seq ss slo shi ls (+ llo i) (+ (+ llo i) (/ ll 4)) (+ j 1))))
    (if (>= (* 2 best) ll)
      (return 1))
    (call-leaf sw s at2 0)
    (return 0)))

;; Upstream diff_halfMatch over two ranges. A match writes the common middle's ranges
;; to header words 64-67 and returns one. The timeout question is the caller's, since
;; upstream only asks whether the configured timeout is positive.
(def- half-match ((s (slice u8 mut)) (seq i64) (alo i64) (ahi i64) (blo i64) (bhi i64)) -> i64
  (let ((inv i64 (if (> (- ahi alo) (- bhi blo)) 0 1)))
    (if (= inv 0)
      (progn
        (call-leaf sw s 40 0) (call-leaf sw s 41 alo) (call-leaf sw s 42 ahi)
        (call-leaf sw s 43 1) (call-leaf sw s 44 blo) (call-leaf sw s 45 bhi))
      (progn
        (call-leaf sw s 40 1) (call-leaf sw s 41 blo) (call-leaf sw s 42 bhi)
        (call-leaf sw s 43 0) (call-leaf sw s 44 alo) (call-leaf sw s 45 ahi)))
    (let* ((ll i64 (- (call-leaf gw s 42) (call-leaf gw s 41)))
           (sl i64 (- (call-leaf gw s 45) (call-leaf gw s 44))))
      (if (or (< ll 4) (< (* 2 sl) ll))
        (return 0))
      (let* ((h1 i64 (call-leaf half-i s seq (/ (+ ll 3) 4) 48))
             (h2 i64 (call-leaf half-i s seq (/ (+ ll 1) 2) 56))
             (at2 i64 0))
        (cond
          ((and (= h1 0) (= h2 0)) (return 0))
          ((= h2 0) (set! at2 48))
          ((= h1 0) (set! at2 56))
          ((> (call-leaf gw s 48) (call-leaf gw s 56)) (set! at2 48))
          (t (set! at2 56)))
        (if (= inv 0)
          (progn
            (call-leaf sw s 64 (+ alo (call-leaf gw s (+ at2 1))))
            (call-leaf sw s 65 (+ alo (call-leaf gw s (+ at2 2))))
            (call-leaf sw s 66 (+ blo (call-leaf gw s (+ at2 3))))
            (call-leaf sw s 67 (+ blo (call-leaf gw s (+ at2 4)))))
          (progn
            (call-leaf sw s 64 (+ alo (call-leaf gw s (+ at2 3))))
            (call-leaf sw s 65 (+ alo (call-leaf gw s (+ at2 4))))
            (call-leaf sw s 66 (+ blo (call-leaf gw s (+ at2 1))))
            (call-leaf sw s 67 (+ blo (call-leaf gw s (+ at2 2))))))
        (return 1)))))

;; Hash of a text range, enough to spread lines over the table. Equality still reads
;; the ranges themselves, so a collision only costs a probe.
(def- line-hash ((s (slice u8 mut)) (side i64) (lo i64) (hi i64)) -> i64
  (let ((b i64 (call-leaf gw s side)) (h i64 (+ 1469598103934665603 (- hi lo))) (i i64 lo))
    (while (< i hi)
      (set! h (* (bit-xor h (call-leaf sym s b i)) 1099511628211))
      (set! i (+ i 1)))
    (return h)))

;; Unique-line identifier for a range, or -1. The table holds identifiers directly,
;; with zero for an empty slot, which is one reason upstream's blank zeroth line helps.
(def- line-lookup ((s (slice u8 mut)) (side i64) (lo i64) (hi i64) (h i64)) -> i64
  (let* ((sz i64 (call-leaf gw s 8)) (i i64 (bit-and h (- sz 1))))
    (while (= 1 1)
      (let ((id i64 (load-u32 s (+ (call-leaf gw s 7) (* 4 i)))))
        (if (= id 0)
          (return -1))
        (let* ((b i64 (+ (call-leaf gw s 6) (* 16 id)))
               (sl i64 (load-u32 s (+ b 4))) (sh i64 (load-u32 s (+ b 8))))
          (if (and (= (- sh sl) (- hi lo))
                   (= (call-leaf pref s 0 (load-u32 s b) sl sh side lo hi) (- hi lo)))
            (return id))))
      (set! i (bit-and (+ i 1) (- sz 1))))
    (return -1)))

;; Records a new unique line and puts it in the hash, replacing an identical entry the
;; way upstream's dictionary assignment does at a bailout point.
(def- line-add ((s (slice u8 mut)) (side i64) (lo i64) (hi i64)) -> i64
  (let* ((id i64 (call-leaf gw s 30)) (b i64 (+ (call-leaf gw s 6) (* 16 id)))
         (sz i64 (call-leaf gw s 8))
         (i i64 (bit-and (call-leaf line-hash s side lo hi) (- sz 1))))
    (put-u32! s b side)
    (put-u32! s (+ b 4) lo)
    (put-u32! s (+ b 8) hi)
    (call-leaf sw s 30 (+ id 1))
    (while (= 1 1)
      (let ((old i64 (load-u32 s (+ (call-leaf gw s 7) (* 4 i)))))
        (if (= old 0)
          (progn
            (put-u32! s (+ (call-leaf gw s 7) (* 4 i)) id)
            (return id)))
        (let* ((ob i64 (+ (call-leaf gw s 6) (* 16 old)))
               (sl i64 (load-u32 s (+ ob 4))) (sh i64 (load-u32 s (+ ob 8))))
          (if (and (= (- sh sl) (- hi lo))
                   (= (call-leaf pref s 0 (load-u32 s ob) sl sh side lo hi) (- hi lo)))
            (progn
              (put-u32! s (+ (call-leaf gw s 7) (* 4 i)) id)
              (return id)))))
      (set! i (bit-and (+ i 1) (- sz 1))))
    (return id)))

;; Encodes one text range as integer line identifiers beside their start positions.
;; Upstream uses the identifier as a codepoint, surrogates included, and bails out to
;; one final line at its two limits; this keeps those limits and drops the codepoints.
(def- munge-lines ((s (slice u8 mut)) (side i64) (lo i64) (hi i64) (maxlines i64)) -> i64
  (let* ((ids i64 (call-leaf gw s (+ 2 side))) (pos i64 (call-leaf gw s (+ 4 side)))
         (b i64 (call-leaf gw s side)) (n i64 (- hi lo))
         (count i64 0) (ls i64 0) (le i64 -1))
    (while (< le (- n 1))
      (set! le -1)
      (let ((i i64 (+ lo ls)))
        (while (< i hi)
          (if (= (call-leaf sym s b i) 10)
            (progn (set! le (- i lo)) (set! i hi))
            (set! i (+ i 1)))))
      (if (< le 0)
        (set! le (- n 1)))
      (let* ((start i64 ls) (end i64 (+ le 1))
             (h i64 (call-leaf line-hash s side (+ lo start) (+ lo end)))
             (id i64 (call-leaf line-lookup s side (+ lo start) (+ lo end) h)))
        (if (< id 0)
          (progn
            (if (= (call-leaf gw s 30) maxlines)
              (progn
                (set! end n)
                (set! le n)))
            (set! id (call-leaf line-add s side (+ lo start) (+ lo end)))))
        (put-u32! s (+ ids (* 4 count)) id)
        (put-u32! s (+ pos (* 4 count)) (+ lo start))
        (set! count (+ count 1))
        (set! ls (+ le 1))))
    (put-u32! s (+ pos (* 4 count)) hi)
    (return count)))

;; Starts line mode for one compute task: clears the table, encodes both texts with
;; upstream's two limits, and queues the line diff ahead of its continuation.
(def- start-linemode ((s (slice u8 mut))) -> i64
  (let ((i i64 0))
    (while (< i (call-leaf gw s 8))
      (put-u32! s (+ (call-leaf gw s 7) (* 4 i)) 0)
      (set! i (+ i 1))))
  (call-leaf sw s 30 1)
  (let* ((c1 i64 (call-leaf munge-lines s 0 (call-leaf tf s 3) (call-leaf tf s 4) 666666))
         (c2 i64 (call-leaf munge-lines s 1 (call-leaf tf s 5) (call-leaf tf s 6) 1114111)))
    (call-leaf set-list-n s 1 0)
    (call-leaf push-task s 6 0 (call-leaf tf s 2)
               (call-leaf tf s 3) (call-leaf tf s 4) (call-leaf tf s 5) (call-leaf tf s 6) 0)
    (call-leaf push-task s 0 1 1 0 c1 0 c2 0))
  (return 0))

;; Upstream diff_bisect for the running task, with the host's deadline present as a
;; work budget. The budget check sits at the start of every outer iteration, where
;; upstream reads the wall clock, and a spent budget breaks into a deletion and an
;; insertion and leaves the surrounding stages to
;; finish. A middle snake queues both halves as ordinary main tasks.
(def- bisect ((s (slice u8 mut))) -> i64
  (let* ((seq i64 (call-leaf tf s 1)) (list i64 (call-leaf tf s 2))
         (alo i64 (call-leaf tf s 3)) (ahi i64 (call-leaf tf s 4))
         (blo i64 (call-leaf tf s 5)) (bhi i64 (call-leaf tf s 6))
         (a i64 (call-leaf seq-base s seq 0)) (b i64 (call-leaf seq-base s seq 1))
         (n1 i64 (- ahi alo)) (n2 i64 (- bhi blo))
         (maxd i64 (/ (+ (+ n1 n2) 1) 2)) (vo i64 maxd) (vl i64 (* 2 maxd))
         (v1 i64 (call-leaf gw s 9)) (v2 i64 (call-leaf gw s 10))
         (delta i64 (- n1 n2)) (front i64 (if (!= (mod delta 2) 0) 1 0))
         (k1s i64 0) (k1e i64 0) (k2s i64 0) (k2e i64 0)
         (work i64 (call-leaf gw s 27)) (d i64 0) (done i64 0))
    (let ((i i64 0))
      (while (< i vl)
        (put-u64! s (+ v1 (* 8 i)) -1)
        (put-u64! s (+ v2 (* 8 i)) -1)
        (set! i (+ i 1))))
    (put-u64! s (+ v1 (* 8 (+ vo 1))) 0)
    (put-u64! s (+ v2 (* 8 (+ vo 1))) 0)
    (while (and (< d maxd) (= done 0))
      (if (and (!= (call-leaf gw s 25) 0) (>= work (call-leaf gw s 24)))
        (progn
          (call-leaf sw s 27 work)
          (call-leaf sw s 26 1)
          (set! done 2)))
      (if (= done 0)
        (progn
          (let ((k1 i64 (+ (- 0 d) k1s)))
            (while (and (< k1 (- (+ d 1) k1e)) (= done 0))
              (set! work (+ work 1))
              (let* ((ko i64 (+ vo k1))
                     (x1 i64 (if (or (= k1 (- 0 d))
                                     (and (!= k1 d)
                                          (< (load-u64 s (+ v1 (* 8 (- ko 1))))
                                             (load-u64 s (+ v1 (* 8 (+ ko 1)))))))
                               (load-u64 s (+ v1 (* 8 (+ ko 1))))
                               (+ (load-u64 s (+ v1 (* 8 (- ko 1)))) 1)))
                     (y1 i64 (- x1 k1)))
                (while (and (< x1 n1) (< y1 n2)
                            (= (call-leaf sym s a (+ alo x1)) (call-leaf sym s b (+ blo y1))))
                  (set! x1 (+ x1 1)) (set! y1 (+ y1 1)) (set! work (+ work 1)))
                (put-u64! s (+ v1 (* 8 ko)) x1)
                (cond
                  ((> x1 n1) (set! k1e (+ k1e 2)))
                  ((> y1 n2) (set! k1s (+ k1s 2)))
                  ((!= front 0)
                   (let ((k2o i64 (- (+ vo delta) k1)))
                     (if (and (>= k2o 0) (< k2o vl) (!= (load-u64 s (+ v2 (* 8 k2o))) -1))
                       (if (>= x1 (- n1 (load-u64 s (+ v2 (* 8 k2o)))))
                         (progn
                           (call-leaf sw s 40 x1) (call-leaf sw s 41 y1)
                           (set! done 1))))))))
              (set! k1 (+ k1 2))))
          (let ((k2 i64 (+ (- 0 d) k2s)))
            (while (and (< k2 (- (+ d 1) k2e)) (= done 0))
              (set! work (+ work 1))
              (let* ((ko i64 (+ vo k2))
                     (x2 i64 (if (or (= k2 (- 0 d))
                                     (and (!= k2 d)
                                          (< (load-u64 s (+ v2 (* 8 (- ko 1))))
                                             (load-u64 s (+ v2 (* 8 (+ ko 1)))))))
                               (load-u64 s (+ v2 (* 8 (+ ko 1))))
                               (+ (load-u64 s (+ v2 (* 8 (- ko 1)))) 1)))
                     (y2 i64 (- x2 k2)))
                (while (and (< x2 n1) (< y2 n2)
                            (= (call-leaf sym s a (- (- ahi 1) x2))
                               (call-leaf sym s b (- (- bhi 1) y2))))
                  (set! x2 (+ x2 1)) (set! y2 (+ y2 1)) (set! work (+ work 1)))
                (put-u64! s (+ v2 (* 8 ko)) x2)
                (cond
                  ((> x2 n1) (set! k2e (+ k2e 2)))
                  ((> y2 n2) (set! k2s (+ k2s 2)))
                  ((= front 0)
                   (let ((k1o i64 (- (+ vo delta) k2)))
                     (if (and (>= k1o 0) (< k1o vl) (!= (load-u64 s (+ v1 (* 8 k1o))) -1))
                       (let* ((x1 i64 (load-u64 s (+ v1 (* 8 k1o))))
                              (y1 i64 (- (+ vo x1) k1o)))
                         (if (>= x1 (- n1 x2))
                           (progn
                             (call-leaf sw s 40 x1) (call-leaf sw s 41 y1)
                             (set! done 1)))))))))
              (set! k2 (+ k2 2))))
          (set! d (+ d 1)))))
    (call-leaf sw s 27 work)
    (if (= done 1)
      (let ((x i64 (call-leaf gw s 40)) (y i64 (call-leaf gw s 41)))
        (call-leaf push-task s 0 seq list (+ alo x) ahi (+ blo y) bhi 0)
        (call-leaf push-task s 0 seq list alo (+ alo x) blo (+ blo y) 0))
      (progn
        (call-leaf append-rec s list -1 alo ahi blo blo)
        (call-leaf append-rec s list 1 ahi ahi blo bhi)))
    (return 0)))

;; One diff_main task: equality and the common trims happen now, while the middle and
;; the finishing merge go on the stack. Pushing the finish first keeps this call's
;; records as the tail of their list when the merge runs.
(def- main-task ((s (slice u8 mut))) -> i64
  (let* ((seq i64 (call-leaf tf s 1)) (list i64 (call-leaf tf s 2))
         (alo i64 (call-leaf tf s 3)) (ahi i64 (call-leaf tf s 4))
         (blo i64 (call-leaf tf s 5)) (bhi i64 (call-leaf tf s 6)))
    (if (and (= (- ahi alo) (- bhi blo))
             (= (call-leaf pref s seq 0 alo ahi 1 blo bhi) (- ahi alo)))
      (progn
        (if (> ahi alo)
          (call-leaf append-rec s list 0 alo ahi blo bhi))
        (return 0)))
    (let* ((seg i64 (call-leaf list-n s list))
           (pre i64 (call-leaf pref s seq 0 alo ahi 1 blo bhi))
           (suf i64 (call-leaf suff s seq 0 (+ alo pre) ahi 1 (+ blo pre) bhi)))
      (if (> pre 0)
        (call-leaf append-rec s list 0 alo (+ alo pre) blo (+ blo pre)))
      (let ((n i64 (call-leaf push-task s 1 seq list alo ahi blo bhi 0)))
        (call-leaf set-aux s n 0 seg)
        (call-leaf set-aux s n 1 suf))
      (call-leaf push-task s 2 seq list (+ alo pre) (- ahi suf) (+ blo pre) (- bhi suf)
                  (call-leaf tf s 7))))
  (return 0))

;; One diff_compute task, in upstream's order: empty sides, a shorter text inside the
;; longer one, a single symbol, the half match, line mode, and finally the bisect.
(def- compute-task ((s (slice u8 mut))) -> i64
  (let* ((seq i64 (call-leaf tf s 1)) (list i64 (call-leaf tf s 2))
         (alo i64 (call-leaf tf s 3)) (ahi i64 (call-leaf tf s 4))
         (blo i64 (call-leaf tf s 5)) (bhi i64 (call-leaf tf s 6))
         (n1 i64 (- ahi alo)) (n2 i64 (- bhi blo)))
    (cond
      ((= n1 0) (call-leaf append-rec s list 1 alo alo blo bhi))
      ((= n2 0) (call-leaf append-rec s list -1 alo ahi blo blo))
      (t
       (let* ((longa i64 (if (> n1 n2) 1 0))
              (i i64 (if (= longa 1)
                       (call-leaf find-seq s seq 0 alo ahi 1 blo bhi 0)
                       (call-leaf find-seq s seq 1 blo bhi 0 alo ahi 0))))
         (cond
           ((>= i 0)
            (if (= longa 1)
              (progn
                (call-leaf append-rec s list -1 alo (+ alo i) blo blo)
                (call-leaf append-rec s list 0 (+ alo i) (+ (+ alo i) n2) blo bhi)
                (call-leaf append-rec s list -1 (+ (+ alo i) n2) ahi bhi bhi))
              (progn
                (call-leaf append-rec s list 1 alo alo blo (+ blo i))
                (call-leaf append-rec s list 0 alo ahi (+ blo i) (+ (+ blo i) n1))
                (call-leaf append-rec s list 1 ahi ahi (+ (+ blo i) n1) bhi))))
           ((= (if (< n1 n2) n1 n2) 1)
            (progn
              (call-leaf append-rec s list -1 alo ahi blo blo)
              (call-leaf append-rec s list 1 ahi ahi blo bhi)))
           ((and (!= (call-leaf gw s 28) 0)
                 (!= (call-leaf half-match s seq alo ahi blo bhi) 0))
            (progn
              (call-leaf push-task s 0 seq list (call-leaf gw s 65) ahi
                          (call-leaf gw s 67) bhi (call-leaf tf s 7))
              (call-leaf push-task s 3 seq list (call-leaf gw s 64) (call-leaf gw s 65)
                          (call-leaf gw s 66) (call-leaf gw s 67) 1)
              (call-leaf push-task s 0 seq list alo (call-leaf gw s 64)
                          blo (call-leaf gw s 66) (call-leaf tf s 7))))
           ((and (!= (call-leaf tf s 7) 0) (> n1 100) (> n2 100))
            (call-leaf start-linemode s))
           (t (call-leaf push-task s 7 seq list alo ahi blo bhi 0)))))))
  (return 0))

;; Line mode after the line diff: position arrays turn line ranges back into text
;; ranges in place, semantic cleanup removes freak matches, and a dummy equality
;; makes the final replacement block look like every other one.
(def- line-after ((s (slice u8 mut))) -> i64
  (let* ((pa i64 (call-leaf gw s 4)) (pb i64 (call-leaf gw s 5))
         (n i64 (call-leaf list-n s 1)) (i i64 0))
    (while (< i n)
      (call-leaf set-rec s 1 i (call-leaf rec s 1 i 0)
                  (load-u32 s (+ pa (* 4 (call-leaf rec s 1 i 1))))
                  (load-u32 s (+ pa (* 4 (call-leaf rec s 1 i 2))))
                  (load-u32 s (+ pb (* 4 (call-leaf rec s 1 i 3))))
                  (load-u32 s (+ pb (* 4 (call-leaf rec s 1 i 4)))))
      (set! i (+ i 1))))
  (call-leaf cleanup-semantic s 0 1 0)
  (let* ((n i64 (call-leaf list-n s 1))
         (ca i64 (if (> n 0) (call-leaf rec s 1 (- n 1) 2) (call-leaf tf s 3)))
         (cb i64 (if (> n 0) (call-leaf rec s 1 (- n 1) 4) (call-leaf tf s 5))))
    (call-leaf append-rec s 1 0 ca ca cb cb))
  (let ((n i64 (call-leaf push-task s 5 0 (call-leaf tf s 2)
                          (call-leaf tf s 3) (call-leaf tf s 4)
                          (call-leaf tf s 5) (call-leaf tf s 6) 0)))
    (call-leaf set-aux s n 0 0))
  (return 0))

;; Line mode's rediff walk, resumed from its frame after each replacement diff. A
;; block holding both deletions and insertions goes back through diff_main character
;; by character; anything else is copied across as it stands, and the dummy equality
;; at the end is never emitted.
(def- line-rediff ((s (slice u8 mut))) -> i64
  (let* ((list i64 (call-leaf tf s 2)) (p i64 (call-leaf tf s 8))
         (start i64 (call-leaf tf s 9)) (cd i64 (call-leaf tf s 10))
         (ci i64 (call-leaf tf s 11)) (dlo i64 (call-leaf tf s 12))
         (dhi i64 (call-leaf tf s 13)) (ilo i64 (call-leaf tf s 14))
         (ihi i64 (call-leaf tf s 15)) (n i64 (call-leaf list-n s 1)))
    (while (< p n)
      (let ((op i64 (call-leaf rec s 1 p 0)))
        (cond
          ((= op 1)
           (progn
             (if (= ci 0) (set! ilo (call-leaf rec s 1 p 3)))
             (set! ihi (call-leaf rec s 1 p 4))
             (set! ci (+ ci 1)) (set! p (+ p 1))))
          ((= op -1)
           (progn
             (if (= cd 0) (set! dlo (call-leaf rec s 1 p 1)))
             (set! dhi (call-leaf rec s 1 p 2))
             (set! cd (+ cd 1)) (set! p (+ p 1))))
          (t
           (let ((dummy i64 (if (= p (- n 1)) 1 0)))
             (if (and (>= cd 1) (>= ci 1))
               (progn
                 (let ((m i64 (call-leaf push-task s 5 0 list
                                         (call-leaf tf s 3) (call-leaf tf s 4)
                                         (call-leaf tf s 5) (call-leaf tf s 6) 0)))
                   (call-leaf set-aux s m 0 (+ p 1))
                   (call-leaf set-aux s m 1 (+ p 1)))
                 (if (= dummy 0)
                   (call-leaf push-task s 3 0 list (call-leaf rec s 1 p 1)
                               (call-leaf rec s 1 p 2) (call-leaf rec s 1 p 3)
                               (call-leaf rec s 1 p 4) 1))
                 (call-leaf push-task s 0 0 list dlo dhi ilo ihi 0)
                 (return 0))
               (progn
                 (let ((k i64 start))
                   (while (< k p)
                     (call-leaf append-rec s list (call-leaf rec s 1 k 0)
                                 (call-leaf rec s 1 k 1) (call-leaf rec s 1 k 2)
                                 (call-leaf rec s 1 k 3) (call-leaf rec s 1 k 4))
                     (set! k (+ k 1))))
                 (if (= dummy 0)
                   (call-leaf append-rec s list 0 (call-leaf rec s 1 p 1)
                               (call-leaf rec s 1 p 2) (call-leaf rec s 1 p 3)
                               (call-leaf rec s 1 p 4)))
                 (set! p (+ p 1))
                 (set! start p) (set! cd 0) (set! ci 0)))))))))
  (return 0))

;; Runs tasks until the stack empties or a status stops the engine. The running frame
;; is copied into header words first, since children reuse the stack slot it came from.
(def- run-engine ((s (slice u8 mut))) -> i64
  (while (and (> (call-leaf gw s 21) 0) (= (call-leaf gw s 29) 0))
    (let* ((n i64 (- (call-leaf gw s 21) 1))
           (b i64 (+ (call-leaf gw s 14) (* 64 n))) (i i64 0))
      (call-leaf sw s 21 n)
      (while (< i 16)
        (call-leaf sw s (+ 80 i) (load-u32 s (+ b (* 4 i))))
        (set! i (+ i 1))))
    (cond
      ((= (call-leaf tf s 0) 0) (call-leaf main-task s))
      ((= (call-leaf tf s 0) 1)
       (progn
         (if (> (call-leaf tf s 9) 0)
           (call-leaf append-rec s (call-leaf tf s 2) 0
                       (- (call-leaf tf s 4) (call-leaf tf s 9)) (call-leaf tf s 4)
                       (- (call-leaf tf s 6) (call-leaf tf s 9)) (call-leaf tf s 6)))
         (call-leaf cleanup-merge s (call-leaf tf s 1) (call-leaf tf s 2) (call-leaf tf s 8))))
      ((= (call-leaf tf s 0) 2) (call-leaf compute-task s))
      ((= (call-leaf tf s 0) 3)
       (call-leaf append-rec s (call-leaf tf s 2) (- (call-leaf tf s 7) 1)
                   (call-leaf tf s 3) (call-leaf tf s 4)
                   (call-leaf tf s 5) (call-leaf tf s 6)))
      ((= (call-leaf tf s 0) 5) (call-leaf line-rediff s))
      ((= (call-leaf tf s 0) 6) (call-leaf line-after s))
      (t (call-leaf bisect s))))
  (return (call-leaf gw s 29)))

;; Writes a diff list as the generated tuple tape and returns its length. Encoding
;; starts past the scratch header and slides down at the end, since the tape belongs
;; at offset zero and the header is still being read while it's built.
(def- encode-diffs ((s (slice u8 mut)) (list i64)) -> i64
  (let ((pos i64 1024) (n i64 (call-leaf list-n s list)) (i i64 0))
    (if (!= (call-leaf gw s 29) 0)
      (progn
        (put-u64! s 0 1)
        (put-u64! s 8 (+ (call-leaf gw s 29) 1))
        (put-u64! s 16 0)
        (return 24)))
    (put-u64! s pos (+ n (call-leaf gw s 26)))
    (set! pos (+ pos 8))
    (while (< i n)
      (let* ((op i64 (call-leaf rec s list i 0))
             (side i64 (if (= op 1) 1 0))
             (b i64 (call-leaf gw s side))
             (lo i64 (call-leaf rec s list i (+ 1 (* 2 side))))
             (hi i64 (call-leaf rec s list i (+ 2 (* 2 side))))
             (bytes i64 0) (k i64 lo))
        (while (< k hi)
          (set! bytes (+ bytes (call-leaf cp-bytes (call-leaf sym s b k))))
          (set! k (+ k 1)))
        (put-u64! s pos op)
        (put-u64! s (+ pos 8) bytes)
        (set! pos (+ pos 16))
        (set! k lo)
        (while (< k hi)
          (set! pos (call-leaf encode-cp s pos (call-leaf sym s b k)))
          (set! k (+ k 1))))
      (set! i (+ i 1)))
    (if (!= (call-leaf gw s 26) 0)
      (progn
        (put-u64! s pos 4)
        (put-u64! s (+ pos 8) 0)
        (set! pos (+ pos 16))))
    (let ((len i64 (- pos 1024)) (k i64 0))
      (while (< k len)
        (put! s k (at s (+ 1024 k)))
        (set! k (+ k 1)))
      (return len))))

;; Copies the host's Unicode classes into scratch, where boundary scoring finds them.
(def- take-classes ((s (slice u8 mut)) (classes (slice u8))) -> i64
  (if (> (len classes) 0)
    (slice-memcpy! s (call-leaf gw s 15) classes 0 (len classes)))
  (return (len classes)))

;; Scans a diff tape before layout: byte totals for each sequence go to header words
;; 40 and 41, and an operation outside the three upstream ones returns one. The shim
;; has already checked types and arity, so this is the kernel's own domain check.
(def- tape-totals ((s (slice u8 mut)) (tape (slice u8))) -> i64
  (let ((n i64 (call-leaf word tape 0)) (pos i64 8) (i i64 0) (na i64 0) (nb i64 0))
    (while (< i n)
      (let* ((op i64 (call-leaf word tape pos)) (len i64 (call-leaf word tape (+ pos 8))))
        (if (and (!= op -1) (!= op 0) (!= op 1))
          (return 1))
        (if (!= op 1) (set! na (+ na len)))
        (if (!= op -1) (set! nb (+ nb len)))
        (set! pos (+ (+ pos 16) len)))
      (set! i (+ i 1)))
    (call-leaf sw s 40 na)
    (call-leaf sw s 41 nb)
    (call-leaf sw s 42 n)
    (return 0)))

;; Builds the two sequences and the main diff list a tape describes. An equality is
;; copied into both sequences, which is what makes an arbitrary caller's list look
;; exactly like one the engine produced.
(def- tape-setup ((s (slice u8 mut)) (tape (slice u8))) -> i64
  (let ((n i64 (call-leaf word tape 0)) (pos i64 8) (i i64 0) (ca i64 0) (cb i64 0))
    (while (< i n)
      (let* ((op i64 (call-leaf word tape pos)) (len i64 (call-leaf word tape (+ pos 8)))
             (lo i64 (+ pos 16)))
        (cond
          ((= op 0)
           (let ((end i64 (call-leaf decode s (call-leaf gw s 0) tape lo (+ lo len) ca)))
             (let ((k i64 ca))
               (while (< k end)
                 (put-u32! s (+ (call-leaf gw s 1) (* 4 (+ cb (- k ca))))
                           (call-leaf sym s (call-leaf gw s 0) k))
                 (set! k (+ k 1))))
             (call-leaf append-rec s 0 0 ca end cb (+ cb (- end ca)))
             (set! cb (+ cb (- end ca)))
             (set! ca end)))
          ((= op -1)
           (let ((end i64 (call-leaf decode s (call-leaf gw s 0) tape lo (+ lo len) ca)))
             (call-leaf append-rec s 0 -1 ca end cb cb)
             (set! ca end)))
          (t
           (let ((end i64 (call-leaf decode s (call-leaf gw s 1) tape lo (+ lo len) cb)))
             (call-leaf append-rec s 0 1 ca ca cb end)
             (set! cb end))))
        (set! pos (+ lo len)))
      (set! i (+ i 1)))
    (call-leaf sw s 17 ca)
    (call-leaf sw s 18 cb)
    (return 0)))

;; Shared setup for a text kernel: layout, both texts decoded, and classes in place.
;; Returns the buffer the kernel needs when the bridge hasn't provided it yet.
(def- text-setup ((s (slice u8 mut)) (a (slice u8)) (b (slice u8))
                  (ncl i64) (full i64)) -> i64
  (let* ((n i64 (+ (len a) (len b)))
         (outcap i64 (+ (+ 2048 n) (* 16 (+ (* 2 n) 512))))
         (need i64 (call-leaf layout s (len a) (len b) ncl outcap full)))
    (if (> need (len s))
      (return need))
    (call-leaf sw s 17 (call-leaf decode s (call-leaf gw s 0) a 0 (len a) 0))
    (call-leaf sw s 18 (call-leaf decode s (call-leaf gw s 1) b 0 (len b) 0))
    (return 0)))

;; Codepoint at src[i] packed with its width, for the streaming leaf kernels.
(def- next-cp ((src (slice u8)) (i i64)) -> i64
  (let ((b i64 (at src i)))
    (cond
      ((< b 128) (return (+ (* b 4) 0)))
      ((< b 224)
       (return (+ (* (bit-or (shl (bit-and b 31) 6) (bit-and (at src (+ i 1)) 63)) 4) 1)))
      ((< b 240)
       (return (+ (* (bit-or (shl (bit-and b 15) 12)
                             (bit-or (shl (bit-and (at src (+ i 1)) 63) 6)
                                     (bit-and (at src (+ i 2)) 63))) 4) 2)))
      (t
       (return (+ (* (bit-or (shl (bit-and b 7) 18)
                             (bit-or (shl (bit-and (at src (+ i 1)) 63) 12)
                                     (bit-or (shl (bit-and (at src (+ i 2)) 63) 6)
                                             (bit-and (at src (+ i 3)) 63)))) 4) 3))))))

;; diff_commonPrefix, counted in codepoints. A byte comparison would split a
;; codepoint the two texts only partly share, so this decodes as it goes.
(def common_prefix ((a (slice u8)) (b (slice u8))) -> i64
  (let ((i i64 0) (j i64 0) (n i64 0))
    (while (and (< i (len a)) (< j (len b)))
      (let ((x i64 (call-leaf next-cp a i)) (y i64 (call-leaf next-cp b j)))
        (if (!= (/ x 4) (/ y 4))
          (return n))
        (set! i (+ i (+ (mod x 4) 1)))
        (set! j (+ j (+ (mod y 4) 1)))
        (set! n (+ n 1))))
    (return n)))

;; Start of the codepoint ending at src[hi), found by stepping over continuations.
(def- prev-start ((src (slice u8)) (hi i64)) -> i64
  (let ((i i64 (- hi 1)))
    (while (= (bit-and (at src i) 192) 128)
      (set! i (- i 1)))
    (return i)))

;; diff_commonSuffix, counted in codepoints from the ends of both texts.
(def common_suffix ((a (slice u8)) (b (slice u8))) -> i64
  (let ((i i64 (len a)) (j i64 (len b)) (n i64 0))
    (while (and (> i 0) (> j 0))
      (let* ((si i64 (call-leaf prev-start a i)) (sj i64 (call-leaf prev-start b j)))
        (if (!= (/ (call-leaf next-cp a si) 4) (/ (call-leaf next-cp b sj) 4))
          (return n))
        (set! i si) (set! j sj) (set! n (+ n 1))))
    (return n)))

;; diff_commonOverlap through scratch, because its growing-pattern search needs
;; random access to codepoints rather than a stream of them.
(def common_overlap ((a (slice u8)) (b (slice u8)) (out (slice u8 mut))) -> i64
  (let ((need i64 (call-leaf text-setup out a b 0 0)))
    (if (> need 0)
      (return need))
    (let ((v i64 (call-leaf overlap out 0 0 0 (call-leaf gw out 17)
                            1 0 (call-leaf gw out 18))))
      (put-u64! out 0 v)
      (return 8))))

;; diff_halfMatch as an optional five-string tuple. The caller has already asked
;; whether the configured timeout allows a half match at all.
(def half_match ((a (slice u8)) (b (slice u8)) (out (slice u8 mut))) -> i64
  (let ((need i64 (call-leaf text-setup out a b 0 0)))
    (if (> need 0)
      (return need))
    (if (= (call-leaf half-match out 0 0 (call-leaf gw out 17) 0 (call-leaf gw out 18)) 0)
      (progn (put-u64! out 0 0) (return 8)))
    (let ((pos i64 1024) (i i64 0))
      (put-u64! out pos 1)
      (set! pos (+ pos 8))
      (while (< i 5)
        (let* ((side i64 (if (or (= i 2) (= i 3)) 1 0))
               (lo i64 (cond ((= i 0) 0)
                             ((= i 1) (call-leaf gw out 65))
                             ((= i 2) 0)
                             ((= i 3) (call-leaf gw out 67))
                             (t (call-leaf gw out 64))))
               (hi i64 (cond ((= i 0) (call-leaf gw out 64))
                             ((= i 1) (call-leaf gw out 17))
                             ((= i 2) (call-leaf gw out 66))
                             ((= i 3) (call-leaf gw out 18))
                             (t (call-leaf gw out 65))))
               (base i64 (call-leaf gw out side)) (bytes i64 0) (k i64 lo))
          (while (< k hi)
            (set! bytes (+ bytes (call-leaf cp-bytes (call-leaf sym out base k))))
            (set! k (+ k 1)))
          (put-u64! out pos bytes)
          (set! pos (+ pos 8))
          (set! k lo)
          (while (< k hi)
            (set! pos (call-leaf encode-cp out pos (call-leaf sym out base k)))
            (set! k (+ k 1))))
        (set! i (+ i 1)))
      (let ((len i64 (- pos 1024)) (k i64 0))
        (while (< k len)
          (put! out k (at out (+ 1024 k)))
          (set! k (+ k 1)))
        (return len)))))

;; The fallback tape: one record whose operation no valid diff can hold.
(def- sentinel ((s (slice u8 mut)) (op i64)) -> i64
  (put-u64! s 0 1)
  (put-u64! s 8 op)
  (put-u64! s 16 0)
  (return 24))

;; One cleanup kernel's shared path from tape to tape. Which selects merge, semantic,
;; lossless, or efficiency, and all four run the code the collapsed engine runs.
(def- cleanup-run ((s (slice u8 mut)) (tape (slice u8)) (classes (slice u8))
                   (which i64) (cost i64) (ncl i64)) -> i64
  (if (!= (call-leaf tape-totals s tape) 0)
    (return (call-leaf sentinel s 3)))
  (let* ((na i64 (+ (call-leaf gw s 40) (call-leaf gw s 42)))
         (nb i64 (call-leaf gw s 41))
         (n i64 (+ na nb))
         (outcap i64 (+ (+ 2048 (len tape)) (* 16 (+ (* 2 n) 512))))
         (need i64 (call-leaf layout s na nb ncl outcap 2)))
    (if (> need (len s))
      (return need))
    (call-leaf tape-setup s tape)
    (if (> ncl 0)
      (call-leaf take-classes s classes))
    (cond
      ((= which 0) (call-leaf cleanup-merge s 0 0 0))
      ((= which 1) (call-leaf cleanup-semantic s 0 0 0))
      ((= which 2) (call-leaf cleanup-lossless s 0 0 0))
      (t (call-leaf cleanup-efficiency s 0 0 0 cost)))
    (return (call-leaf encode-diffs s 0))))

;; diff_cleanupMerge over a tuple list.
(def cleanup_merge ((tape (slice u8)) (out (slice u8 mut))) -> i64
  (return (call-leaf cleanup-run out tape tape 0 0 0)))

;; diff_cleanupSemantic, with the interpreter's classes for this call's characters.
(def cleanup_semantic ((tape (slice u8)) (classes (slice u8)) (out (slice u8 mut))) -> i64
  (return (call-leaf cleanup-run out tape classes 1 0 (len classes))))

;; diff_cleanupSemanticLossless, with those same classes.
(def cleanup_lossless ((tape (slice u8)) (classes (slice u8)) (out (slice u8 mut))) -> i64
  (return (call-leaf cleanup-run out tape classes 2 0 (len classes))))

;; diff_cleanupEfficiency, with the integral edit cost the shim extracted.
(def cleanup_efficiency ((tape (slice u8)) (cost i64) (out (slice u8 mut))) -> i64
  (return (call-leaf cleanup-run out tape tape 3 cost 0)))

;; Whether every operation on a tape is one of the three upstream ones.
(def- tape-valid ((tape (slice u8))) -> i64
  (let ((n i64 (call-leaf word tape 0)) (pos i64 8) (i i64 0))
    (while (< i n)
      (let ((op i64 (call-leaf word tape pos)))
        (if (and (!= op -1) (!= op 0) (!= op 1))
          (return 0)))
      (set! pos (+ (+ pos 16) (call-leaf word tape (+ pos 8))))
      (set! i (+ i 1)))
    (return 1)))

;; An absent optional, which tells the shim this input belongs to upstream.
(def- absent ((out (slice u8 mut))) -> i64
  (put-u64! out 0 0)
  (return 8))

;; diff_xIndex over the tape itself, counting codepoints as it goes. An empty list
;; stays with upstream, whose loop variable never gets bound there.
(def x_index ((tape (slice u8)) (loc i64) (out (slice u8 mut))) -> i64
  (if (or (= (call-leaf tape-valid tape) 0) (= (call-leaf word tape 0) 0))
    (return (call-leaf absent out)))
  (let* ((n i64 (call-leaf word tape 0)) (pos i64 8) (x i64 0)
         (c1 i64 0) (c2 i64 0) (l1 i64 0) (l2 i64 0) (lastop i64 0) (done i64 0))
    (while (and (< x n) (= done 0))
      (let* ((op i64 (call-leaf word tape pos)) (len i64 (call-leaf word tape (+ pos 8)))
             (cps i64 (call-leaf count-cps tape (+ pos 16) (+ (+ pos 16) len))))
        (set! lastop op)
        (if (!= op 1) (set! c1 (+ c1 cps)))
        (if (!= op -1) (set! c2 (+ c2 cps)))
        (if (> c1 loc)
          (set! done 1)
          (progn
            (set! l1 c1) (set! l2 c2)
            (set! pos (+ (+ pos 16) len))
            (set! x (+ x 1))))))
    (put-u64! out 0 1)
    ;; Upstream reads the record its loop stopped on in both cases, and a completed
    ;; loop stops on the last record, so a trailing deletion answers the same way.
    (if (= lastop -1)
      (put-u64! out 8 l2)
      (put-u64! out 8 (+ l2 (- loc l1))))
    (return 16)))

;; diff_levenshtein over the tape, in codepoints.
(def levenshtein ((tape (slice u8)) (out (slice u8 mut))) -> i64
  (if (= (call-leaf tape-valid tape) 0)
    (return (call-leaf absent out)))
  (let ((n i64 (call-leaf word tape 0)) (pos i64 8) (i i64 0)
        (lev i64 0) (ins i64 0) (del i64 0))
    (while (< i n)
      (let* ((op i64 (call-leaf word tape pos)) (len i64 (call-leaf word tape (+ pos 8)))
             (cps i64 (call-leaf count-cps tape (+ pos 16) (+ (+ pos 16) len))))
        (cond
          ((= op 1) (set! ins (+ ins cps)))
          ((= op -1) (set! del (+ del cps)))
          (t (progn
               (set! lev (+ lev (if (> ins del) ins del)))
               (set! ins 0) (set! del 0))))
        (set! pos (+ (+ pos 16) len)))
      (set! i (+ i 1)))
    (put-u64! out 0 1)
    (put-u64! out 8 (+ lev (if (> ins del) ins del)))
    (return 16)))

;; One side's text from the tape, as an optional string. The UTF-8 is already the
;; caller's, so this copies spans rather than decoding a thing.
(def- tape-text ((tape (slice u8)) (skip i64) (out (slice u8 mut))) -> i64
  (if (= (call-leaf tape-valid tape) 0)
    (return (call-leaf absent out)))
  (let ((n i64 (call-leaf word tape 0)) (pos i64 8) (i i64 0) (total i64 0))
    (while (< i n)
      (if (!= (call-leaf word tape pos) skip)
        (set! total (+ total (call-leaf word tape (+ pos 8)))))
      (set! pos (+ (+ pos 16) (call-leaf word tape (+ pos 8))))
      (set! i (+ i 1)))
    (if (> (+ total 16) (len out))
      (return (+ total 16)))
    (put-u64! out 0 1)
    (put-u64! out 8 total)
    (set! pos 8) (set! i 0)
    (let ((o i64 16))
      (while (< i n)
        (let ((len i64 (call-leaf word tape (+ pos 8))))
          (if (!= (call-leaf word tape pos) skip)
            (progn
              (slice-memcpy! out o tape (+ pos 16) len)
              (set! o (+ o len))))
          (set! pos (+ (+ pos 16) len)))
        (set! i (+ i 1)))
      (return o))))

;; diff_text1, which is every record that isn't an insertion.
(def text1 ((tape (slice u8)) (out (slice u8 mut))) -> i64
  (return (call-leaf tape-text tape 1 out)))

;; diff_text2, which is every record that isn't a deletion.
(def text2 ((tape (slice u8)) (out (slice u8 mut))) -> i64
  (return (call-leaf tape-text tape -1 out)))

;; Copies a constant span into out at o when writing, returning the new position.
(def- put-lit ((out (slice u8 mut)) (o i64) (lit (slice u8)) (writing i64)) -> i64
  (if (!= writing 0)
    (slice-memcpy! out o lit 0 (len lit)))
  (return (+ o (len lit))))

;; One diff_prettyHtml pass, either sizing the result or writing it. Escaping works on
;; ASCII bytes, which UTF-8 never uses inside a multi-byte codepoint.
(def- pretty-pass ((tape (slice u8)) (out (slice u8 mut)) (writing i64)) -> i64
  (let ((n i64 (call-leaf word tape 0)) (pos i64 8) (i i64 0) (o i64 0))
    (while (< i n)
      (let* ((op i64 (call-leaf word tape pos)) (len i64 (call-leaf word tape (+ pos 8))))
        (if (and (> len 0) (or (= op -1) (= op 0) (= op 1)))
          (progn
            (cond
              ((= op 1)
               (set! o (call-leaf put-lit out o (bytes "<ins style=\"background:#e6ffe6;\">") writing)))
              ((= op -1)
               (set! o (call-leaf put-lit out o (bytes "<del style=\"background:#ffe6e6;\">") writing)))
              (t (set! o (call-leaf put-lit out o (bytes "<span>") writing))))
            (let ((k i64 0))
              (while (< k len)
                (let ((c i64 (at tape (+ (+ pos 16) k))))
                  (cond
                    ((= c 38) (set! o (call-leaf put-lit out o (bytes "&amp;") writing)))
                    ((= c 60) (set! o (call-leaf put-lit out o (bytes "&lt;") writing)))
                    ((= c 62) (set! o (call-leaf put-lit out o (bytes "&gt;") writing)))
                    ((= c 10) (set! o (call-leaf put-lit out o (bytes "&para;<br>") writing)))
                    (t (progn
                         (if (!= writing 0) (put! out o c))
                         (set! o (+ o 1))))))
                (set! k (+ k 1))))
            (cond
              ((= op 1) (set! o (call-leaf put-lit out o (bytes "</ins>") writing)))
              ((= op -1) (set! o (call-leaf put-lit out o (bytes "</del>") writing)))
              (t (set! o (call-leaf put-lit out o (bytes "</span>") writing))))))
        (set! pos (+ (+ pos 16) len)))
      (set! i (+ i 1)))
    (return o)))

;; diff_prettyHtml, sizing first so the written pass never has to guess.
(def pretty_html ((tape (slice u8)) (out (slice u8 mut))) -> i64
  (let ((need i64 (call-leaf pretty-pass tape out 0)))
    (if (> need (len out))
      (return need))
    (return (call-leaf pretty-pass tape out 1))))

;; Upstream's Bitap score for e errors at x, in the same double arithmetic. A zero
;; distance dodges the division in the way upstream's conditional expression does.
(def- bitap-score ((e i64) (x i64) (loc i64) (plen i64) (dist f64)) -> f64
  (let* ((acc f64 (f64/ (i64->f64 e) (i64->f64 plen)))
         (prox i64 (if (>= loc x) (- loc x) (- x loc))))
    (if (= (f64-eq dist 0.0) 1)
      (return (if (!= prox 0) 1.0 acc)))
    (return (f64+ acc (f64/ (i64->f64 prox) dist)))))

;; Bit mask of one codepoint in the pattern, built where it's needed instead of
;; crossing as the dictionary public match_alphabet returns.
(def- char-mask ((s (slice u8 mut)) (cp i64) (plen i64)) -> i64
  (let ((b i64 (call-leaf gw s 1)) (m i64 0) (i i64 0))
    (while (< i plen)
      (if (= (call-leaf sym s b i) cp)
        (set! m (bit-or m (shl 1 (- (- plen i) 1)))))
      (set! i (+ i 1)))
    (return m)))

;; match_bitap for a pattern whose masks fit a native word, including the exact-search
;; speedups and the binary search that bounds each error level. The shim keeps longer
;; patterns, which need Python's arbitrary-precision integers, with upstream.
(def match_bitap ((text (slice u8)) (pattern (slice u8)) (loc i64)
                  (threshold f64) (dist f64) (out (slice u8 mut))) -> i64
  (let ((need i64 (call-leaf text-setup out text pattern 0 0)))
    (if (> need 0)
      (return need))
    (let* ((tlen i64 (call-leaf gw out 17)) (plen i64 (call-leaf gw out 18))
           (score-thr f64 threshold) (best i64 -1)
           (matchmask i64 (shl 1 (- plen 1))) (binmax i64 (+ plen tlen))
           (rd i64 (call-leaf gw out 9)) (last i64 (call-leaf gw out 10)) (d i64 0) (done i64 0))
      (let ((f i64 (call-leaf find-seq out 0 0 0 tlen 1 0 plen loc)))
        (if (>= f 0)
          (progn
            (set! score-thr (f64-min (call-leaf bitap-score 0 f loc plen dist) score-thr))
            (let ((g i64 (call-leaf rfind-seq out 0 0 0 tlen 1 0 plen (+ loc plen))))
              (if (>= g 0)
                (set! score-thr (f64-min (call-leaf bitap-score 0 g loc plen dist) score-thr)))))))
      (while (and (< d plen) (= done 0))
        (let ((binmin i64 0) (binmid i64 binmax))
          (while (< binmin binmid)
            (if (= (f64-le (call-leaf bitap-score d (+ loc binmid) loc plen dist) score-thr) 1)
              (set! binmin binmid)
              (set! binmax binmid))
            (set! binmid (+ (/ (- binmax binmin) 2) binmin)))
          (set! binmax binmid)
          (let* ((start i64 (if (> (+ (- loc binmid) 1) 1) (+ (- loc binmid) 1) 1))
                 (finish i64 (+ (if (< (+ loc binmid) tlen) (+ loc binmid) tlen) plen))
                 (i i64 0))
            (while (< i (+ finish 2))
              (put-u64! out (+ rd (* 8 i)) 0)
              (set! i (+ i 1)))
            (put-u64! out (+ rd (* 8 (+ finish 1))) (- (shl 1 d) 1))
            (let ((j i64 finish) (stop i64 0))
              (while (and (>= j start) (= stop 0))
                (let* ((cm i64 (if (<= tlen (- j 1)) 0
                                   (call-leaf char-mask out
                                              (call-leaf sym out (call-leaf gw out 0) (- j 1))
                                              plen)))
                       (v i64 (if (= d 0)
                                (bit-and (bit-or (shl (load-u64 out (+ rd (* 8 (+ j 1)))) 1) 1) cm)
                                (bit-or
                                  (bit-or (bit-and (bit-or (shl (load-u64 out (+ rd (* 8 (+ j 1)))) 1) 1) cm)
                                          (bit-or (shl (bit-or (load-u64 out (+ last (* 8 (+ j 1))))
                                                               (load-u64 out (+ last (* 8 j)))) 1) 1))
                                  (load-u64 out (+ last (* 8 (+ j 1))))))))
                  (put-u64! out (+ rd (* 8 j)) v)
                  (if (!= (bit-and v matchmask) 0)
                    (let ((score f64 (call-leaf bitap-score d (- j 1) loc plen dist)))
                      (if (= (f64-le score score-thr) 1)
                        (progn
                          (set! score-thr score)
                          (set! best (- j 1))
                          (if (> best loc)
                            (set! start (if (> (- (* 2 loc) best) 1) (- (* 2 loc) best) 1))
                            (set! stop 1)))))))
                (set! j (- j 1))))))
        (if (= (f64-gt (call-leaf bitap-score (+ d 1) loc loc plen dist) score-thr) 1)
          (set! done 1)
          (progn
            (let ((tmp i64 rd))
              (set! rd last) (set! last tmp))
            (set! d (+ d 1)))))
      (put-u64! out 0 best)
      (return 8))))

;; The collapsed engine's entry point, shared by diff_main and a direct diff_bisect.
;; Mode zero queues a main task, mode one queues the bisect alone, and the budget
;; fields carry the host's deadline in the form the pilot document describes.
(def- engine-run ((s (slice u8 mut)) (a (slice u8)) (b (slice u8)) (classes (slice u8))
                  (mode i64) (check i64) (half i64) (budget i64) (bmode i64)) -> i64
  (let ((need i64 (call-leaf text-setup s a b (len classes) 1)))
    (if (> need 0)
      (return need))
    (call-leaf take-classes s classes)
    (call-leaf sw s 24 budget)
    (call-leaf sw s 25 bmode)
    (call-leaf sw s 28 half)
    (call-leaf push-task s (if (= mode 0) 0 7) 0 0 0 (call-leaf gw s 17)
                0 (call-leaf gw s 18) check)
    (call-leaf run-engine s)
    (return (call-leaf encode-diffs s 0))))

;; diff_main in one crossing, line mode and semantic cleanup included.
(def diff_main_kernel ((a (slice u8)) (b (slice u8)) (classes (slice u8))
                       (check i64) (half i64) (budget i64) (bmode i64)
                       (out (slice u8 mut))) -> i64
  (return (call-leaf engine-run out a b classes 0 check half budget bmode)))

;; diff_bisect in one crossing, for callers who reach the Myers loop directly.
(def diff_bisect_kernel ((a (slice u8)) (b (slice u8)) (classes (slice u8))
                         (half i64) (budget i64) (bmode i64)
                         (out (slice u8 mut))) -> i64
  (return (call-leaf engine-run out a b classes 1 0 half budget bmode)))
