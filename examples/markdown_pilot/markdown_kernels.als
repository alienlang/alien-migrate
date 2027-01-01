;;; examples/markdown_pilot/markdown_kernels.als -- Typed Alien-S kernels for the Python-Markdown pilot.
;;; Each export is one Wave-0 or Wave-1 node from the static scan, bound only through the
;;; generated ABI, and no custom-als bridge code is used anywhere. Later stages add string
;;; lists and pairs, flat record lists, a codepoint substring range, and host match tapes.
;;; The host still owns every regex a tape describes, while a fixed internal pattern may be
;;; written out here only behind a shim that checks its identity. Output kernels size before
;;; they write, which is the generated retry protocol.

;; Footnote backlink placeholder bytes (STX, zz1337820767766393qq, ETX).
(const-table FN_PH (array u8 22)
  (2 122 122 49 51 51 55 56 50 48 55 54 55 55 54 54 51 57 51 113 113 3))

;; Footnote non-breaking-space placeholder bytes (STX, qq3936677670287331zz, ETX).
(const-table NBSP_PH (array u8 22)
  (2 113 113 51 57 51 54 54 55 55 54 55 48 50 56 55 51 51 49 122 122 3))

;; Writes byte c at o when it fits and returns o + 1, so callers can count past the cap.
(def- put-b ((out (slice u8 mut)) (o i64) (c i64)) -> i64
  (if (< o (len out)) (put! out o c))
  (return (+ o 1)))

;; Copies src[lo..hi) to out at o when the span fits, using v128 chunks; returns the new o.
(def- put-span ((out (slice u8 mut)) (o i64) (src (slice u8)) (lo i64) (hi i64)) -> i64
  (let* ((m i64 (- hi lo))
         (i i64 0))
    (if (<= (+ o m) (len out))
      (progn
        (while (<= (+ i 16) m)
          (put-v128-u8! out (+ o i) (load-v128-u8 src (+ lo i)))
          (set! i (+ i 16)))
        (while (< i m)
          (put! out (+ o i) (at src (+ lo i)))
          (set! i (+ i 1)))))
    (return (+ o m))))

;; Writes a four-byte entity such as &lt; when it fits and returns o + 4.
(def- put-4 ((out (slice u8 mut)) (o i64) (a i64) (b i64) (c i64) (d i64)) -> i64
  (if (<= (+ o 4) (len out))
    (progn
      (put! out o a)
      (put! out (+ o 1) b)
      (put! out (+ o 2) c)
      (put! out (+ o 3) d)))
  (return (+ o 4)))

;; Writes a five-byte entity such as &amp; when it fits and returns o + 5.
(def- put-5 ((out (slice u8 mut)) (o i64) (a i64) (b i64) (c i64) (d i64) (e i64)) -> i64
  (if (<= (+ o 5) (len out))
    (progn
      (put! out o a)
      (put! out (+ o 1) b)
      (put! out (+ o 2) c)
      (put! out (+ o 3) d)
      (put! out (+ o 4) e)))
  (return (+ o 5)))

;; Writes a six-byte entity such as &quot; when it fits and returns o + 6.
(def- put-6 ((out (slice u8 mut)) (o i64) (a i64) (b i64) (c i64) (d i64) (e i64) (f i64)) -> i64
  (if (<= (+ o 6) (len out))
    (progn
      (put! out o a)
      (put! out (+ o 1) b)
      (put! out (+ o 2) c)
      (put! out (+ o 3) d)
      (put! out (+ o 4) e)
      (put! out (+ o 5) f)))
  (return (+ o 6)))

;; Writes v in decimal, with a minus sign when negative, and returns the new o.
(def- put-dec ((out (slice u8 mut)) (o i64) (v i64)) -> i64
  (let* ((o2 i64 o)
         (x i64 v)
         (n i64 0))
    (if (< x 0)
      (progn
        (set! o2 (call-leaf put-b out o2 45))
        (set! x (- 0 x))))
    (let ((tv i64 x))
      (while (>= tv 10)
        (set! tv (/ tv 10))
        (set! n (+ n 1))))
    (let ((k i64 n)
          (tv i64 x))
      (while (>= k 0)
        (let* ((q i64 (/ tv 10))
               (d i64 (- tv (* q 10))))
          (if (< (+ o2 k) (len out)) (put! out (+ o2 k) (+ d 48)))
          (set! tv q)
          (set! k (- k 1)))))
    (return (+ o2 (+ n 1)))))

;; Returns 1 when c is an ASCII digit.
(def- dig-p ((c i64)) -> i64
  (if (and (>= c 48) (<= c 57)) (return 1))
  (return 0))

;; Returns 1 when c is an ASCII hex digit.
(def- hex-p ((c i64)) -> i64
  (if (or (and (>= c 48) (<= c 57)) (and (>= c 65) (<= c 70)) (and (>= c 97) (<= c 102)))
    (return 1))
  (return 0))

;; Length of the [0-9a-z] character at i under re.I, or 0. Python's case-insensitive
;; a-z also matches U+0130, U+0131, U+017F and U+212A, so their UTF-8 forms count here.
(def- entity-char ((src (slice u8)) (i i64)) -> i64
  (let* ((n i64 (len src))
         (c i64 (at src i)))
    (cond
      ((or (and (>= c 48) (<= c 57)) (and (>= c 65) (<= c 90)) (and (>= c 97) (<= c 122)))
       (return 1))
      ((and (= c 196) (< (+ i 1) n) (or (= (at src (+ i 1)) 176) (= (at src (+ i 1)) 177)))
       (return 2))
      ((and (= c 197) (< (+ i 1) n) (= (at src (+ i 1)) 191))
       (return 2))
      ((and (= c 226) (< (+ i 2) n) (= (at src (+ i 1)) 132) (= (at src (+ i 2)) 170))
       (return 3))
      (t (return 0)))))

