;;; examples/marked_pilot/marked_helpers.als -- Wave 0 and Wave 1 nodes from markedjs/marked.
;;; Typed Alien-S kernels behind the generated Node-API ABI. The bridge hands strings over as
;;; UTF-8, while the upstream code counts UTF-16 code units, so the index kernels convert
;;; between the two and the string kernels are only called after the pilot shim has ruled
;;; out lone surrogates (the UTF-8 crossing would turn one into U+FFFD).

;; Bytes in the UTF-8 sequence that starts with lead byte b.
(def- seq-bytes ((b i64)) -> i64
  (cond
    ((< b 128) (return 1))
    ((< b 224) (return 2))
    ((< b 240) (return 3))
    (t (return 4))))

;; UTF-16 code units in the UTF-8 sequence that starts with lead byte b.
(def- seq-units ((b i64)) -> i64
  (if (< b 240) (return 1))
  (return 2))

;; UTF-16 code units in src[0..hi), where hi lands on a sequence boundary.
(def- units-upto ((src (slice u8)) (hi i64)) -> i64
  (let ((i i64 0) (u i64 0))
    (while (< i hi)
      (let ((b i64 (at src i)))
        (set! u (+ u (call-leaf seq-units b)))
        (set! i (+ i (call-leaf seq-bytes b)))))
    (return u)))

;; Byte offset of UTF-16 code unit pos in src, clamped to the string ends.
;; A pos inside an astral character gives that character's first byte, which
;; is never ASCII, so ASCII comparisons see the same answer JavaScript would.
(def- byte-of-unit ((src (slice u8)) (pos i64)) -> i64
  (let* ((n i64 (len src)) (i i64 0) (u i64 0))
    (if (<= pos 0) (return 0))
    (while (< i n)
      (let* ((b i64 (at src i))
             (units i64 (call-leaf seq-units b)))
        (if (> (+ u units) pos) (return i))
        (set! u (+ u units))
        (set! i (+ i (call-leaf seq-bytes b)))
        (if (= u pos) (return i))))
    (return n)))

;; Writes byte b at out[o] when it fits and returns o + 1 either way, so a
;; too-small first buffer still reports the exact size the retry needs.
(def- emit ((out (slice u8 mut)) (o i64) (b i64)) -> i64
  (if (< o (len out)) (put! out o b))
  (return (+ o 1)))

;; Copies src[lo..hi) to out at o, returning the offset after the span.
(def- copy-span ((src (slice u8)) (lo i64) (hi i64) (out (slice u8 mut)) (o i64)) -> i64
  (let ((i i64 lo) (cap i64 (len out)))
    (while (< i hi)
      (if (< o cap) (put! out o (at src i)))
      (set! i (+ i 1))
      (set! o (+ o 1)))
    (return o)))

;; One when c is an ASCII digit, else zero.
(def- digit-p ((c i64)) -> i64
  (if (and (>= c 48) (<= c 57)) (return 1))
  (return 0))

;; One when c matches the JavaScript regex word class, else zero.
(def- word-p ((c i64)) -> i64
  (if (or (= (call-leaf digit-p c) 1)
          (and (>= c 65) (<= c 90))
          (and (>= c 97) (<= c 122))
          (= c 95))
    (return 1))
  (return 0))

;; Value of hex byte c, or -1 when c is not a hex digit.
(def- hex-val ((c i64)) -> i64
  (cond
    ((= (call-leaf digit-p c) 1) (return (- c 48)))
    ((and (>= c 65) (<= c 70)) (return (- c 55)))
    ((and (>= c 97) (<= c 102)) (return (- c 87)))
    (t (return -1))))

