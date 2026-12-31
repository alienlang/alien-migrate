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
      (return str-out))))