;; End index of the entity that RE_AMP protects at i (src[i] is &), or 0 when there is none.
;; RE_AMP is &(?!(?:\#[0-9]+|\#x[0-9a-f]+|[0-9a-z]+);) with re.I.
(def- entity-end ((src (slice u8)) (i i64)) -> i64
  (let* ((n i64 (len src))
         (j i64 (+ i 1)))
    (if (>= j n) (return 0))
    (if (= (at src j) 35)
      (progn
        (set! j (+ j 1))
        (let ((st i64 j))
          (if (and (< j n) (or (= (at src j) 120) (= (at src j) 88)))
            (progn
              (set! j (+ j 1))
              (set! st j)
              (while (and (< j n) (= (call-leaf hex-p (at src j)) 1))
                (set! j (+ j 1))))
            (while (and (< j n) (= (call-leaf dig-p (at src j)) 1))
              (set! j (+ j 1))))
          (if (and (> j st) (< j n) (= (at src j) 59))
            (return (+ j 1))
            (return 0)))))
    (let ((st i64 j))
      (while (< j n)
        (let ((w i64 (call-leaf entity-char src j)))
          (if (= w 0) (break))
          (set! j (+ j w))))
      (if (and (> j st) (< j n) (= (at src j) 59))
        (return (+ j 1))
        (return 0)))))

;; HTML escape shared by the six upstream escapers. Bit 1 keeps existing entities,
;; bit 2 also escapes a double quote and bit 4 also escapes a newline.
(def- escape-mode ((src (slice u8)) (out (slice u8 mut)) (mode i64)) -> i64
  (let* ((n i64 (len src))
         (i i64 0)
         (o i64 0)
         (v-amp u8x16 (v128-splat-u8 38))
         (v-lt u8x16 (v128-splat-u8 60))
         (v-gt u8x16 (v128-splat-u8 62))
         (v-dq u8x16 (v128-splat-u8 34))
         (v-lf u8x16 (v128-splat-u8 10)))
    (while (< i n)
      (while (<= (+ i 16) n)
        (let* ((v u8x16 (load-v128-u8 src i))
               (m u8x16 (v128-u8x16-or
                          (v128-u8x16-or (v128-i8x16-eq v v-amp) (v128-i8x16-eq v v-lt))
                          (v128-u8x16-or (v128-i8x16-eq v v-gt)
                                         (v128-u8x16-or (v128-i8x16-eq v v-dq) (v128-i8x16-eq v v-lf))))))
          (if (= (bit-or (bit-or (v128-extract-i32 m 0) (v128-extract-i32 m 1))
                         (bit-or (v128-extract-i32 m 2) (v128-extract-i32 m 3))) 0)
            (progn
              (if (<= (+ o 16) (len out)) (put-v128-u8! out o v))
              (set! i (+ i 16))
              (set! o (+ o 16)))
            (break))))
      (let ((end i64 (if (< (+ i 16) n) (+ i 16) n)))
        (while (< i end)
          (let ((c i64 (at src i)))
            (cond
              ((= c 38)
               (let ((e i64 (if (= (bit-and mode 1) 1) (call-leaf entity-end src i) 0)))
                 (if (> e 0)
                   (progn
                     (set! o (call-leaf put-span out o src i e))
                     (set! i e)
                     (set! end (if (< i end) end i)))
                   (progn
                     (set! o (call-leaf put-5 out o 38 97 109 112 59))
                     (set! i (+ i 1))))))
              ((= c 60)
               (progn
                 (set! o (call-leaf put-4 out o 38 108 116 59))
                 (set! i (+ i 1))))
              ((= c 62)
               (progn
                 (set! o (call-leaf put-4 out o 38 103 116 59))
                 (set! i (+ i 1))))
              ((and (= c 34) (= (bit-and mode 2) 2))
               (progn
                 (set! o (call-leaf put-6 out o 38 113 117 111 116 59))
                 (set! i (+ i 1))))
              ((and (= c 10) (= (bit-and mode 4) 4))
               (progn
                 (set! o (call-leaf put-5 out o 38 35 49 48 59))
                 (set! i (+ i 1))))
              (t
               (progn
                 (set! o (call-leaf put-b out o c))
                 (set! i (+ i 1)))))))))
    (return o)))

;; Wave 1: serializers._escape_cdata, keeping existing entities.
(def escape_cdata_ser ((src (slice u8)) (out (slice u8 mut))) -> i64
  (return (call-leaf escape-mode src out 1)))

;; Wave 1: serializers._escape_attrib, with quote and newline escaping.
(def escape_attrib ((src (slice u8)) (out (slice u8 mut))) -> i64
  (return (call-leaf escape-mode src out 7)))

;; Wave 1: serializers._escape_attrib_html, with quote escaping.
(def escape_attrib_html ((src (slice u8)) (out (slice u8 mut))) -> i64
  (return (call-leaf escape-mode src out 3)))

;; Wave 1: extensions.toc.escape_cdata, a duplicate of the serializer escaper.
(def escape_cdata_toc ((src (slice u8)) (out (slice u8 mut))) -> i64
  (return (call-leaf escape-mode src out 1)))

;; Wave 1: util.code_escape, which escapes every ampersand.
(def code_escape ((src (slice u8)) (out (slice u8 mut))) -> i64
  (return (call-leaf escape-mode src out 0)))

;; Wave 1: FencedBlockPreprocessor._escape, every ampersand plus quotes.
(def fenced_escape ((src (slice u8)) (out (slice u8 mut))) -> i64
  (return (call-leaf escape-mode src out 2)))

;; Index of the next byte c at or after i, or n, scanning clean chunks with v128.
;; Whole-document placeholder replaces need this, since CPython's replace scans in C.
(def- scan-byte ((src (slice u8)) (i i64) (n i64) (c i64)) -> i64
  (let* ((j i64 i) (vc u8x16 (v128-splat-u8 c)))
    (while (<= (+ j 16) n)
      (let ((m u8x16 (v128-i8x16-eq (load-v128-u8 src j) vc)))
        (if (= (bit-or (bit-or (v128-extract-i32 m 0) (v128-extract-i32 m 1))
                       (bit-or (v128-extract-i32 m 2) (v128-extract-i32 m 3))) 0)
          (set! j (+ j 16))
          (break))))
    (while (and (< j n) (!= (at src j) c)) (set! j (+ j 1)))
    (return j)))

;; Returns 1 when the five bytes at i are exactly a..e.
(def- match-5 ((src (slice u8)) (i i64) (a i64) (b i64) (c i64) (d i64) (e i64)) -> i64
  (if (and (<= (+ i 5) (len src)) (= (at src i) a) (= (at src (+ i 1)) b)
           (= (at src (+ i 2)) c) (= (at src (+ i 3)) d) (= (at src (+ i 4)) e))
    (return 1))
  (return 0))

;; Returns 1 when the four bytes at i are exactly a..d.
(def- match-4 ((src (slice u8)) (i i64) (a i64) (b i64) (c i64) (d i64)) -> i64
  (if (and (<= (+ i 4) (len src)) (= (at src i) a) (= (at src (+ i 1)) b)
           (= (at src (+ i 2)) c) (= (at src (+ i 3)) d))
    (return 1))
  (return 0))

;; Wave 1: HiliteTreeprocessor.code_unescape. One left-to-right pass is the same as the
;; three upstream replaces, because no replacement creates a new entity in place.
(def code_unescape ((src (slice u8)) (out (slice u8 mut))) -> i64
  (let* ((n i64 (len src)) (i i64 0) (o i64 0))
    (while (< i n)
      (let ((j i64 (call-leaf scan-byte src i n 38)))
        (if (> j i) (progn (set! o (call-leaf put-span out o src i j)) (set! i j))))
      (if (>= i n) (return o))
      (cond
        ((= (call-leaf match-4 src i 38 108 116 59) 1)
         (progn (set! o (call-leaf put-b out o 60)) (set! i (+ i 4))))
        ((= (call-leaf match-4 src i 38 103 116 59) 1)
         (progn (set! o (call-leaf put-b out o 62)) (set! i (+ i 4))))
        ((= (call-leaf match-5 src i 38 97 109 112 59) 1)
         (progn (set! o (call-leaf put-b out o 38)) (set! i (+ i 5))))
        (t
         (progn (set! o (call-leaf put-b out o (at src i))) (set! i (+ i 1))))))
    (return o)))

;; Returns 1 when the 22 bytes at i match placeholder table which (0 backlink, 1 nbsp).
(def- match-ph ((src (slice u8)) (i i64) (which i64)) -> i64
  (if (> (+ i 22) (len src)) (return 0))
  (let ((k i64 0))
    (while (< k 22)
      (let ((w i64 (if (= which 0) (table-ref FN_PH k) (table-ref NBSP_PH k))))
        (if (!= (at src (+ i k)) w) (return 0)))
      (set! k (+ k 1)))
    (return 1)))

;; Wave 1: FootnotePostprocessor.run, replacing both placeholders. The shim falls back
;; when the configured backlink text holds STX or ETX, so one pass matches two replaces.
(def footnote_post ((src (slice u8)) (backlink (slice u8)) (out (slice u8 mut))) -> i64
  (let* ((n i64 (len src)) (i i64 0) (o i64 0))
    (while (< i n)
      (let ((j i64 (call-leaf scan-byte src i n 2)))
        (if (> j i) (progn (set! o (call-leaf put-span out o src i j)) (set! i j))))
      (if (>= i n) (return o))
      (cond
        ((= (call-leaf match-ph src i 0) 1)
         (progn
           (set! o (call-leaf put-span out o backlink 0 (len backlink)))
           (set! i (+ i 22))))
        ((= (call-leaf match-ph src i 1) 1)
         (progn
           (set! o (call-leaf put-6 out o 38 35 49 54 48 59))
           (set! i (+ i 22))))
        (t
         (progn (set! o (call-leaf put-b out o (at src i))) (set! i (+ i 1))))))
    (return o)))

;; Wave 1: AndSubstitutePostprocessor.run, restoring STX amp ETX to an ampersand.
(def and_substitute ((src (slice u8)) (out (slice u8 mut))) -> i64
  (let* ((n i64 (len src)) (i i64 0) (o i64 0))
    (while (< i n)
      (let ((j i64 (call-leaf scan-byte src i n 2)))
        (if (> j i) (progn (set! o (call-leaf put-span out o src i j)) (set! i j))))
      (if (>= i n) (return o))
      (if (= (call-leaf match-5 src i 2 97 109 112 3) 1)
        (progn (set! o (call-leaf put-b out o 38)) (set! i (+ i 5)))
        (progn (set! o (call-leaf put-b out o (at src i))) (set! i (+ i 1)))))
    (return o)))

;; Wave 0: wikilinks.build_url's label cleanup, which is
;; re.sub(r'([ ]+_)|(_[ ]+)|([ ]+)', '_') written out left to right. The shim
;; adds base and end, because three str params plus the str-out buffer put the
;; buffer in a stack-spilled argument slot the generated bridge cannot compile.
(def build_url ((label (slice u8)) (out (slice u8 mut))) -> i64
  (let* ((n i64 (len label))
         (i i64 0)
         (o i64 0))
    (while (< i n)
      (cond
        ((= (at label i) 32)
         (progn
           (while (and (< i n) (= (at label i) 32)) (set! i (+ i 1)))
           (if (and (< i n) (= (at label i) 95)) (set! i (+ i 1)))
           (set! o (call-leaf put-b out o 95))))
        ((and (= (at label i) 95) (< (+ i 1) n) (= (at label (+ i 1)) 32))
         (progn
           (set! i (+ i 1))
           (while (and (< i n) (= (at label i) 32)) (set! i (+ i 1)))
           (set! o (call-leaf put-b out o 95))))
        (t
         (progn (set! o (call-leaf put-b out o (at label i))) (set! i (+ i 1))))))
    (return o)))

;; Wave 1: inlinepatterns.dequote, dropping one matching pair of quotes.
(def dequote ((src (slice u8)) (out (slice u8 mut))) -> i64
  (let ((n i64 (len src)))
    (if (and (> n 0)
             (or (and (= (at src 0) 34) (= (at src (- n 1)) 34))
                 (and (= (at src 0) 39) (= (at src (- n 1)) 39))))
      (if (>= n 2)
        (return (call-leaf put-span out 0 src 1 (- n 1)))
        (return 0)))
    (return (call-leaf put-span out 0 src 0 n))))

;; Removes width leading spaces from each line that has them, keeping every newline.
(def- detab-width ((src (slice u8)) (out (slice u8 mut)) (width i64)) -> i64
  (let* ((n i64 (len src)) (i i64 0) (o i64 0))
    (while (< i n)
      (let* ((st i64 i)
             (k i64 0))
        (while (and (< k width) (< (+ i k) n) (= (at src (+ i k)) 32))
          (set! k (+ k 1)))
        (if (= k width) (set! st (+ i width)))
        (while (and (< i n) (!= (at src i) 10)) (set! i (+ i 1)))
        (set! o (call-leaf put-span out o src st i))
        (if (< i n)
          (progn (set! o (call-leaf put-b out o 10)) (set! i (+ i 1))))))
    (return o)))

;; Wave 1: BlockProcessor.looseDetab, with width = tab_length * level from the shim.
(def loose_detab ((src (slice u8)) (width i64) (out (slice u8 mut))) -> i64
  (return (call-leaf detab-width src out width)))

;; Wave 1: FootnoteBlockProcessor.detab, a fixed four-space version.
(def footnote_detab ((src (slice u8)) (out (slice u8 mut))) -> i64
  (return (call-leaf detab-width src out 4)))

;; Decodes the UTF-8 character at i as codepoint * 8 + width. The bridge already
;; guaranteed valid UTF-8, so no error channel is needed.
(def- decode-cp ((src (slice u8)) (i i64)) -> i64
  (let ((c i64 (at src i)))
    (cond
      ((< c 128) (return (+ (* c 8) 1)))
      ((< c 224)
       (return (+ (* (bit-or (shl (bit-and c 31) 6) (bit-and (at src (+ i 1)) 63)) 8) 2)))
      ((< c 240)
       (return (+ (* (bit-or (bit-or (shl (bit-and c 15) 12)
                                     (shl (bit-and (at src (+ i 1)) 63) 6))
                             (bit-and (at src (+ i 2)) 63)) 8) 3)))
      (t
       (return (+ (* (bit-or (bit-or (shl (bit-and c 7) 18)
                                     (shl (bit-and (at src (+ i 1)) 63) 12))
                             (bit-or (shl (bit-and (at src (+ i 2)) 63) 6)
                                     (bit-and (at src (+ i 3)) 63))) 8) 4))))))

;; Returns 1 when cp is whitespace for Python's str.strip, the isspace set.
(def- py-ws-p ((cp i64)) -> i64
  (if (or (and (>= cp 9) (<= cp 13)) (and (>= cp 28) (<= cp 32))
          (= cp 133) (= cp 160) (= cp 5760) (and (>= cp 8192) (<= cp 8202))
          (= cp 8232) (= cp 8233) (= cp 8239) (= cp 8287) (= cp 12288))
    (return 1))
  (return 0))

;; Returns 1 when src.strip() is exactly a single greater-than sign.
(def- strip-is-gt ((src (slice u8))) -> i64
  (let* ((n i64 (len src)) (i i64 0) (seen i64 0))
    (while (< i n)
      (let* ((d i64 (call-leaf decode-cp src i))
             (cp i64 (/ d 8))
             (w i64 (bit-and d 7)))
        (cond
          ((= (call-leaf py-ws-p cp) 1)
           (if (= seen 1) (set! seen 2)))
          ((and (= cp 62) (= seen 0)) (set! seen 1))
          (t (return 0)))
        (set! i (+ i w))))
    (if (> seen 0) (return 1))
    (return 0)))

;; Wave 1: BlockQuoteProcessor.clean. RE is (^|\n)[ ]{0,3}>[ ]?(.*) matched at the
;; start, and a line that strips to a lone quote mark becomes empty first.
(def blockquote_clean ((src (slice u8)) (out (slice u8 mut))) -> i64
  (let ((n i64 (len src)))
    (if (= (call-leaf strip-is-gt src) 1) (return 0))
    (let ((i i64 0))
      (if (and (< i n) (= (at src i) 10)) (set! i 1))
      (let ((k i64 0))
        (while (and (< k 3) (< i n) (= (at src i) 32))
          (set! i (+ i 1))
          (set! k (+ k 1)))
        (if (and (< i n) (= (at src i) 62))
          (progn
            (set! i (+ i 1))
            (if (and (< i n) (= (at src i) 32)) (set! i (+ i 1)))
            (let ((e i64 i))
              (while (and (< e n) (!= (at src e) 10)) (set! e (+ e 1)))
              (return (call-leaf put-span out 0 src i e))))
          (return (call-leaf put-span out 0 src 0 n)))))))

;; Returns 1 when cp is inside NAME_RE's kept ranges for attr_list.sanitize_name.
(def- name-cp-p ((cp i64)) -> i64
  (if (or (and (>= cp 65) (<= cp 90)) (= cp 95) (and (>= cp 97) (<= cp 122))
          (and (>= cp 192) (<= cp 214)) (and (>= cp 216) (<= cp 246))
          (and (>= cp 248) (<= cp 767)) (and (>= cp 880) (<= cp 893))
          (and (>= cp 895) (<= cp 8191)) (and (>= cp 8204) (<= cp 8205))
          (and (>= cp 8304) (<= cp 8591)) (and (>= cp 11264) (<= cp 12271))
          (and (>= cp 12289) (<= cp 55295)) (and (>= cp 63744) (<= cp 64975))
          (and (>= cp 65008) (<= cp 65533)) (= cp 58) (= cp 45) (= cp 46)
          (and (>= cp 48) (<= cp 57)) (= cp 183) (and (>= cp 768) (<= cp 879))
          (and (>= cp 8255) (<= cp 8256)))
    (return 1))
  (return 0))

;; Wave 1: attr_list.sanitize_name, collapsing each invalid run to one underscore.
(def sanitize_name ((src (slice u8)) (out (slice u8 mut))) -> i64
  (let* ((n i64 (len src)) (i i64 0) (o i64 0) (bad i64 0))
    (while (< i n)
      (let* ((d i64 (call-leaf decode-cp src i))
             (cp i64 (/ d 8))
             (w i64 (bit-and d 7)))
        (if (= (call-leaf name-cp-p cp) 1)
          (progn
            (set! o (call-leaf put-span out o src i (+ i w)))
            (set! bad 0))
          (if (= bad 0)
            (progn (set! o (call-leaf put-b out o 95)) (set! bad 1))))
        (set! i (+ i w))))
    (return o)))

;; Wave 1: CodeBlockProcessor.test, a leading run of tab_length spaces.
(def codeblock_test ((src (slice u8)) (width i64)) -> i64
  (let ((k i64 0))
    (while (< k width)
      (if (or (>= k (len src)) (!= (at src k) 32)) (return 0))
      (set! k (+ k 1)))
    (return 1)))

;; Wave 1: EmptyBlockProcessor.test, empty or starting with a newline.
(def emptyblock_test ((src (slice u8))) -> i64
  (if (or (= (len src) 0) (= (at src 0) 10)) (return 1))
  (return 0))

;; Wave 1: SetextHeaderProcessor.test. RE is ^.*?\n(?:=+|-+)[ ]*(\n|$), so the
;; second line must be one run of = or - plus optional spaces.
(def setext_test ((src (slice u8))) -> i64
  (let* ((n i64 (len src)) (i i64 0))
    (while (and (< i n) (!= (at src i) 10)) (set! i (+ i 1)))
    (if (>= (+ i 1) n) (return 0))
    (let* ((c i64 (at src (+ i 1))) (j i64 (+ i 1)))
      (if (and (!= c 61) (!= c 45)) (return 0))
      (while (and (< j n) (= (at src j) c)) (set! j (+ j 1)))
      (while (and (< j n) (= (at src j) 32)) (set! j (+ j 1)))
      (if (or (= j n) (= (at src j) 10)) (return 1))
      (return 0))))

;; Wave 1: HashHeaderProcessor.test. A line starting with # matches its RE unless
;; the line ends in a backslash the header pattern cannot pair, which the parity
;; tests check against Python's re over every short string in the alphabet.
(def hashheader_test ((src (slice u8))) -> i64
  (let* ((n i64 (len src)) (i i64 0))
    (while (< i n)
      (let ((st i64 i))
        (while (and (< i n) (!= (at src i) 10)) (set! i (+ i 1)))
        (if (and (< st i) (= (at src st) 35))
          (let ((j i64 st) (ok i64 1))
            (while (and (< j i) (= (at src j) 35)) (set! j (+ j 1)))
            (while (< j i)
              (if (= (at src j) 92)
                (if (>= (+ j 1) i)
                  (progn (set! ok 0) (set! j i))
                  (set! j (+ j 2)))
                (set! j (+ j 1))))
            (if (= ok 1) (return 1))))
        (if (< i n) (set! i (+ i 1)))))
    (return 0)))

;; Wave 0: attr_list.isheader on the tag the shim extracted from the element.
(def isheader ((tag (slice u8))) -> i64
  (if (and (= (len tag) 2) (= (at tag 0) 104)
           (>= (at tag 1) 49) (<= (at tag 1) 54))
    (return 1))
  (return 0))

;; Wave 0: TocTreeprocessor.set_level's computation. The shim checks the last
;; character is an ASCII digit, then assigns the returned tag.
(def set_level_tag ((tag (slice u8)) (base i64) (out (slice u8 mut))) -> i64
  (let* ((level i64 (+ (- (at tag (- (len tag) 1)) 48) base))
         (o i64 (call-leaf put-b out 0 104)))
    (return (call-leaf put-dec out o (if (> level 6) 6 level)))))

;; Wave 0: HtmlStash.get_placeholder, STX wzxhzdk: key ETX.
(def get_placeholder ((key i64) (out (slice u8 mut))) -> i64
  (let* ((o i64 (call-leaf put-b out 0 2))
         (o2 i64 (call-leaf put-4 out o 119 122 120 104))
         (o3 i64 (call-leaf put-4 out o2 122 100 107 58))
         (o4 i64 (call-leaf put-dec out o3 key)))
    (return (call-leaf put-b out o4 3))))

;; Wave 0: __meta__._get_version on the fields the shim unpacked from the tuple.
;; kind is 0 dev, 1 alpha, 2 beta, 3 rc or 4 final. The shim maps the word to a
;; code, since a str there would also spill the str-out buffer past word 5.
(def get_version ((a i64) (b i64) (c i64) (kind i64) (d i64) (out (slice u8 mut))) -> i64
  (let* ((o i64 (call-leaf put-dec out 0 a))
         (o2 i64 (call-leaf put-dec out (call-leaf put-b out o 46) b)))
    (if (!= c 0) (set! o2 (call-leaf put-dec out (call-leaf put-b out o2 46) c)))
    (cond
      ((= kind 0)
       (return (call-leaf put-dec out (call-leaf put-4 out o2 46 100 101 118) d)))
      ((= kind 1)
       (return (call-leaf put-dec out (call-leaf put-b out o2 97) d)))
      ((= kind 2)
       (return (call-leaf put-dec out (call-leaf put-b out o2 98) d)))
      ((= kind 3)
       (return (call-leaf put-dec out (call-leaf put-b out (call-leaf put-b out o2 114) 99) d)))
      (t (return o2)))))

;; Returns x modulo 3 with truncation, which is all a zero test needs.
(def- mod3 ((x i64)) -> i64
  (return (- x (* (/ x 3) 3))))

;; Wave 0: DelimiterProcessor.rule_of_3, the pure leaf the collapse step absorbs.
(def rule_of_3 ((opener i64) (closer i64)) -> i64
  (if (and (= (call-leaf mod3 (+ opener closer)) 0)
           (or (!= (call-leaf mod3 opener) 0) (!= (call-leaf mod3 closer) 0)))
    (return 1))
  (return 0))

;; Wave 1 collapse: DelimiterProcessor.is_blocked with rule_of_3 inside the same
;; kernel, so no marshaling boundary remains between caller and leaf. The shim
;; unpacks opener[2] and opener[3], because the ABI carries pairs only as returns.
(def is_blocked ((opener_amb i64) (opener_len i64) (closer i64) (ambiguous i64)) -> i64
  (if (and (or (!= opener_amb 0) (!= ambiguous 0))
           (= (call-leaf rule-of-3-impl opener_len closer) 1))
    (return 1))
  (return 0))

;; Shared rule-of-3 body, since an export cannot also be a private leaf here.
(def- rule-of-3-impl ((opener i64) (closer i64)) -> i64
  (if (and (= (call-leaf mod3 (+ opener closer)) 0)
           (or (!= (call-leaf mod3 opener) 0) (!= (call-leaf mod3 closer) 0)))
    (return 1))
  (return 0))

;; Lowercases an ASCII byte, which is enough here because no non-ASCII character
;; lowercases to a letter in any parseBoolValue word.
(def- lower-b ((c i64)) -> i64
  (if (and (>= c 65) (<= c 90)) (return (+ c 32)))
  (return c))

;; Returns 1 when src lowercases to the a..e prefix of length m (m at most 5).
(def- word-p ((src (slice u8)) (m i64) (a i64) (b i64) (c i64) (d i64) (e i64)) -> i64
  (if (!= (len src) m) (return 0))
  (let ((k i64 0))
    (while (< k m)
      (let ((w i64 (cond ((= k 0) a) ((= k 1) b) ((= k 2) c) ((= k 3) d) (t e))))
        (if (!= (call-leaf lower-b (at src k)) w) (return 0)))
      (set! k (+ k 1)))
    (return 1)))

;; Wave 1: util.parseBoolValue's string case. Returns 1, 0, 2 for None or 3 for
;; the error the shim raises with the exact upstream message, because the ABI has
;; no optional return and its err channel carries no formatted message.
(def parse_bool ((src (slice u8)) (fail i64) (preserve i64)) -> i64
  (cond
    ((and (!= preserve 0) (= (call-leaf word-p src 4 110 111 110 101 0) 1)) (return 2))
    ((or (= (call-leaf word-p src 4 116 114 117 101 0) 1)
         (= (call-leaf word-p src 3 121 101 115 0 0) 1)
         (= (call-leaf word-p src 1 121 0 0 0 0) 1)
         (= (call-leaf word-p src 2 111 110 0 0 0) 1)
         (= (call-leaf word-p src 1 49 0 0 0 0) 1))
     (return 1))
    ((or (= (call-leaf word-p src 5 102 97 108 115 101) 1)
         (= (call-leaf word-p src 2 110 111 0 0 0) 1)
         (= (call-leaf word-p src 1 110 0 0 0 0) 1)
         (= (call-leaf word-p src 3 111 102 102 0 0) 1)
         (= (call-leaf word-p src 1 48 0 0 0 0) 1)
         (= (call-leaf word-p src 4 110 111 110 101 0) 1))
     (return 0))
    ((!= fail 0) (return 3))
    (t (return 2))))

;; True as 1 for a byte that ends an ordinary run: STX, ETX, tab, LF, or CR.
(def- nw-special-p ((c i64)) -> i64
  (if (or (= c 2) (= c 3) (= c 9) (= c 10) (= c 13))
    (return 1))
  (return 0))

;; One NormalizeWhitespace pass, either sizing the result or writing it into out.
;; Newlines are queued rather than handled inline, so a separator, a carriage
;; return, and the two appended newlines all end a line through the same code.
;; Dropping STX and ETX comes first, since a carriage return separated from its
;; LF by one of them still collapses, while a trailing carriage return does not
;; collapse into the appended pair. The upstream regex needs a preceding newline,
;; so spaces on the very first line survive and later all-space lines go empty.
(def- nw-pass ((tape (slice u8)) (offs (ptr i64)) (noffs i64) (tab i64)
               (out (slice u8 mut)) (hdr i64) (writing i64)) -> i64
  (let* ((cnt i64 (- noffs 1))
         (pos i64 0) (line i64 0) (pending i64 0) (content i64 0) (col i64 0)
         (cr i64 0) (k i64 0) (i i64 0) (syn i64 (if (= cnt 0) 2 0))
         (done i64 (if (= cnt 0) 1 0)))
    (if (!= writing 0)
      (put-u64! out 8 0))
    (while (or (> syn 0) (= done 0))
      (cond
        ((> syn 0)
         (progn
           (set! syn (- syn 1))
           (if (and (= content 0) (= line 0) (> pending 0))
             (progn
               (if (!= writing 0)
                 (let ((q i64 0))
                   (while (< q pending)
                     (put! out (+ (+ hdr pos) q) 32)
                     (set! q (+ q 1)))))
               (set! pos (+ pos pending))))
           (set! line (+ line 1))
           (if (!= writing 0)
             (put-u64! out (+ 8 (* line 8)) pos))
           (set! pending 0)
           (set! content 0)
           (set! col 0)
           (set! cr 0)))
        ((>= i (ptr-load-i64 offs (+ k 1)))
         (if (< (+ k 1) cnt)
           (progn
             (set! k (+ k 1))
             (set! i (ptr-load-i64 offs k))
             (set! syn 1))
           (progn
             (set! done 1)
             (set! syn (if (!= cr 0) 3 2)))))
        (t
         (let ((c i64 (at tape i)) (b i64 (ptr-load-i64 offs (+ k 1))))
           (cond
             ((or (= c 2) (= c 3))
              (set! i (+ i 1)))
             ((and (!= cr 0) (!= c 10))
              (set! syn 1))
             ((= c 13)
              (progn
                (set! cr 1)
                (set! i (+ i 1))))
             ((= c 10)
              (progn
                (set! i (+ i 1))
                (set! syn 1)))
             ((= c 9)
              (let ((n i64 (if (> tab 0) (- tab (- col (* (/ col tab) tab))) 0)))
                (set! col (+ col n))
                (if (!= content 0)
                  (progn
                    (if (!= writing 0)
                      (let ((q i64 0))
                        (while (< q n)
                          (put! out (+ (+ hdr pos) q) 32)
                          (set! q (+ q 1)))))
                    (set! pos (+ pos n)))
                  (set! pending (+ pending n)))
                (set! i (+ i 1))))
             ((and (= content 0) (= c 32))
              (let ((j i64 i))
                (while (and (< j b) (= (at tape j) 32))
                  (set! j (+ j 1)))
                (set! pending (+ pending (- j i)))
                (set! col (+ col (- j i)))
                (set! i j)))
             (t
              (let ((j i64 i) (cp i64 0))
                (if (> pending 0)
                  (progn
                    (if (!= writing 0)
                      (let ((q i64 0))
                        (while (< q pending)
                          (put! out (+ (+ hdr pos) q) 32)
                          (set! q (+ q 1)))))
                    (set! pos (+ pos pending))
                    (set! pending 0)))
                (set! content 1)
                (while (and (< j b) (= (call-leaf nw-special-p (at tape j)) 0))
                  (if (!= (bit-and (at tape j) 192) 128)
                    (set! cp (+ cp 1)))
                  (set! j (+ j 1)))
                (if (!= writing 0)
                  (call-leaf put-span out (+ hdr pos) tape i j))
                (set! pos (+ pos (- j i)))
                (set! col (+ col cp))
                (set! i j))))))))
    (put-u64! out 0 (+ line 1))
    (return pos)))

;; Wave 1: preprocessors.NormalizeWhitespace.run, whole-document list[str] in and out.
;; The shim extracts md.tab_length, which is the only instance state the body reads.
;; Tab columns count codepoints rather than UTF-8 bytes, matching str.expandtabs.
;; The sizing pass leaves the line count in the output header, where it belongs.
(def normalize_whitespace ((tape (slice u8)) (offs (ptr i64)) (noffs i64) (tab i64)
                           (out (slice u8 mut))) -> i64
  (let* ((bytes i64 (call-leaf nw-pass tape offs noffs tab out 0 0))
         (cnt i64 (load-u64 out 0))
         (hdr i64 (+ 16 (* cnt 8)))
         (need i64 (+ hdr bytes)))
    (if (> need (len out))
      (return need))
    (call-leaf nw-pass tape offs noffs tab out hdr 1)
    (put-u64! out (+ 8 (* cnt 8)) bytes)
    (return need)))

;; Writes one little-endian word at o and returns the position after it.
(def- put-w ((out (slice u8 mut)) (o i64) (v i64)) -> i64
  (put-u64! out o v)
  (return (+ o 8)))

;; Copies src[lo..hi) to out at o when writing, and returns the new o either way.
(def- put-maybe ((out (slice u8 mut)) (o i64) (src (slice u8)) (lo i64) (hi i64)
                 (writing i64)) -> i64
  (if (!= writing 0)
    (return (call-leaf put-span out o src lo hi)))
  (return (+ o (- hi lo))))

;; End of the line starting at i, not counting its newline.
(def- line-end ((src (slice u8)) (i i64)) -> i64
  (let ((j i64 i))
    (while (and (< j (len src)) (!= (at src j) 10))
      (set! j (+ j 1)))
    (return j)))

;; Returns 1 when src[lo..hi) is blank for Python's str.strip.
(def- blank-p ((src (slice u8)) (lo i64) (hi i64)) -> i64
  (let ((i i64 lo))
    (while (< i hi)
      (let* ((d i64 (call-leaf decode-cp src i)) (cp i64 (/ d 8)))
        (if (= (call-leaf py-ws-p cp) 0) (return 0))
        (set! i (+ i (bit-and d 7)))))
    (return 1)))

;; Returns 1 when src[lo..hi) starts with width spaces, the detab prefix test.
(def- space-prefix-p ((src (slice u8)) (lo i64) (hi i64) (width i64)) -> i64
  (if (> width (- hi lo)) (return 0))
  (let ((k i64 0))
    (while (< k width)
      (if (!= (at src (+ lo k)) 32) (return 0))
      (set! k (+ k 1)))
    (return 1)))

;; One detab pass over the included lines. Sizing leaves the remainder's start
;; in the output header, where the export can pick it up before writing.
(def- detab-pass ((src (slice u8)) (width i64) (out (slice u8 mut)) (base i64)
                  (writing i64)) -> i64
  (let* ((n i64 (len src)) (i i64 0) (o i64 0) (first i64 1) (done i64 0))
    (while (= done 0)
      (let* ((lo i64 i) (hi i64 (call-leaf line-end src i))
             (pre i64 (call-leaf space-prefix-p src lo hi width)))
        (if (and (= pre 0) (= (call-leaf blank-p src lo hi) 0))
          (progn
            (if (= writing 0) (put-u64! out 0 lo))
            (set! done 1))
          (progn
            (if (= first 0)
              (progn
                (if (!= writing 0) (put! out (+ base o) 10))
                (set! o (+ o 1))))
            (set! first 0)
            (if (!= pre 0)
              (set! o (+ (- (call-leaf put-maybe out (+ base o) src (+ lo width) hi writing)
                            base) 0)))
            (if (< hi n)
              (set! i (+ hi 1))
              (progn
                (if (= writing 0) (put-u64! out 0 n))
                (set! done 1)))))))
    (return o)))

;; Wave 1: BlockProcessor.detab through a pair of strings. A prefixed line wins
;; over the blank test, as it does upstream, so its extra spaces survive.
(def block_detab ((src (slice u8)) (width i64) (out (slice u8 mut))) -> i64
  (let* ((newlen i64 (call-leaf detab-pass src width out 0 0))
         (rest i64 (load-u64 out 0))
         (restlen i64 (- (len src) rest))
         (need i64 (+ (+ 16 newlen) restlen)))
    (if (> need (len out)) (return need))
    (put-u64! out 0 newlen)
    (put-u64! out 8 restlen)
    (call-leaf detab-pass src width out 16 1)
    (call-leaf put-span out (+ 16 newlen) src rest (len src))
    (return need)))

;; Scans RE_CODE_PIPES over bytes, storing tics and pipes in output scratch
;; when writing. Returns the tic count and leaves the pipe count at out[0].
(def- table-scan ((src (slice u8)) (out (slice u8 mut)) (base i64) (pipes i64)
                  (writing i64)) -> i64
  (let* ((n i64 (len src)) (i i64 0) (nt i64 0) (np i64 0))
    (while (< i n)
      (let ((c i64 (at src i)))
        (cond
          ((and (= c 92) (< (+ i 1) n) (= (at src (+ i 1)) 92)) (set! i (+ i 2)))
          ((or (= c 96) (and (= c 92) (< (+ i 1) n) (= (at src (+ i 1)) 96)))
           (let* ((esc i64 (if (= c 92) 1 0)) (j i64 (+ i esc)) (tb i64 (+ base (* nt 32))))
             (while (and (< j n) (= (at src j) 96)) (set! j (+ j 1)))
             (if (!= writing 0)
               (progn
                 (put-u64! out tb (- (- j i) esc))
                 (put-u64! out (+ tb 8) i)
                 (put-u64! out (+ tb 16) (- j 1))
                 (put-u64! out (+ tb 24) esc)))
             (set! nt (+ nt 1))
             (set! i j)))
          ((and (= c 92) (< (+ i 1) n) (= (at src (+ i 1)) 124)) (set! i (+ i 2)))
          ((= c 124)
           (progn
             (if (!= writing 0) (put-u64! out (+ pipes (* np 8)) i))
             (set! np (+ np 1))
             (set! i (+ i 1))))
          (t (set! i (+ i 1))))))
    (put-u64! out 0 np)
    (return nt)))

;; Pairs tic runs into regions after the pipes, then compacts surviving pipes.
(def- table-good ((out (slice u8 mut)) (base i64) (nt i64) (np i64)) -> i64
  (let* ((pipes i64 (+ base (* nt 32))) (regions i64 (+ pipes (* np 8)))
         (pos i64 0) (nr i64 0) (g i64 0) (q i64 0))
    (while (< pos nt)
      (let* ((tb i64 (+ base (* pos 32)))
             (size i64 (- (load-u64 out tb) (load-u64 out (+ tb 24)))))
        (if (= size 0)
          (set! pos (+ pos 1))
          (let ((j i64 (+ pos 1)))
            (while (and (< j nt) (!= (load-u64 out (+ base (* j 32))) size)) (set! j (+ j 1)))
            (if (< j nt)
              (let ((rb i64 (* nr 16)))
                (put-u64! out (+ regions rb) (load-u64 out (+ tb 8)))
                (put-u64! out (+ (+ regions rb) 8) (load-u64 out (+ (+ base (* j 32)) 16)))
                (set! nr (+ nr 1))
                (set! pos (+ j 1)))
              (set! pos (+ pos 1)))))))
    (while (< q np)
      (let* ((pipe i64 (load-u64 out (+ pipes (* q 8)))) (throw i64 0) (r i64 0) (stop i64 0))
        (while (and (< r nr) (= stop 0))
          (cond
            ((< pipe (load-u64 out (+ regions (* r 16)))) (set! stop 1))
            ((<= pipe (load-u64 out (+ (+ regions (* r 16)) 8)))
             (progn (set! throw 1) (set! stop 1)))
            (t (set! r (+ r 1)))))
        (if (= throw 0) (progn (put-u64! out (+ pipes (* g 8)) pipe) (set! g (+ g 1)))))
      (set! q (+ q 1)))
    (return g)))

;; Wave 1: TableProcessor._split, with its internal regex written out.
;; Every delimiter in that pattern is ASCII, so byte regions order exactly as
;; the codepoint regions upstream does. The buffer the kernel asks for holds
;; the result plus tic, pipe, and region scratch after it, since a generated
;; kernel gets no allocator and a fixed cap would change which rows migrate.
(def table_split ((src (slice u8)) (out (slice u8 mut))) -> i64
  (let* ((nt i64 (call-leaf table-scan src out 0 0 0)) (np i64 (load-u64 out 0))
         (n i64 (len src)) (base i64 (+ (+ 24 (* np 8)) n))
         (need i64 (+ (+ base (* nt 48)) (* np 8))))
    (if (> need (len out)) (return need))
    (call-leaf table-scan src out base (+ base (* nt 32)) 1)
    (let* ((g i64 (call-leaf table-good out base nt np)) (cnt i64 (+ g 1))
           (hdr i64 (+ 16 (* cnt 8))) (pipes i64 (+ base (* nt 32)))
           (lo i64 0) (o i64 0) (k i64 0))
      (put-u64! out 0 cnt)
      (while (<= k g)
        (let ((hi i64 (if (< k g) (load-u64 out (+ pipes (* k 8))) n)))
          (put-u64! out (+ 8 (* k 8)) o)
          (call-leaf put-span out (+ hdr o) src lo hi)
          (set! o (+ o (- hi lo)))
          (set! lo (+ hi 1))
          (set! k (+ k 1))))
      (put-u64! out (+ 8 (* cnt 8)) o)
      (return (+ hdr o)))))

;; Content start after a list marker at p, or -1. CHILD_RE and INDENT_RE
;; share this tail: digits and a dot, or one bullet, then at least one space.
(def- marker-end ((src (slice u8)) (p i64) (hi i64)) -> i64
  (if (>= p hi) (return -1))
  (let* ((c i64 (at src p)) (q i64 p))
    (cond
      ((= (call-leaf dig-p c) 1)
       (progn
         (while (and (< q hi) (= (call-leaf dig-p (at src q)) 1)) (set! q (+ q 1)))
         (if (or (>= q hi) (!= (at src q) 46)) (return -1))
         (set! q (+ q 1))))
      ((or (= c 42) (= c 43) (= c 45)) (set! q (+ p 1)))
      (t (return -1)))
    (if (or (>= q hi) (!= (at src q) 32)) (return -1))
    (while (and (< q hi) (= (at src q) 32)) (set! q (+ q 1)))
    (return q)))

;; One list line as content * 8 + kind, where kind is 0 continuation, 1 child,
;; 2 indented, or 3 for a non-ASCII character where a marker could sit.
;; The upstream patterns use Unicode digits, and no Unicode table crosses, so
;; that last case sends the whole block back to upstream.
(def- item-line ((src (slice u8)) (lo i64) (hi i64) (tab i64)) -> i64
  (let* ((sp i64 0) (p i64 lo))
    (while (and (< p hi) (= (at src p) 32))
      (set! p (+ p 1))
      (set! sp (+ sp 1)))
    (if (and (< p hi) (< sp (* tab 2)) (>= (at src p) 128)) (return 3))
    (let ((content i64 (call-leaf marker-end src p hi)))
      (if (< content 0) (return (* lo 8)))
      (cond
        ((< sp tab) (return (+ (* content 8) 1)))
        ((< sp (* tab 2)) (return (+ (* lo 8) 2)))
        (t (return (* lo 8)))))))

;; Closes one list item record at pos, backpatching its text length and
;; adding the ordered-list start number to the first record only.
(def- item-close ((src (slice u8)) (out (slice u8 mut)) (pos i64) (lenpos i64)
                  (cnt i64) (slo i64) (shi i64) (writing i64)) -> i64
  (if (!= writing 0) (put-u64! out lenpos (- pos (+ lenpos 8))))
  (if (and (= cnt 1) (>= slo 0))
    (progn
      (if (!= writing 0)
        (progn (put-u64! out pos 1) (put-u64! out (+ pos 8) (- shi slo))))
      (return (call-leaf put-maybe out (+ pos 16) src slo shi writing))))
  (if (!= writing 0) (put-u64! out pos 0))
  (return (+ pos 8)))

;; One get_items pass, or -1 for a block upstream should keep: a Unicode
;; marker candidate, no first item, or an ordered list opening with a bullet.
(def- items-pass ((src (slice u8)) (tab i64) (ol i64) (out (slice u8 mut))
                  (writing i64)) -> i64
  (let* ((n i64 (len src)) (i i64 0) (pos i64 8) (cnt i64 0) (indented i64 0)
         (lenpos i64 0) (lines i64 0) (slo i64 -1) (shi i64 -1) (done i64 0))
    (while (= done 0)
      (let* ((lo i64 i) (hi i64 (call-leaf line-end src i))
             (packed i64 (call-leaf item-line src lo hi tab))
             (kind i64 (bit-and packed 7)) (content i64 (/ packed 8)) (fresh i64 0))
        (if (= kind 3) (return -1))
        (if (= cnt 0)
          (if (!= kind 1)
            (return -1)
            (progn
              (set! fresh 1)
              (if (!= ol 0)
                (let ((p i64 lo))
                  (while (and (< p hi) (= (at src p) 32)) (set! p (+ p 1)))
                  (if (or (>= p hi) (= (call-leaf dig-p (at src p)) 0)) (return -1))
                  (set! slo p)
                  (while (and (< p hi) (= (call-leaf dig-p (at src p)) 1)) (set! p (+ p 1)))
                  (set! shi p)))))
          (if (or (= kind 1) (and (= kind 2) (= indented 0))) (set! fresh 1)))
        (if (!= fresh 0)
          (progn
            (if (> cnt 0)
              (set! pos (call-leaf item-close src out pos lenpos cnt slo shi writing)))
            (set! cnt (+ cnt 1))
            (set! indented (if (= kind 2) 1 0))
            (set! lenpos pos)
            (set! pos (+ pos 8))
            (set! lines 0)))
        (if (> lines 0)
          (progn
            (if (!= writing 0) (put! out pos 10))
            (set! pos (+ pos 1))))
        (set! pos (call-leaf put-maybe out pos src content hi writing))
        (set! lines (+ lines 1))
        (if (< hi n) (set! i (+ hi 1)) (set! done 1))))
    (set! pos (call-leaf item-close src out pos lenpos cnt slo shi writing))
    (if (!= writing 0) (put-u64! out 0 cnt))
    (return pos)))

;; Wave 1: OListProcessor.get_items as a record list. The ABI has no record
;; holding a list beside a scalar, so STARTSWITH rides on the first item and
;; the shim assigns it; an empty list means upstream keeps the block.
(def get_items ((src (slice u8)) (tab i64) (ol i64) (out (slice u8 mut))) -> i64
  (let ((need i64 (call-leaf items-pass src tab ol out 0)))
    (if (< need 0)
      (progn
        (if (> 8 (len out)) (return 8))
        (put-u64! out 0 0)
        (return 8)))
    (if (> need (len out)) (return need))
    (return (call-leaf items-pass src tab ol out 1))))

;; Returns 1 for a byte an attribute word may hold: not a space, equals, or brace.
(def- attr-word-p ((c i64)) -> i64
  (if (or (= c 32) (= c 61) (= c 125)) (return 0))
  (return 1))

;; End of the attribute word starting at i.
(def- attr-word-end ((src (slice u8)) (i i64)) -> i64
  (let ((j i64 i))
    (while (and (< j (len src)) (= (call-leaf attr-word-p (at src j)) 1))
      (set! j (+ j 1)))
    (return j)))

;; Writes one Attr record at pos. Key and value spans use -1 for an absent
;; value, while key kind 1 is the literal id a hash word produces.
(def- attr-record ((src (slice u8)) (out (slice u8 mut)) (pos i64) (klo i64)
                   (khi i64) (vlo i64) (vhi i64) (kind i64) (writing i64)) -> i64
  (let ((o i64 pos))
    (if (< klo 0)
      (progn
        (if (!= writing 0) (put-u64! out o 0))
        (set! o (+ o 8)))
      (progn
        (if (!= writing 0)
          (progn
            (put-u64! out o 1)
            (put-u64! out (+ o 8) (if (= khi -2) 2 (- khi klo)))
            (if (= khi -2)
              (progn (put! out (+ o 16) 105) (put! out (+ o 17) 100)))))
        (set! o (if (= khi -2) (+ o 18)
                   (call-leaf put-maybe out (+ o 16) src klo khi writing)))))
    (if (< vlo 0)
      (progn
        (if (!= writing 0) (put-u64! out o 0))
        (set! o (+ o 8)))
      (progn
        (if (!= writing 0)
          (progn (put-u64! out o 1) (put-u64! out (+ o 8) (- vhi vlo))))
        (set! o (call-leaf put-maybe out (+ o 16) src vlo vhi writing))))
    (if (!= writing 0) (put-u64! out o kind))
    (return (+ o 8))))

;; One re.Scanner pass for the attribute list, with its four handlers inside.
;; The final record has no key and carries the remainder from its first brace.
(def- attrs-pass ((src (slice u8)) (out (slice u8 mut)) (writing i64)) -> i64
  (let* ((n i64 (len src))
         (i i64 0)
         (pos i64 8)
         (cnt i64 0)
         (rem i64 -1))
    (while (and (< i n) (< rem 0))
      (let ((c i64 (at src i)))
        (cond
          ((= c 32) (set! i (+ i 1)))
          ((= (call-leaf attr-word-p c) 0) (set! rem i))
          (t
           (let* ((lo i64 i)
                  (khi i64 (call-leaf attr-word-end src i))
                  (vlo i64 -1)
                  (vhi i64 -1)
                  (kind i64 0)
                  (klo i64 lo)
                  (kend i64 khi)
                  (tok i64 khi)
                  (quoted i64 0))
             (if (and (< khi n) (= (at src khi) 61) (< (+ khi 1) n)
                      (or (= (at src (+ khi 1)) 34) (= (at src (+ khi 1)) 39)))
               (let* ((q i64 (at src (+ khi 1))) (j i64 (+ khi 2)))
                 (while (and (< j n) (!= (at src j) 10) (!= (at src j) q))
                   (set! j (+ j 1)))
                 (if (and (< j n) (= (at src j) q))
                   (progn
                     (set! quoted 1)
                     (set! vlo (+ khi 2))
                     (set! vhi j)
                     (set! tok (+ j 1))))))
             (if (= quoted 0)
               (cond
                 ((and (< khi n) (= (at src khi) 61)
                       (> (call-leaf attr-word-end src (+ khi 1)) (+ khi 1)))
                  (progn
                    (set! kind 1)
                    (set! vlo (+ khi 1))
                    (set! vhi (call-leaf attr-word-end src vlo))
                    (set! tok vhi)))
                 ((= (at src lo) 46)
                  (progn (set! kend (+ lo 1)) (set! vlo (+ lo 1)) (set! vhi khi)))
                 ((= (at src lo) 35)
                  (progn (set! kend -2) (set! vlo (+ lo 1)) (set! vhi khi)))
                 (t (set! kind kind))))
             (set! pos (call-leaf attr-record src out pos klo kend vlo vhi kind writing))
             (set! cnt (+ cnt 1))
             (set! i tok))))))
    (if (< rem 0) (set! rem n))
    (let ((j i64 rem))
      (while (and (< j n) (!= (at src j) 125)) (set! j (+ j 1)))
      (set! pos (call-leaf attr-record src out pos -1 -1 (if (< j n) j n) n 2 writing)))
    (if (!= writing 0) (put-u64! out 0 (+ cnt 1)))
    (return pos)))

;; Wave 1: get_attrs_and_remainder with _handle_double_quote,
;; _handle_single_quote, _handle_key_value, and _handle_word absorbed, so the
;; scanner and its handlers cross once for the whole attribute string. Kind 1
;; keeps upstream's list where the other handlers return tuples.
(def attrs_and_remainder ((src (slice u8)) (out (slice u8 mut))) -> i64
  (let ((need i64 (call-leaf attrs-pass src out 0)))
    (if (> need (len out)) (return need))
    (return (call-leaf attrs-pass src out 1))))

;; Little-endian i64 at tape[off..off+8).
(def- tape-word ((tape (slice u8)) (off i64)) -> i64
  (let ((v i64 0) (i i64 0))
    (while (< i 8)
      (set! v (bit-or v (shl (at tape (+ off i)) (* i 8))))
      (set! i (+ i 1)))
    (return v)))

;; End of a length-prefixed string starting at pos in a tape.
(def- tape-str-end ((tape (slice u8)) (pos i64)) -> i64
  (return (+ (+ pos 8) (call-leaf tape-word tape pos))))

;; Position of group idx in a match tape, or -1 when there is no such group.
(def- group-at ((tape (slice u8)) (idx i64)) -> i64
  (if (= (call-leaf tape-word tape 0) 0) (return -1))
  (if (or (< idx 0) (>= idx (call-leaf tape-word tape 24))) (return -1))
  (let ((pos i64 32) (i i64 0))
    (while (< i idx)
      (let* ((ne i64 (call-leaf tape-str-end tape (+ pos 16)))
             (tl i64 (call-leaf tape-word tape ne)))
        (set! pos (+ (+ ne 8) (if (< tl 0) 0 tl)))
        (set! i (+ i 1))))
    (return pos)))

;; Text position and length of the group at pos, packed as lo * 2^32 + len,
;; or -1 when the group did not participate. Tape positions fit comfortably.
(def- group-text ((tape (slice u8)) (pos i64)) -> i64
  (let* ((ne i64 (call-leaf tape-str-end tape (+ pos 16)))
         (tl i64 (call-leaf tape-word tape ne)))
    (if (< tl 0) (return -1))
    (return (+ (* (+ ne 8) 4294967296) tl))))

;; Writes an optional span of tape at o, where packed -1 means absent.
(def- put-opt-span ((tape (slice u8)) (out (slice u8 mut)) (o i64) (packed i64)) -> i64
  (if (< packed 0)
    (progn (put-u64! out o 0) (return (+ o 8))))
  (let* ((lo i64 (/ packed 4294967296)) (tl i64 (- packed (* lo 4294967296))))
    (put-u64! out o 1)
    (put-u64! out (+ o 8) tl)
    (return (call-leaf put-span out (+ o 16) tape lo (+ lo tl)))))

;; Size of an optional span, for the retry protocol.
(def- opt-span-size ((packed i64)) -> i64
  (if (< packed 0) (return 8))
  (let ((lo i64 (/ packed 4294967296)))
    (return (+ 16 (- packed (* lo 4294967296))))))

;; Writes ok, an optional text, and a span: the handleMatch record shape.
;; A false ok sends the call back to upstream, which raises its own error.
(def- handle-record ((tape (slice u8)) (out (slice u8 mut)) (ok i64) (packed i64)
                     (lo i64) (hi i64)) -> i64
  (let ((need i64 (+ (+ 8 (call-leaf opt-span-size packed)) 16)))
    (if (> need (len out)) (return need))
    (put-u64! out 0 ok)
    (let ((o i64 (call-leaf put-opt-span tape out 8 packed)))
      (put-u64! out o lo)
      (put-u64! out (+ o 8) hi)
      (return need))))

;; Wave 1: SimpleTextInlineProcessor.handleMatch. The host ran its own
;; pattern, replaceable as ever, and the tape carries group 1 and the span.
(def simple_text_inline ((tape (slice u8)) (out (slice u8 mut))) -> i64
  (let* ((g0 i64 (call-leaf group-at tape 0)) (g1 i64 (call-leaf group-at tape 1)))
    (if (or (< g0 0) (< g1 0))
      (return (call-leaf handle-record tape out 0 -1 -1 -1)))
    (return (call-leaf handle-record tape out 1 (call-leaf group-text tape g1)
                       (call-leaf tape-word tape g0) (call-leaf tape-word tape (+ g0 8))))))

;; Wave 0: SimpleTextPattern.handleMatch, group 2 of a host match.
(def simple_text_pattern ((tape (slice u8)) (out (slice u8 mut))) -> i64
  (let ((g i64 (call-leaf group-at tape 2)))
    (if (< g 0) (return (call-leaf handle-record tape out 0 -1 -1 -1)))
    (return (call-leaf handle-record tape out 1 (call-leaf group-text tape g) -1 -1))))

;; Returns 1 when tape[lo..lo+tl) equals one string in a string list.
(def- list-has-span ((tape (slice u8)) (lo i64) (tl i64) (list (slice u8))
                     (offs (ptr i64)) (noffs i64)) -> i64
  (let ((k i64 0))
    (while (< k (- noffs 1))
      (let* ((a i64 (ptr-load-i64 offs k)) (b i64 (ptr-load-i64 offs (+ k 1))))
        (if (= (- b a) tl)
          (let ((j i64 0) (same i64 1))
            (while (< j tl)
              (if (!= (at tape (+ lo j)) (at list (+ a j))) (set! same 0))
              (set! j (+ j 1)))
            (if (= same 1) (return 1)))))
      (set! k (+ k 1)))
    (return 0)))

;; Decimal digit count of a nonnegative value.
(def- dec-len ((v i64)) -> i64
  (let* ((n i64 1) (x i64 v))
    (while (>= x 10)
      (set! x (/ x 10))
      (set! n (+ n 1)))
    (return n)))

;; Wave 1: EscapeInlineProcessor.handleMatch. ESCAPED_CHARS crosses as a
;; string list on every call, because extensions append to it and the ABI has
;; no receiver to remember it by. That cost is part of the measurement.
(def escape_inline ((tape (slice u8)) (list (slice u8)) (offs (ptr i64)) (noffs i64)
                    (out (slice u8 mut))) -> i64
  (let* ((g0 i64 (call-leaf group-at tape 0)) (g1 i64 (call-leaf group-at tape 1)))
    (if (or (< g0 0) (< g1 0))
      (return (call-leaf handle-record tape out 0 -1 -1 -1)))
    (let* ((packed i64 (call-leaf group-text tape g1))
           (lo i64 (call-leaf tape-word tape g0)) (hi i64 (call-leaf tape-word tape (+ g0 8))))
      (if (< packed 0) (return (call-leaf handle-record tape out 1 -1 lo hi)))
      (let* ((tlo i64 (/ packed 4294967296)) (tl i64 (- packed (* tlo 4294967296))))
        (if (= (call-leaf list-has-span tape tlo tl list offs noffs) 0)
          (return (call-leaf handle-record tape out 1 -1 lo hi)))
        (let* ((d i64 (if (> tl 0) (call-leaf decode-cp tape tlo) 0)) (cp i64 (/ d 8)))
          (if (or (= tl 0) (!= (bit-and d 7) tl))
            (return (call-leaf handle-record tape out 0 -1 -1 -1)))
          (let* ((tl2 i64 (+ 2 (call-leaf dec-len cp))) (need i64 (+ 40 tl2)))
            (if (> need (len out)) (return need))
            (put-u64! out 0 1)
            (put-u64! out 8 1)
            (put-u64! out 16 tl2)
            (put! out 24 2)
            (let ((o i64 (call-leaf put-dec out 25 cp)))
              (put! out o 3)
              (put-u64! out (+ o 1) lo)
              (put-u64! out (+ o 9) hi)
              (return need))))))))

;; Writes cp as UTF-8 at o and returns the new o. Callers exclude surrogates.
(def- put-cp ((out (slice u8 mut)) (o i64) (cp i64)) -> i64
  (cond
    ((< cp 128)
     (progn (put! out o cp) (return (+ o 1))))
    ((< cp 2048)
     (progn
       (put! out o (bit-or 192 (shr cp 6)))
       (put! out (+ o 1) (bit-or 128 (bit-and cp 63)))
       (return (+ o 2))))
    ((< cp 65536)
     (progn
       (put! out o (bit-or 224 (shr cp 12)))
       (put! out (+ o 1) (bit-or 128 (bit-and (shr cp 6) 63)))
       (put! out (+ o 2) (bit-or 128 (bit-and cp 63)))
       (return (+ o 3))))
    (t
     (progn
       (put! out o (bit-or 240 (shr cp 18)))
       (put! out (+ o 1) (bit-or 128 (bit-and (shr cp 12) 63)))
       (put! out (+ o 2) (bit-or 128 (bit-and (shr cp 6) 63)))
       (put! out (+ o 3) (bit-or 128 (bit-and cp 63)))
       (return (+ o 4))))))

;; Wave 1: UnescapeTreeprocessor._unescape and the deprecated
;; UnescapePostprocessor.unescape, chr(int(group 1)) on a host match.
;; Unicode digits, surrogates, and values chr rejects go back to upstream.
(def unescape_match ((tape (slice u8)) (out (slice u8 mut))) -> i64
  (let ((g i64 (call-leaf group-at tape 1)))
    (if (< g 0) (return (call-leaf handle-record tape out 0 -1 -1 -1)))
    (let ((packed i64 (call-leaf group-text tape g)))
      (if (< packed 0) (return (call-leaf handle-record tape out 0 -1 -1 -1)))
      (let* ((lo i64 (/ packed 4294967296)) (tl i64 (- packed (* lo 4294967296)))
             (v i64 0) (j i64 0))
        (if (= tl 0) (return (call-leaf handle-record tape out 0 -1 -1 -1)))
        (while (< j tl)
          (let ((c i64 (at tape (+ lo j))))
            (if (= (call-leaf dig-p c) 0)
              (return (call-leaf handle-record tape out 0 -1 -1 -1)))
            (if (<= v 1114111) (set! v (+ (* v 10) (- c 48))))
            (set! j (+ j 1))))
        (if (or (> v 1114111) (and (>= v 55296) (<= v 57343)))
          (return (call-leaf handle-record tape out 0 -1 -1 -1)))
        (if (> 44 (len out)) (return 44))
        (put-u64! out 0 1)
        (put-u64! out 8 1)
        (let ((o i64 (call-leaf put-cp out 24 v)))
          (put-u64! out 16 (- o 24))
          (put-u64! out o -1)
          (put-u64! out (+ o 8) -1)
          (return (+ o 16)))))))

;; Wave 1 codepoint node: InlineProcessor.__findPlaceholder. The shim runs
;; the stored pattern from the codepoint index, so a replaced pattern still
;; works, and the tape carries group 1 plus the codepoint end.
(def find_placeholder ((tape (slice u8)) (index i64) (out (slice u8 mut))) -> i64
  (if (= (call-leaf tape-word tape 0) 0)
    (return (call-leaf handle-record tape out 1 -1 (+ index 1) -1)))
  (let* ((g0 i64 (call-leaf group-at tape 0)) (g1 i64 (call-leaf group-at tape 1)))
    (if (or (< g0 0) (< g1 0))
      (return (call-leaf handle-record tape out 0 -1 -1 -1)))
    (return (call-leaf handle-record tape out 1 (call-leaf group-text tape g1)
                       (call-leaf tape-word tape (+ g0 8)) -1))))

;; Wave 1 codepoint node: DelimiterProcessor.is_break over a substring range.
;; The range is one placeholder, so Python slices a few codepoints rather
;; than a document suffix, and the break ids cross as a string list.
(def is_break ((src (slice u8)) (base i64) (hlen i64) (list (slice u8))
               (offs (ptr i64)) (noffs i64)) -> i64
  (let ((n i64 (len src)))
    (if (or (< n 9) (!= (at src 0) 2) (!= (at src 1) 107) (!= (at src 2) 108)
            (!= (at src 3) 122) (!= (at src 4) 122) (!= (at src 5) 119)
            (!= (at src 6) 120) (!= (at src 7) 104) (!= (at src 8) 58))
      (return 0))
    (let ((hi i64 9))
      (if (> hlen 10)
        (let ((w i64 1))
          (while (= (bit-and (at src (- n w)) 192) 128) (set! w (+ w 1)))
          (set! hi (- n w))))
      (return (call-leaf list-has-span src 9 (- hi 9) list offs noffs)))))

;; Wave 0: InlineProcessor.__makePlaceholder as a pair. The type argument is
;; unused upstream, and the shim supplies len(stashed_nodes).
(def make_placeholder ((count i64) (out (slice u8 mut))) -> i64
  (let* ((digits i64 (call-leaf dec-len count))
         (idlen i64 (if (< digits 4) 4 digits))
         (need i64 (+ 26 (* idlen 2))))
    (if (> need (len out)) (return need))
    (put-u64! out 0 (+ idlen 10))
    (put-u64! out 8 idlen)
    (put! out 16 2)
    (call-leaf put-4 out 17 107 108 122 122)
    (call-leaf put-4 out 21 119 120 104 58)
    (let ((k i64 digits))
      (while (< k idlen)
        (put! out (+ 25 (- k digits)) 48)
        (put! out (+ (+ 26 idlen) (- k digits)) 48)
        (set! k (+ k 1))))
    (call-leaf put-dec out (+ 25 (- idlen digits)) count)
    (put! out (+ 25 idlen) 3)
    (call-leaf put-dec out (+ (+ 26 idlen) (- idlen digits)) count)
    (return need)))