;; Matches a numeric character reference at src[i] under the upstream regex
;; limits (1-7 decimal digits or 1-6 hex digits, then a semicolon). Returns
;; the end offset and code packed as (end << 24) | code, or zero for no match.
(def- numeric-ref ((src (slice u8)) (i i64) (n i64)) -> i64
  (if (or (>= (+ i 2) n) (!= (at src i) 38) (!= (at src (+ i 1)) 35)) (return 0))
  (let ((j i64 (+ i 2)) (code i64 0) (digits i64 0))
    (if (or (= (at src j) 120) (= (at src j) 88))
      (progn
        (set! j (+ j 1))
        (while (and (< j n) (< digits 6) (>= (call-leaf hex-val (at src j)) 0))
          (set! code (+ (* code 16) (call-leaf hex-val (at src j))))
          (set! j (+ j 1))
          (set! digits (+ digits 1))))
      (while (and (< j n) (< digits 7) (= (call-leaf digit-p (at src j)) 1))
        (set! code (+ (* code 10) (- (at src j) 48)))
        (set! j (+ j 1))
        (set! digits (+ digits 1))))
    (if (or (= digits 0) (>= j n) (!= (at src j) 59)) (return 0))
    (return (bit-or (shl (+ j 1) 24) code))))

;; One when src[i] opens an entity reference the upstream patterns keep:
;; a numeric reference, or an ampersand, word characters, and a semicolon.
(def- entity-p ((src (slice u8)) (i i64) (n i64)) -> i64
  (if (!= (call-leaf numeric-ref src i n) 0) (return 1))
  (let ((j i64 (+ i 1)))
    (while (and (< j n) (= (call-leaf word-p (at src j)) 1))
      (set! j (+ j 1)))
    (if (and (> j (+ i 1)) (< j n) (= (at src j) 59)) (return 1))
    (return 0)))

;; Writes the five bytes of an escaped ampersand, returning the next offset.
(def- emit-amp ((out (slice u8 mut)) (o i64)) -> i64
  (set! o (call-leaf emit out o 38))
  (set! o (call-leaf emit out o 97))
  (set! o (call-leaf emit out o 109))
  (set! o (call-leaf emit out o 112))
  (return (call-leaf emit out o 59)))

;; Writes the HTML replacement for one of the escaped ASCII bytes.
(def- emit-escape ((out (slice u8 mut)) (o i64) (c i64)) -> i64
  (cond
    ((= c 38) (return (call-leaf emit-amp out o)))
    ((= c 60)
     (progn
       (set! o (call-leaf emit out o 38))
       (set! o (call-leaf emit out o 108))
       (set! o (call-leaf emit out o 116))
       (return (call-leaf emit out o 59))))
    ((= c 62)
     (progn
       (set! o (call-leaf emit out o 38))
       (set! o (call-leaf emit out o 103))
       (set! o (call-leaf emit out o 116))
       (return (call-leaf emit out o 59))))
    ((= c 34)
     (progn
       (set! o (call-leaf emit out o 38))
       (set! o (call-leaf emit out o 113))
       (set! o (call-leaf emit out o 117))
       (set! o (call-leaf emit out o 111))
       (set! o (call-leaf emit out o 116))
       (return (call-leaf emit out o 59))))
    (t
     (progn
       (set! o (call-leaf emit out o 38))
       (set! o (call-leaf emit out o 35))
       (set! o (call-leaf emit out o 51))
       (set! o (call-leaf emit out o 57))
       (return (call-leaf emit out o 59))))))

;; Writes code point cp as UTF-8, returning the next offset.
(def- emit-code-point ((out (slice u8 mut)) (o i64) (cp i64)) -> i64
  (cond
    ((< cp 128) (return (call-leaf emit out o cp)))
    ((< cp 2048)
     (progn
       (set! o (call-leaf emit out o (bit-or 192 (shr cp 6))))
       (return (call-leaf emit out o (bit-or 128 (bit-and cp 63))))))
    ((< cp 65536)
     (progn
       (set! o (call-leaf emit out o (bit-or 224 (shr cp 12))))
       (set! o (call-leaf emit out o (bit-or 128 (bit-and (shr cp 6) 63))))
       (return (call-leaf emit out o (bit-or 128 (bit-and cp 63))))))
    (t
     (progn
       (set! o (call-leaf emit out o (bit-or 240 (shr cp 18))))
       (set! o (call-leaf emit out o (bit-or 128 (bit-and (shr cp 12) 63))))
       (set! o (call-leaf emit out o (bit-or 128 (bit-and (shr cp 6) 63))))
       (return (call-leaf emit out o (bit-or 128 (bit-and cp 63))))))))

