;;; examples/marked_pilot/marked_helpers.als -- Migrated nodes from markedjs/marked.
;;; Typed Alien-S kernels behind the generated Node-API ABI. The bridge hands strings over as
;;; UTF-8, while the upstream code counts UTF-16 code units, so the index kernels convert
;;; between the two. Lone surrogates never reach a kernel: the bridge refuses them and the
;;; pilot shim falls back to the untouched upstream body.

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
(def- expand-tabs-span ((line (slice u8)) (lo i64) (n i64) (indent i64)
                        (out (slice u8 mut)) (o0 i64)) -> i64
  (let* ((i i64 lo) (o i64 o0) (col i64 indent))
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

;; Generated-ABI entry for expandTabs.
(def expand_tabs ((line (slice u8)) (indent i64) (out (slice u8 mut))) -> i64
  (return (call-leaf expand-tabs-span line 0 (len line) indent out 0)))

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
(def- escape-span ((html (slice u8)) (lo i64) (n i64) (encode i64)
                   (out (slice u8 mut)) (o0 i64)) -> i64
  (let* ((i i64 lo) (o i64 o0))
    (while (< i n)
      (let ((c i64 (at html i)))
        (if (or (= c 60) (= c 62) (= c 34) (= c 39)
                (and (= c 38) (or (!= encode 0) (= (call-leaf entity-p html i n) 0))))
          (set! o (call-leaf emit-escape out o c))
          (set! o (call-leaf emit out o c))))
      (set! i (+ i 1)))
    (return o)))

;; Generated-ABI entry for escapeHtmlEntities.
(def escape_html_entities ((html (slice u8)) (encode i64) (out (slice u8 mut))) -> i64
  (return (call-leaf escape-span html 0 (len html) encode out 0)))

;; Wave 1 decodeNumericCharacterReferences. Text with no numeric reference
;; comes back untouched, and a bare ampersand beside one gets escaped so a
;; decoded character cannot join its neighbours into a new reference.
(def- decode-span ((text (slice u8)) (lo i64) (n i64)
                   (out (slice u8 mut)) (o0 i64)) -> i64
  (let* ((i i64 lo) (o i64 o0) (any i64 0))
    (while (< i n)
      (if (!= (call-leaf numeric-ref text i n) 0) (set! any 1))
      (set! i (+ i 1)))
    (if (= any 0) (return (call-leaf copy-span text lo n out o)))
    (set! i lo)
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

;; Generated-ABI entry for decodeNumericCharacterReferences.
(def decode_numeric_character_references ((text (slice u8)) (out (slice u8 mut))) -> i64
  (return (call-leaf decode-span text 0 (len text) out 0)))

;; Little-endian i64 at tape[off..off+8), as the data tape writes it.
(def- word ((tape (slice u8)) (off i64)) -> i64
  (let ((v i64 0) (i i64 0))
    (while (< i 8)
      (set! v (bit-or v (shl (at tape (+ off i)) (* i 8))))
      (set! i (+ i 1)))
    (return v)))

;; Writes v as a tape word at out[o] when it fits, returning o + 8 either
;; way so a short first buffer still reports the size the retry needs.
(def- put-word ((out (slice u8 mut)) (o i64) (v i64)) -> i64
  (if (<= (+ o 8) (len out)) (put-u64! out o v))
  (return (+ o 8)))

;; An absent optional: one zero tag word.
(def- absent ((out (slice u8 mut))) -> i64
  (return (call-leaf put-word out 0 0)))

;; A string field holding src[lo..hi), returning the offset after it.
(def- put-str-span ((out (slice u8 mut)) (o i64) (src (slice u8)) (lo i64) (hi i64)) -> i64
  (set! o (call-leaf put-word out o (- hi lo)))
  (return (call-leaf copy-span src lo hi out o)))

;; Position of group idx in a match tape, or -1 when there is no such group.
(def- group-at ((tape (slice u8)) (idx i64)) -> i64
  (if (= (call-leaf word tape 0) 0) (return -1))
  (if (or (< idx 0) (>= idx (call-leaf word tape 24))) (return -1))
  (let ((pos i64 32) (i i64 0))
    (while (< i idx)
      (let* ((name-e i64 (+ (+ pos 24) (call-leaf word tape (+ pos 16))))
             (tlen i64 (call-leaf word tape name-e)))
        (set! pos (+ (+ name-e 8) (if (< tlen 0) 0 tlen)))
        (set! i (+ i 1))))
    (return pos)))

;; Byte length of group idx's text, or -1 when it did not participate.
(def- group-len ((tape (slice u8)) (idx i64)) -> i64
  (let ((pos i64 (call-leaf group-at tape idx)))
    (if (< pos 0) (return -1))
    (return (call-leaf word tape (+ (+ pos 24) (call-leaf word tape (+ pos 16)))))))

;; Offset of group idx's text in the tape, for a group that participated.
(def- group-text ((tape (slice u8)) (idx i64)) -> i64
  (let ((pos i64 (call-leaf group-at tape idx)))
    (return (+ (+ pos 32) (call-leaf word tape (+ pos 16))))))

;; Group idx as a string field, returning the offset after it.
(def- put-group ((out (slice u8 mut)) (o i64) (tape (slice u8)) (idx i64)) -> i64
  (let* ((lo i64 (call-leaf group-text tape idx))
         (n i64 (call-leaf group-len tape idx)))
    (return (call-leaf put-str-span out o tape lo (+ lo n)))))

;; firstLine over a substring range. Nothing comes back when the range is a
;; window with no newline in it, which is how the shim knows to widen it; a
;; complete range with no newline is the line itself.
(def first_line_range ((src (slice u8)) (base i64) (hlen i64) (complete i64)
                       (out (slice u8 mut))) -> i64
  (let ((end i64 (call-leaf find-newline src 0)))
    (if (and (< end 0) (= complete 0)) (return (call-leaf absent out)))
    (let* ((hi i64 (if (< end 0) (len src) end))
           (o i64 (call-leaf put-word out 0 1)))
      (return (call-leaf put-str-span out o src 0 hi)))))

;; backtickRunLength over a range starting at the run. Minus one means the
;; run filled a window that may have cut it short, so the shim widens it.
(def backtick_run_range ((src (slice u8)) (base i64) (hlen i64) (complete i64)) -> i64
  (let* ((n i64 (len src)) (run i64 0))
    (while (and (< run n) (= (at src run) 96))
      (set! run (+ run 1)))
    (if (and (= run n) (> n 0) (= complete 0)) (return -1))
    (return run)))

;; findCodeCloser over a range: the UTF-16 index of the first run of exactly
;; length backticks, or -1. A run touching the end of a window is ignored,
;; because the window may have cut it to a length it does not really have.
(def find_code_closer_range ((src (slice u8)) (base i64) (hlen i64) (length i64)
                             (complete i64)) -> i64
  (let* ((n i64 (len src)) (i i64 0) (unit i64 0))
    (while (< i n)
      (let ((c i64 (at src i)))
        (if (= c 96)
          (let ((run i64 0))
            (while (and (< (+ i run) n) (= (at src (+ i run)) 96))
              (set! run (+ run 1)))
            (if (and (= run length)
                     (or (!= complete 0) (< (+ i run) n)))
              (return (+ base unit)))
            (set! i (+ i run))
            (set! unit (+ unit run)))
          (progn
            (set! unit (+ unit (call-leaf seq-units c)))
            (set! i (+ i (call-leaf seq-bytes c)))))))
    (return -1)))

;; countUnmatchedClosing over the range link[0..end) itself, so the tail
;; past end never crosses. Both brackets are single ASCII bytes here.
(def count_unmatched_range ((link (slice u8)) (base i64) (hlen i64)
                            (opening (slice u8)) (closing (slice u8))) -> i64
  (return (call-leaf count-unmatched-bytes link (len link) (at opening 0) (at closing 0))))

;; An optional boolean, present exactly when present is nonzero.
(def- maybe-bool ((out (slice u8 mut)) (present i64) (v i64)) -> i64
  (if (= present 0) (return (call-leaf absent out)))
  (let ((o i64 (call-leaf put-word out 0 1)))
    (return (call-leaf put-word out o (if (= v 0) 0 1)))))

;; closesFence from the match the host ran: nothing when the rule found no
;; closing fence, which the shim turns back into the upstream undefined.
(def closes_fence ((tape (slice u8)) (fence (slice u8)) (out (slice u8 mut))) -> i64
  (let ((n i64 (call-leaf group-len tape 1)))
    (if (< n 0) (return (call-leaf absent out)))
    (let* ((lo i64 (call-leaf group-text tape 1))
           (pos i64 (call-leaf group-at tape 1))
           ;; Lengths compare in UTF-16 units, and the span carries them.
           (units i64 (- (call-leaf word tape (+ pos 8)) (call-leaf word tape pos))))
      (return (call-leaf maybe-bool out 1
                (if (and (> (len fence) 0) (> n 0)
                         (= (at tape lo) (at fence 0))
                         (>= units (call-leaf units-upto fence (len fence))))
                  1 0))))))

;; isListText from one host match. The lazy flag keeps its three states,
;; because upstream returns undefined for a pipe it was not asked about.
(def is_list_text ((tape (slice u8)) (lazy (slice u8)) (out (slice u8 mut))) -> i64
  (if (< (call-leaf group-len tape 0) 0) (return (call-leaf maybe-bool out 1 1)))
  (if (= (call-leaf word lazy 0) 0) (return (call-leaf absent out)))
  (let* ((n i64 (call-leaf group-len tape 0))
         (lo i64 (call-leaf group-text tape 0)))
    (return (call-leaf maybe-bool out 1
              (if (and (!= (call-leaf word lazy 8) 0) (= n 1) (= (at tape lo) 124)) 1 0)))))

;; isOrderedText from the two rules the host ran, in upstream order.
(def is_ordered_text ((a (slice u8)) (b (slice u8))) -> i64
  (if (and (!= (call-leaf word a 0) 0) (= (call-leaf word b 0) 0)) (return 1))
  (return 0))

;; expandIndent: the host rule found the leading whitespace (or did not),
;; and the tabs in that span expand here instead of crossing again.
(def expand_indent ((tape (slice u8)) (line (slice u8)) (column i64)
                    (out (slice u8 mut))) -> i64
  (let ((pos i64 (call-leaf group-at tape 0)))
    (if (< pos 0) (return (call-leaf copy-span line 0 (len line) out 0)))
    (let* ((lo i64 (call-leaf byte-of-unit line (call-leaf word tape pos)))
           (hi i64 (call-leaf byte-of-unit line (call-leaf word tape (+ pos 8))))
           (o i64 (call-leaf copy-span line 0 lo out 0)))
      (set! o (call-leaf expand-tabs-span line lo hi column out o))
      (return (call-leaf copy-span line hi (len line) out o)))))

;; The literal "space" at out[o..), returning the offset after it.
(def- lit-space ((out (slice u8 mut)) (o i64)) -> i64
  (set! o (call-leaf emit out o 115))
  (set! o (call-leaf emit out o 112))
  (set! o (call-leaf emit out o 97))
  (set! o (call-leaf emit out o 99))
  (return (call-leaf emit out o 101)))

;; The literal "hr" at out[o..), returning the offset after it.
(def- lit-hr ((out (slice u8 mut)) (o i64)) -> i64
  (set! o (call-leaf emit out o 104))
  (return (call-leaf emit out o 114)))

;; The literal "br" at out[o..), returning the offset after it.
(def- lit-br ((out (slice u8 mut)) (o i64)) -> i64
  (set! o (call-leaf emit out o 98))
  (return (call-leaf emit out o 114)))

;; The literal "escape" at out[o..), returning the offset after it.
(def- lit-escape ((out (slice u8 mut)) (o i64)) -> i64
  (set! o (call-leaf emit out o 101))
  (set! o (call-leaf emit out o 115))
  (set! o (call-leaf emit out o 99))
  (set! o (call-leaf emit out o 97))
  (set! o (call-leaf emit out o 112))
  (return (call-leaf emit out o 101)))

;; The literal "text" at out[o..), returning the offset after it.
(def- lit-text ((out (slice u8 mut)) (o i64)) -> i64
  (set! o (call-leaf emit out o 116))
  (set! o (call-leaf emit out o 101))
  (set! o (call-leaf emit out o 120))
  (return (call-leaf emit out o 116)))

;; The literal "codespan" at out[o..), returning the offset after it.
(def- lit-codespan ((out (slice u8 mut)) (o i64)) -> i64
  (set! o (call-leaf emit out o 99))
  (set! o (call-leaf emit out o 111))
  (set! o (call-leaf emit out o 100))
  (set! o (call-leaf emit out o 101))
  (set! o (call-leaf emit out o 115))
  (set! o (call-leaf emit out o 112))
  (set! o (call-leaf emit out o 97))
  (return (call-leaf emit out o 110)))

;; The literal "<code>" at out[o..), returning the offset after it.
(def- lit-code-open ((out (slice u8 mut)) (o i64)) -> i64
  (set! o (call-leaf emit out o 60))
  (set! o (call-leaf emit out o 99))
  (set! o (call-leaf emit out o 111))
  (set! o (call-leaf emit out o 100))
  (set! o (call-leaf emit out o 101))
  (return (call-leaf emit out o 62)))

;; The literal "</code>" at out[o..), returning the offset after it.
(def- lit-code-close ((out (slice u8 mut)) (o i64)) -> i64
  (set! o (call-leaf emit out o 60))
  (set! o (call-leaf emit out o 47))
  (set! o (call-leaf emit out o 99))
  (set! o (call-leaf emit out o 111))
  (set! o (call-leaf emit out o 100))
  (set! o (call-leaf emit out o 101))
  (return (call-leaf emit out o 62)))

;; The literal "<tr>\n" at out[o..), returning the offset after it.
(def- lit-tr-open ((out (slice u8 mut)) (o i64)) -> i64
  (set! o (call-leaf emit out o 60))
  (set! o (call-leaf emit out o 116))
  (set! o (call-leaf emit out o 114))
  (set! o (call-leaf emit out o 62))
  (return (call-leaf emit out o 10)))

;; The literal "</tr>\n" at out[o..), returning the offset after it.
(def- lit-tr-close ((out (slice u8 mut)) (o i64)) -> i64
  (set! o (call-leaf emit out o 60))
  (set! o (call-leaf emit out o 47))
  (set! o (call-leaf emit out o 116))
  (set! o (call-leaf emit out o 114))
  (set! o (call-leaf emit out o 62))
  (return (call-leaf emit out o 10)))

;; The literal "<input " at out[o..), returning the offset after it.
(def- lit-input-open ((out (slice u8 mut)) (o i64)) -> i64
  (set! o (call-leaf emit out o 60))
  (set! o (call-leaf emit out o 105))
  (set! o (call-leaf emit out o 110))
  (set! o (call-leaf emit out o 112))
  (set! o (call-leaf emit out o 117))
  (set! o (call-leaf emit out o 116))
  (return (call-leaf emit out o 32)))

;; The literal "checked="" " at out[o..), returning the offset after it.
(def- lit-checked-attr ((out (slice u8 mut)) (o i64)) -> i64
  (set! o (call-leaf emit out o 99))
  (set! o (call-leaf emit out o 104))
  (set! o (call-leaf emit out o 101))
  (set! o (call-leaf emit out o 99))
  (set! o (call-leaf emit out o 107))
  (set! o (call-leaf emit out o 101))
  (set! o (call-leaf emit out o 100))
  (set! o (call-leaf emit out o 61))
  (set! o (call-leaf emit out o 34))
  (set! o (call-leaf emit out o 34))
  (return (call-leaf emit out o 32)))

;; The literal "disabled="" type="checkbox"> " at out[o..), returning the offset after it.
(def- lit-input-close ((out (slice u8 mut)) (o i64)) -> i64
  (set! o (call-leaf emit out o 100))
  (set! o (call-leaf emit out o 105))
  (set! o (call-leaf emit out o 115))
  (set! o (call-leaf emit out o 97))
  (set! o (call-leaf emit out o 98))
  (set! o (call-leaf emit out o 108))
  (set! o (call-leaf emit out o 101))
  (set! o (call-leaf emit out o 100))
  (set! o (call-leaf emit out o 61))
  (set! o (call-leaf emit out o 34))
  (set! o (call-leaf emit out o 34))
  (set! o (call-leaf emit out o 32))
  (set! o (call-leaf emit out o 116))
  (set! o (call-leaf emit out o 121))
  (set! o (call-leaf emit out o 112))
  (set! o (call-leaf emit out o 101))
  (set! o (call-leaf emit out o 61))
  (set! o (call-leaf emit out o 34))
  (set! o (call-leaf emit out o 99))
  (set! o (call-leaf emit out o 104))
  (set! o (call-leaf emit out o 101))
  (set! o (call-leaf emit out o 99))
  (set! o (call-leaf emit out o 107))
  (set! o (call-leaf emit out o 98))
  (set! o (call-leaf emit out o 111))
  (set! o (call-leaf emit out o 120))
  (set! o (call-leaf emit out o 34))
  (set! o (call-leaf emit out o 62))
  (return (call-leaf emit out o 32)))

;; A token's type field, written by the literal the kind names.
(def- put-type ((out (slice u8 mut)) (o i64) (kind i64)) -> i64
  (cond
    ((= kind 0) (return (call-leaf lit-space out (call-leaf put-word out o 5))))
    ((= kind 1) (return (call-leaf lit-hr out (call-leaf put-word out o 2))))
    ((= kind 2) (return (call-leaf lit-br out (call-leaf put-word out o 2))))
    ((= kind 3) (return (call-leaf lit-escape out (call-leaf put-word out o 6))))
    ((= kind 4) (return (call-leaf lit-text out (call-leaf put-word out o 4))))
    (t (return (call-leaf lit-codespan out (call-leaf put-word out o 8))))))

;; A present token holding only its type and raw text. Trimming drops the
;; trailing newlines the hr tokenizer removes; the others keep the match.
(def- raw-token ((tape (slice u8)) (kind i64) (trim i64) (out (slice u8 mut))) -> i64
  (let ((n i64 (call-leaf group-len tape 0)))
    (if (< n 0) (return (call-leaf absent out)))
    (let* ((lo i64 (call-leaf group-text tape 0))
           (hi i64 (+ lo n)))
      (if (!= trim 0)
        (while (and (> hi lo) (= (at tape (- hi 1)) 10))
          (set! hi (- hi 1))))
      (let ((o i64 (call-leaf put-type out (call-leaf put-word out 0 1) kind)))
        (return (call-leaf put-str-span out o tape lo hi))))))

;; _Tokenizer.space, which also refuses an empty match.
(def space_token ((tape (slice u8)) (out (slice u8 mut))) -> i64
  (if (<= (call-leaf group-len tape 0) 0) (return (call-leaf absent out)))
  (return (call-leaf raw-token tape 0 0 out)))

;; _Tokenizer.hr, with the trailing newlines trimmed in the kernel.
(def hr_token ((tape (slice u8)) (out (slice u8 mut))) -> i64
  (return (call-leaf raw-token tape 1 1 out)))

;; _Tokenizer.br from the match the host ran.
(def br_token ((tape (slice u8)) (out (slice u8 mut))) -> i64
  (return (call-leaf raw-token tape 2 0 out)))

;; _Tokenizer.escape. A replaced rule may leave group 1 out, so the text
;; stays optional and the shim turns the null back into undefined.
(def escape_token ((tape (slice u8)) (out (slice u8 mut))) -> i64
  (if (< (call-leaf group-len tape 0) 0) (return (call-leaf absent out)))
  (let ((o i64 (call-leaf put-type out (call-leaf put-word out 0 1) 3)))
    (set! o (call-leaf put-group out o tape 0))
    (if (< (call-leaf group-len tape 1) 0) (return (call-leaf put-word out o 0)))
    (set! o (call-leaf put-word out o 1))
    (return (call-leaf put-group out o tape 1))))

;; tokenizeText, with numeric references decoded in the same crossing that
;; builds the token. Raw HTML keeps whatever it was written with.
(def text_token ((tape (slice u8)) (escaped i64) (out (slice u8 mut))) -> i64
  (let ((n i64 (call-leaf group-len tape 0)))
    (if (< n 0) (return (call-leaf absent out)))
    (let* ((lo i64 (call-leaf group-text tape 0))
           (o i64 (call-leaf put-type out (call-leaf put-word out 0 1) 4)))
      (set! o (call-leaf put-str-span out o tape lo (+ lo n)))
      (if (!= escaped 0)
        (set! o (call-leaf put-str-span out o tape lo (+ lo n)))
        (let ((dlen i64 (- (call-leaf decode-span tape lo (+ lo n) out (len out)) (len out))))
          (set! o (call-leaf put-word out o dlen))
          (set! o (call-leaf decode-span tape lo (+ lo n) out o))))
      (return (call-leaf put-word out o (if (= escaped 0) 0 1))))))

;; _Tokenizer.codespan text: newlines become spaces, and one space comes
;; off each end when the span has content and spaces on both ends.
(def codespan_token ((tape (slice u8)) (out (slice u8 mut))) -> i64
  (let ((n i64 (call-leaf group-len tape 2)))
    (if (< n 0) (return (call-leaf absent out)))
    (let* ((lo i64 (call-leaf group-text tape 2))
           (hi i64 (+ lo n))
           (i i64 lo) (content i64 0))
      (while (< i hi)
        (let ((c i64 (at tape i)))
          (if (and (!= c 32) (!= c 10)) (set! content 1)))
        (set! i (+ i 1)))
      (if (and (!= content 0) (> n 0)
               (or (= (at tape lo) 32) (= (at tape lo) 10))
               (or (= (at tape (- hi 1)) 32) (= (at tape (- hi 1)) 10)))
        (progn (set! lo (+ lo 1)) (set! hi (- hi 1))))
      (let ((o i64 (call-leaf put-type out (call-leaf put-word out 0 1) 5)))
        (set! o (call-leaf put-group out o tape 0))
        (set! o (call-leaf put-word out o (- hi lo)))
        (set! i lo)
        (while (< i hi)
          (set! o (call-leaf emit out o (if (= (at tape i) 10) 32 (at tape i))))
          (set! i (+ i 1)))
        (return o)))))

;; _Renderer.codespan over a flat token record, escaping in the same
;; crossing instead of crossing again for escapeHtmlEntities.
(def render_codespan ((tape (slice u8)) (out (slice u8 mut))) -> i64
  (let* ((n i64 (call-leaf word tape 0))
         (o i64 (call-leaf lit-code-open out 0)))
    (set! o (call-leaf escape-span tape 8 (+ 8 n) 1 out o))
    (return (call-leaf lit-code-close out o))))

;; _Renderer.checkbox over a flat token record.
(def render_checkbox ((tape (slice u8)) (out (slice u8 mut))) -> i64
  (let ((o i64 (call-leaf lit-input-open out 0)))
    (if (!= (call-leaf word tape 0) 0) (set! o (call-leaf lit-checked-attr out o)))
    (return (call-leaf lit-input-close out o))))

;; _Renderer.tablerow over a flat record holding the rendered cells.
(def render_tablerow ((tape (slice u8)) (out (slice u8 mut))) -> i64
  (let* ((n i64 (call-leaf word tape 0))
         (o i64 (call-leaf lit-tr-open out 0)))
    (set! o (call-leaf copy-span tape 8 (+ 8 n) out o))
    (return (call-leaf lit-tr-close out o))))

;; One when src holds a backslash directly before a pipe, which is when
;; splitCells has to care about escapes at all.
(def- escaped-pipe-p ((src (slice u8))) -> i64
  (let* ((n i64 (len src)) (i i64 1))
    (while (< i n)
      (if (and (= (at src i) 124) (= (at src (- i 1)) 92)) (return 1))
      (set! i (+ i 1)))
    (return 0)))

;; End of the raw cell starting at lo. An odd run of backslashes escapes a
;; pipe when escapes count; otherwise every pipe separates cells.
(def- cell-end ((src (slice u8)) (lo i64) (check i64)) -> i64
  (let* ((n i64 (len src)) (i i64 lo))
    (while (< i n)
      (if (= (at src i) 124)
        (if (= check 0)
          (return i)
          (let ((j i64 i))
            (while (and (> j lo) (= (at src (- j 1)) 92))
              (set! j (- j 1)))
            (if (= (mod (- i j) 2) 0) (return i)))))
      (set! i (+ i 1)))
    (return n)))

;; One when src[lo..hi) holds table content: anything past space, tab, and
;; line endings, so other Unicode whitespace stays content.
(def- cell-content-p ((src (slice u8)) (lo i64) (hi i64)) -> i64
  (let ((i i64 lo))
    (while (< i hi)
      (let ((c i64 (at src i)))
        (if (and (!= c 32) (!= c 9) (!= c 13) (!= c 10)) (return 1)))
      (set! i (+ i 1)))
    (return 0)))

;; Trimmed span of a cell packed as (lo << 32) | hi, or an empty span when
;; the cell holds no content.
(def- cell-span ((src (slice u8)) (lo i64) (hi i64)) -> i64
  (let ((a i64 lo) (b i64 hi))
    (while (and (< a b) (= (call-leaf cell-content-p src a (+ a 1)) 0))
      (set! a (+ a 1)))
    (if (>= a b) (return (bit-or (shl lo 32) lo)))
    (while (= (call-leaf cell-content-p src (- b 1) b) 0)
      (set! b (- b 1)))
    (return (bit-or (shl a 32) b))))

;; One trimmed cell at out[o..), with escaped pipes unescaped when the row
;; had any. Measuring passes an offset at the buffer end, so nothing writes.
(def- cell-emit ((src (slice u8)) (lo i64) (hi i64) (check i64)
                 (out (slice u8 mut)) (o i64)) -> i64
  (let* ((packed i64 (call-leaf cell-span src lo hi))
         (a i64 (shr packed 32))
         (b i64 (bit-and packed 4294967295))
         (i i64 a))
    (while (< i b)
      (if (and (!= check 0) (= (at src i) 92) (< (+ i 1) b) (= (at src (+ i 1)) 124))
        (progn
          (set! o (call-leaf emit out o 124))
          (set! i (+ i 2)))
        (progn
          (set! o (call-leaf emit out o (at src i)))
          (set! i (+ i 1)))))
    (return o)))

;; One linear pass over the kept cells. Mode 0 sums their lengths, mode 1
;; writes the offsets after the first, and mode 2 writes the tape itself;
;; every mode returns where it ended, so no cell list is ever stored.
(def- cells-pass ((src (slice u8)) (check i64) (skip i64) (keep i64)
                  (mode i64) (out (slice u8 mut)) (o i64)) -> i64
  (let* ((n i64 (len src)) (lo i64 0) (idx i64 0) (total i64 0) (done i64 0))
    (while (= done 0)
      (let ((hi i64 (call-leaf cell-end src lo check)))
        (if (and (>= idx skip) (< idx (+ skip keep)))
          (let ((clen i64 (- (call-leaf cell-emit src lo hi check out (len out)) (len out))))
            (set! total (+ total clen))
            (cond
              ((= mode 1) (set! o (call-leaf put-word out o total)))
              ((= mode 2) (set! o (call-leaf cell-emit src lo hi check out o))))))
        (set! idx (+ idx 1))
        (if (>= hi n) (set! done 1) (set! lo (+ hi 1)))))
    (if (= mode 0) (return total))
    (return o)))

;; Raw cell count (want 0), first span (1), or last span (2), each from
;; its own linear scan so no cell list needs storage.
(def- cells-raw ((src (slice u8)) (check i64) (want i64)) -> i64
  (let* ((n i64 (len src)) (lo i64 0) (cnt i64 0) (first i64 0) (last i64 0) (done i64 0))
    (while (= done 0)
      (let ((hi i64 (call-leaf cell-end src lo check)))
        (if (= cnt 0) (set! first (bit-or (shl lo 32) hi)))
        (set! last (bit-or (shl lo 32) hi))
        (set! cnt (+ cnt 1))
        (if (>= hi n) (set! done 1) (set! lo (+ hi 1)))))
    (cond
      ((= want 0) (return cnt))
      ((= want 1) (return first))
      (t (return last)))))

;; splitCells whole, escaped cells included, in one crossing per row. The
;; optional count truncates or pads exactly as upstream does, and a count
;; of zero means no count at all.
(def split_cells ((src (slice u8)) (cnt (slice u8)) (out (slice u8 mut))) -> i64
  (let* ((check i64 (call-leaf escaped-pipe-p src))
         (raw i64 (call-leaf cells-raw src check 0))
         (first i64 (call-leaf cells-raw src check 1))
         (last i64 (call-leaf cells-raw src check 2))
         (skip i64 0) (keep i64 raw))
    (if (= (call-leaf cell-content-p src (shr first 32) (bit-and first 4294967295)) 0)
      (progn (set! skip 1) (set! keep (- keep 1))))
    (if (and (> keep 0)
             (= (call-leaf cell-content-p src (shr last 32) (bit-and last 4294967295)) 0))
      (set! keep (- keep 1)))
    (let* ((want i64 (if (= (call-leaf word cnt 0) 0) 0 (call-leaf word cnt 8)))
           (final i64 keep) (pad i64 0))
      (if (> want 0)
        (progn
          (if (> keep want) (set! keep want))
          (set! pad (- want keep))
          (set! final want)))
      (let* ((tape i64 (call-leaf cells-pass src check skip keep 0 out 0))
             (o i64 (call-leaf put-word out 0 final)))
        (set! o (call-leaf put-word out o 0))
        (set! o (call-leaf cells-pass src check skip keep 1 out o))
        (let ((i i64 0))
          (while (< i pad)
            (set! o (call-leaf put-word out o tape))
            (set! i (+ i 1))))
        (return (call-leaf cells-pass src check skip keep 2 out o))))))

;; One when a delimiter run after prev can close: a leading run and one
;; after ASCII whitespace cannot, exactly as the upstream scan rules.
(def- can-close-p ((prev i64)) -> i64
  (if (or (= prev 32) (= prev 9) (= prev 10) (= prev 13) (= prev 12)) (return 0))
  (return 1))

;; scanLastPossibleEmStrongDelClosers without the source string, which the
;; shim keeps by reference. Indices count UTF-16 units, as upstream does.
(def scan_closers ((src (slice u8)) (out (slice u8 mut))) -> i64
  (let* ((n i64 (len src)) (i i64 0) (unit i64 0) (prev i64 10)
         (star i64 -1) (under i64 -1) (del i64 -1))
    (while (< i n)
      (let ((c i64 (at src i)))
        (if (or (= c 42) (= c 95) (= c 126))
          (let ((run i64 0))
            (while (and (< (+ i run) n) (= (at src (+ i run)) c))
              (set! run (+ run 1)))
            (if (= (call-leaf can-close-p prev) 1)
              (cond
                ((= c 42) (set! star unit))
                ((= c 95) (set! under unit))
                (t (set! del unit))))
            (set! i (+ i run))
            (set! unit (+ unit run))
            (set! prev c))
          (progn
            (set! prev c)
            (set! unit (+ unit (call-leaf seq-units c)))
            (set! i (+ i (call-leaf seq-bytes c)))))))
    (let ((o i64 (call-leaf put-word out 0 star)))
      (set! o (call-leaf put-word out o under))
      (return (call-leaf put-word out o del)))))

;; One linear pass over the closing runs of one delimiter. Mode 0 counts
;; runs, mode 1 sums their lengths, and mode 2 writes a record per run
;; with its suffix sum, which the total makes possible in forward order.
(def- runs-pass ((src (slice u8)) (delim i64) (mode i64) (total i64)
                 (out (slice u8 mut)) (o i64)) -> i64
  (let* ((n i64 (len src)) (i i64 0) (unit i64 0) (prev i64 10)
         (cnt i64 0) (cum i64 0))
    (while (< i n)
      (let ((c i64 (at src i)))
        (if (or (= c 42) (= c 95))
          (let ((run i64 0))
            (while (and (< (+ i run) n) (= (at src (+ i run)) c))
              (set! run (+ run 1)))
            (if (and (= c delim) (= (call-leaf can-close-p prev) 1))
              (progn
                (set! cnt (+ cnt 1))
                (if (= mode 2)
                  (progn
                    (set! o (call-leaf put-word out o delim))
                    (set! o (call-leaf put-word out o unit))
                    (set! o (call-leaf put-word out o (- total cum)))))
                (set! cum (+ cum run))))
            (set! i (+ i run))
            (set! unit (+ unit run))
            (set! prev c))
          (progn
            (set! prev c)
            (set! unit (+ unit (call-leaf seq-units c)))
            (set! i (+ i (call-leaf seq-bytes c)))))))
    (cond
      ((= mode 0) (return cnt))
      ((= mode 1) (return cum))
      (t (return o)))))

;; buildCloserRunIndex as a record list: every closing run of each
;; delimiter, stars first, with the suffix sum upstream looks up.
(def closer_runs ((src (slice u8)) (out (slice u8 mut))) -> i64
  (let* ((cnt i64 (+ (call-leaf runs-pass src 42 0 0 out 0)
                     (call-leaf runs-pass src 95 0 0 out 0)))
         (o i64 (call-leaf put-word out 0 cnt)))
    (set! o (call-leaf runs-pass src 42 2 (call-leaf runs-pass src 42 1 0 out 0) out o))
    (return (call-leaf runs-pass src 95 2 (call-leaf runs-pass src 95 1 0 out 0) out o))))
