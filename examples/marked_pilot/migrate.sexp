(migrate-slice
  (name "marked_native")
  (target node)
  (mode alien-s)
  (source "marked_helpers.als")
  (host-module "marked_native")
  (fallback-env "MARKED_PILOT_FALLBACK")
  (opt "-O2")
  (verify-ir t)
  (exports
    (fn "is_ascii_alphanumeric"
      (c-name "is_ascii_alphanumeric")
      (params (code i64))
      (return bool))
    (fn "can_pair_runs"
      (c-name "can_pair_runs")
      (params (open_length i64) (close_length i64))
      (return bool))
    (fn "count_unmatched_closing"
      (c-name "count_unmatched_closing")
      (params (link str) (end i64) (opening str) (closing str))
      (return i64))
    (fn "find_autolink_end"
      (c-name "find_autolink_end")
      (params (link str))
      (return i64))
    (fn "find_closing_bracket"
      (c-name "find_closing_bracket")
      (params (src str) (b str))
      (return i64))
    (fn "backtick_run_length"
      (c-name "backtick_run_length")
      (params (src str) (pos i64))
      (return i64))
    (fn "expand_tabs"
      (c-name "expand_tabs")
      (params (line str) (indent i64))
      (return str-out))
    (fn "rtrim_ascii"
      (c-name "rtrim_ascii")
      (params (src str) (c str))
      (return str-out))
    (fn "trim_trailing_space_tab_newline"
      (c-name "trim_trailing_space_tab_newline")
      (params (src str))
      (return str-out))
    (fn "trim_trailing_blank_lines"
      (c-name "trim_trailing_blank_lines")
      (params (src str))
      (return str-out))
    (fn "dedent_columns"
      (c-name "dedent_columns")
      (params (line str) (indent i64))
      (return str-out))
    (fn "first_line"
      (c-name "first_line")
      (params (src str))
      (return str-out))
    (fn "escape_html_entities"
      (c-name "escape_html_entities")
      (params (html str) (encode bool))
      (return str-out))
    (fn "decode_numeric_character_references"
      (c-name "decode_numeric_character_references")
      (params (text str))
      (return str-out))
    (fn "first_line_range"
      (c-name "first_line_range")
      (params (src substr) (complete bool))
      (return (optional str)))
    (fn "backtick_run_range"
      (c-name "backtick_run_range")
      (params (src substr) (complete bool))
      (return i64))
    (fn "find_code_closer_range"
      (c-name "find_code_closer_range")
      (params (src substr) (length i64) (complete bool))
      (return i64))
    (fn "count_unmatched_range"
      (c-name "count_unmatched_range")
      (params (link substr) (opening str) (closing str))
      (return i64))
    (fn "closes_fence"
      (c-name "closes_fence")
      (params (m match) (fence str))
      (return (optional bool)))
    (fn "is_list_text"
      (c-name "is_list_text")
      (params (m match) (lazy (optional bool)))
      (return (optional bool)))
    (fn "is_ordered_text"
      (c-name "is_ordered_text")
      (params (a match) (b match))
      (return bool))
    (fn "expand_indent"
      (c-name "expand_indent")
      (params (m match) (line str) (column i64))
      (return str-out))
    (fn "space_token"
      (c-name "space_token")
      (params (m match))
      (return (optional (record RawToken (type str) (raw str)))))
    (fn "hr_token"
      (c-name "hr_token")
      (params (m match))
      (return (optional (record RawToken (type str) (raw str)))))
    (fn "br_token"
      (c-name "br_token")
      (params (m match))
      (return (optional (record RawToken (type str) (raw str)))))
    (fn "escape_token"
      (c-name "escape_token")
      (params (m match))
      (return (optional (record EscapeToken (type str) (raw str) (text (optional str))))))
    (fn "text_token"
      (c-name "text_token")
      (params (m match) (escaped bool))
      (return (optional (record TextToken (type str) (raw str) (text str) (escaped bool)))))
    (fn "codespan_token"
      (c-name "codespan_token")
      (params (m match))
      (return (optional (record CodespanToken (type str) (raw str) (text str)))))
    (fn "render_codespan"
      (c-name "render_codespan")
      (params (tok (record Codespan (text str))))
      (return str-out))
    (fn "render_checkbox"
      (c-name "render_checkbox")
      (params (tok (record Checkbox (checked bool))))
      (return str-out))
    (fn "render_tablerow"
      (c-name "render_tablerow")
      (params (tok (record TableRow (text str))))
      (return str-out))
    (fn "split_cells"
      (c-name "split_cells")
      (params (row str) (count (optional i64)))
      (return str-list-out))
    (fn "scan_closers"
      (c-name "scan_closers")
      (params (src str))
      (return (record Closers (star i64) (under i64) (del i64))))
    (fn "closer_runs"
      (c-name "closer_runs")
      (params (src str))
      (return (record-list CloserRun (delim i64) (start i64) (suffix i64))))))