;; Wave 0 leaf, src/helpers.ts isAsciiAlphanumeric: an ASCII letter or digit.
(def- ascii-alnum-p ((code i64)) -> i64
  (if (or (and (>= code 48) (<= code 57))
          (and (>= code 65) (<= code 90))
          (and (>= code 97) (<= code 122)))
    (return 1))
  (return 0))

;; Generated-ABI entry for isAsciiAlphanumeric.
(def is_ascii_alphanumeric ((code i64)) -> i64
  (return (call-leaf ascii-alnum-p code)))

;; Wave 0 leaf, src/Tokenizer.ts canPairRuns, under CommonMark rules 9-10.
(def can_pair_runs ((open_length i64) (close_length i64)) -> i64
  (if (or (!= (mod (+ open_length close_length) 3) 0)
          (and (= (mod open_length 3) 0) (= (mod close_length 3) 0)))
    (return 1))
  (return 0))

;; Closing brackets in link[0..end) that no opening one before end accounts
;; for, counted over bytes because both brackets are ASCII at every call site.
(def- count-unmatched-bytes ((link (slice u8)) (end i64) (opening i64) (closing i64)) -> i64
  (let ((i i64 0) (unmatched i64 0))
    (while (< i end)
      (let ((c i64 (at link i)))
        (cond
          ((= c opening) (set! unmatched (- unmatched 1)))
          ((= c closing) (set! unmatched (+ unmatched 1)))))
      (set! i (+ i 1)))
    (return unmatched)))

;; Generated-ABI entry for the Wave 0 leaf countUnmatchedClosing, whose end
;; arrives as a UTF-16 code unit index.
(def count_unmatched_closing ((link (slice u8)) (end i64) (opening (slice u8))
                              (closing (slice u8))) -> i64
  (let* ((ob i64 (if (> (len opening) 0) (at opening 0) -1))
         (cb i64 (if (> (len closing) 0) (at closing 0) -2)))
    (return (call-leaf count-unmatched-bytes link (call-leaf byte-of-unit link end) ob cb))))

;; Wave 1 findAutolinkEnd, migrated whole. This is the seam collapse: the
;; JavaScript caller used to cross Node-API once per bracket count and once
;; per character of an entity tail, and those leaves are plain calls here.
(def find_autolink_end ((link (slice u8))) -> i64
  (let* ((end i64 (len link))
         (parens i64 0) (brackets i64 0) (have-parens i64 0) (have-brackets i64 0))
    (while (> end 0)
      (let ((c i64 (at link (- end 1))))
        (cond
          ((= c 41)
           (progn
             (if (= have-parens 0)
               (progn
                 (set! parens (call-leaf count-unmatched-bytes link end 40 41))
                 (set! have-parens 1)))
             (if (<= parens 0) (break))
             (set! parens (- parens 1))
             (set! end (- end 1))))
          ((= c 93)
           (progn
             (if (= have-brackets 0)
               (progn
                 (set! brackets (call-leaf count-unmatched-bytes link end 91 93))
                 (set! have-brackets 1)))
             (if (<= brackets 0) (break))
             (set! brackets (- brackets 1))
             (set! end (- end 1))))
          ((= c 59)
           (let ((start i64 (- end 2)))
             (while (and (>= start 0) (= (call-leaf ascii-alnum-p (at link start)) 1))
               (set! start (- start 1)))
             (set! end (if (and (>= start 0) (< start (- end 2)) (= (at link start) 38))
                         start
                         (- end 1)))))
          ((or (= c 63) (= c 33) (= c 46) (= c 44) (= c 58) (= c 42)
               (= c 95) (= c 39) (= c 34) (= c 126))
           (set! end (- end 1)))
          (t (break)))))
    (return (call-leaf units-upto link end))))

;; Wave 1 findClosingBracket: the UTF-16 index where nesting first goes
;; negative, -2 for an unclosed opener, and -1 when neither bracket appears.
(def find_closing_bracket ((src (slice u8)) (b (slice u8))) -> i64
  (let* ((n i64 (len src))
         (b0 i64 (if (> (len b) 0) (at b 0) -1))
         (b1 i64 (if (> (len b) 1) (at b 1) -2))
         (seen i64 0) (i i64 0))
    (while (< i n)
      (if (or (= (at src i) b0) (= (at src i) b1)) (set! seen 1))
      (set! i (+ i 1)))
    (if (= seen 0) (return -1))
    (let ((level i64 0) (unit i64 0))
      (set! i 0)
      (while (< i n)
        (let ((c i64 (at src i)))
          (cond
            ((= c 92)
             (progn
               (set! i (+ i 1))
               (set! unit (+ unit 1))
               (if (< i n)
                 (let ((d i64 (at src i)))
                   (set! unit (+ unit (call-leaf seq-units d)))
                   (set! i (+ i (call-leaf seq-bytes d)))))))
            ((= c b0)
             (progn
               (set! level (+ level 1))
               (set! unit (+ unit 1))
               (set! i (+ i 1))))
            ((= c b1)
             (progn
               (set! level (- level 1))
               (if (< level 0) (return unit))
               (set! unit (+ unit 1))
               (set! i (+ i 1))))
            (t
             (progn
               (set! unit (+ unit (call-leaf seq-units c)))
               (set! i (+ i (call-leaf seq-bytes c))))))))
      (if (> level 0) (return -2))
      (return -1))))

;; Wave 1 backtickRunLength: backticks starting at UTF-16 code unit pos.
(def backtick_run_length ((src (slice u8)) (pos i64)) -> i64
  (if (< pos 0) (return 0))
  (let* ((n i64 (len src))
         (i i64 (call-leaf byte-of-unit src pos))
         (run i64 0))
    (while (and (< i n) (= (at src i) 96))
      (set! i (+ i 1))
      (set! run (+ run 1)))
    (return run)))

;; Wave 0 expandTabs, counting one column per code point as the upstream
;; for-of loop does, with tabs taken to the next multiple of four.
(def expand_tabs ((line (slice u8)) (indent i64) (out (slice u8 mut))) -> i64
  (let* ((n i64 (len line)) (i i64 0) (o i64 0) (col i64 indent))
    (while (< i n)
      (let ((c i64 (at line i)))
        (if (= c 9)
          (let* ((added i64 (- 4 (mod col 4))) (k i64 0))
            (while (< k added)
              (set! o (call-leaf emit out o 32))
              (set! k (+ k 1)))
            (set! col (+ col added))
            (set! i (+ i 1)))
          (let ((w i64 (call-leaf seq-bytes c)))
            (set! o (call-leaf copy-span line i (+ i w) out o))
            (set! col (+ col 1))
            (set! i (+ i w))))))
    (return o)))

;; Wave 1 rtrim for the single ASCII character every call site passes.
(def rtrim_ascii ((src (slice u8)) (c (slice u8)) (out (slice u8 mut))) -> i64
  (let* ((end i64 (len src))
         (cb i64 (if (= (len c) 1) (at c 0) -1)))
    (while (and (> end 0) (= (at src (- end 1)) cb))
      (set! end (- end 1)))
    (return (call-leaf copy-span src 0 end out 0))))

;; End of src with trailing spaces, tabs, and newlines removed, and only
;; those three, because other Unicode whitespace counts as content.
(def- trimmed-end ((src (slice u8))) -> i64
  (let ((end i64 (len src)))
    (while (> end 0)
      (let ((c i64 (at src (- end 1))))
        (if (and (!= c 32) (!= c 9) (!= c 10)) (return end)))
      (set! end (- end 1)))
    (return end)))

;; Wave 1 trimTrailingSpaceTabNewline.
(def trim_trailing_space_tab_newline ((src (slice u8)) (out (slice u8 mut))) -> i64
  (return (call-leaf copy-span src 0 (call-leaf trimmed-end src) out 0)))

;; First newline in src at or after lo, or -1 when there is none.
(def- find-newline ((src (slice u8)) (lo i64)) -> i64
  (let* ((n i64 (len src)) (i i64 lo))
    (while (< i n)
      (if (= (at src i) 10) (return i))
      (set! i (+ i 1)))
    (return -1)))

;; Wave 1 trimTrailingBlankLines, which keeps one trailing blank line.
(def trim_trailing_blank_lines ((src (slice u8)) (out (slice u8 mut))) -> i64
  (let* ((n i64 (len src))
         (end i64 (call-leaf trimmed-end src))
         (first i64 (call-leaf find-newline src end)))
    (cond
      ((= first -1) (return (call-leaf copy-span src 0 n out 0)))
      ((= end 0) (return 0))
      ((= (call-leaf find-newline src (+ first 1)) -1)
       (return (call-leaf copy-span src 0 n out 0)))
      (t (return (call-leaf copy-span src 0 first out 0))))))

;; Wave 1 dedentColumns: a tab straddling the boundary leaves its remaining
;; width as spaces, and tabs past the indent stay literal.
(def dedent_columns ((line (slice u8)) (indent i64) (out (slice u8 mut))) -> i64
  (let* ((n i64 (len line)) (col i64 0) (i i64 0))
    (while (and (< i n) (or (= (at line i) 32) (= (at line i) 9)))
      (let ((width i64 (if (= (at line i) 9) (- 4 (mod col 4)) 1)))
        (if (> (+ col width) indent)
          (if (< col indent)
            (let ((o i64 0) (k i64 0) (spaces i64 (- (+ col width) indent)))
              (while (< k spaces)
                (set! o (call-leaf emit out o 32))
                (set! k (+ k 1)))
              (return (call-leaf copy-span line (+ i 1) n out o)))
            (return (call-leaf copy-span line i n out 0))))
        (set! col (+ col width))
        (set! i (+ i 1))))
    (return (call-leaf copy-span line i n out 0))))

;; Wave 1 firstLine from src/Tokenizer.ts.
(def first_line ((src (slice u8)) (out (slice u8 mut))) -> i64
  (let ((end i64 (call-leaf find-newline src 0)))
    (if (< end 0) (return (call-leaf copy-span src 0 (len src) out 0)))
    (return (call-leaf copy-span src 0 end out 0))))

;; Wave 1 escapeHtmlEntities. With encode off, an ampersand that already
;; opens an entity reference is left alone.
(def escape_html_entities ((html (slice u8)) (encode i64) (out (slice u8 mut))) -> i64
  (let* ((n i64 (len html)) (i i64 0) (o i64 0))
    (while (< i n)
      (let ((c i64 (at html i)))
        (if (or (= c 60) (= c 62) (= c 34) (= c 39)
                (and (= c 38) (or (!= encode 0) (= (call-leaf entity-p html i n) 0))))
          (set! o (call-leaf emit-escape out o c))
          (set! o (call-leaf emit out o c))))
      (set! i (+ i 1)))
    (return o)))

;; Wave 1 decodeNumericCharacterReferences. Text with no numeric reference
;; comes back untouched, and a bare ampersand beside one gets escaped so a
;; decoded character cannot join its neighbours into a new reference.
(def decode_numeric_character_references ((text (slice u8)) (out (slice u8 mut))) -> i64
  (let* ((n i64 (len text)) (i i64 0) (o i64 0) (any i64 0))
    (while (< i n)
      (if (!= (call-leaf numeric-ref text i n) 0) (set! any 1))
      (set! i (+ i 1)))
    (if (= any 0) (return (call-leaf copy-span text 0 n out 0)))
    (set! i 0)
    (while (< i n)
      (let* ((c i64 (at text i))
             (packed i64 (if (= c 38) (call-leaf numeric-ref text i n) 0)))
        (cond
          ((!= packed 0)
           (let ((code i64 (bit-and packed 16777215)))
             (cond
               ((or (= code 0) (> code 1114111) (and (>= code 55296) (<= code 57343)))
                (set! o (call-leaf emit-code-point out o 65533)))
               ((= code 38) (set! o (call-leaf emit-amp out o)))
               (t (set! o (call-leaf emit-code-point out o code))))
             (set! i (shr packed 24))))
          ((and (= c 38) (= (call-leaf entity-p text i n) 0))
           (progn
             (set! o (call-leaf emit-amp out o))
             (set! i (+ i 1))))
          (t
           (progn
             (set! o (call-leaf emit out o c))
             (set! i (+ i 1)))))))
    (return o)))
