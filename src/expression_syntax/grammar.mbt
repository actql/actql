///|
fn parameter_name(name : String) -> Bool {
  let mut first = true
  for ch in name.iter() {
    let letter = (ch >= 'a' && ch <= 'z') ||
      (ch >= 'A' && ch <= 'Z') ||
      ch == '_'
    if !(letter || (!first && ch >= '0' && ch <= '9')) {
      return false
    }
    first = false
  }
  !first
}

///|
fn field_name(name : String) -> Bool {
  if name == "__cid" || name.has_prefix("__actql_") {
    return false
  }
  let mut nonblank = false
  for ch in name.iter() {
    let cp = ch.to_int()
    if ch == '.' {
      return false
    }
    if !(cp >= 0x2000 && cp <= 0x200a) &&
      ![
        9, 10, 11, 12, 13, 32, 0xa0, 0x1680, 0x2028, 0x2029, 0x202f, 0x205f, 0x3000,
        0xfeff,
      ].contains(cp) {
      nonblank = true
    }
  }
  nonblank
}

///|
/// Whether the admitted syntax stores a single expression directly as its body.
pub fn has_direct_unary_operand(tag : String) -> Bool {
  match tag {
    "negate"
    | "not"
    | "is_null"
    | "not_null"
    | "is_true"
    | "is_false"
    | "is_unknown"
    | "len"
    | "array_length"
    | "unix_seconds"
    | "byte_length"
    | "farm_fingerprint"
    | "sha256"
    | "unicode"
    | "chr"
    | "reverse"
    | "sqrt"
    | "cbrt"
    | "sin"
    | "cos"
    | "tan"
    | "asin"
    | "acos"
    | "atan"
    | "sinh"
    | "cosh"
    | "tanh"
    | "asinh"
    | "acosh"
    | "atanh"
    | "exp"
    | "ln"
    | "log10"
    | "abs"
    | "sign"
    | "safe_negate"
    | "floor"
    | "lower"
    | "upper"
    | "nfkc"
    | "case_fold" => true
    _ => false
  }
}

///|
fn expression_role(
  tag : String,
  cursor : @decode.Cursor,
  origin : Origin,
) -> Role raise Stop {
  match tag {
    "field" | "$param" | "literal" | "date_literal" | "template" => Data
    "to_number" | "to_string" | "to_boolean" | "to_timestamp" => Expr
    tag if has_direct_unary_operand(tag) => Expr
    "trim" | "ltrim" | "rtrim" | "round" | "trunc" => {
      let body = decoded(
        @decode.required(decoded(@decode.open_object(cursor), origin), tag),
        origin,
      )
      if @decode.array_length(body) is Some(_) {
        Arguments(tag)
      } else {
        Expr
      }
    }
    "add"
    | "subtract"
    | "multiply"
    | "divide"
    | "modulo"
    | "exact_modulo"
    | "integer_divide"
    | "pow"
    | "atan2"
    | "log"
    | "eq"
    | "neq"
    | "lt"
    | "lte"
    | "gt"
    | "gte"
    | "in"
    | "not_in"
    | "like"
    | "is_distinct_from"
    | "nullif"
    | "and"
    | "or"
    | "concat_strict"
    | "coalesce"
    | "greatest"
    | "least"
    | "if"
    | "between"
    | "contains"
    | "strpos"
    | "starts_with"
    | "ends_with"
    | "safe_div"
    | "safe_divide"
    | "safe_add"
    | "safe_subtract"
    | "safe_multiply"
    | "replace"
    | "repeat"
    | "translate"
    | "instr"
    | "left"
    | "right"
    | "lpad"
    | "rpad"
    | "concat"
    | "date_trunc"
    | "date_boundary_trunc"
    | "timestamp_trunc"
    | "extract_timestamp"
    | "date_add"
    | "date_interval_add"
    | "date_boundary_diff"
    | "timestamp_add"
    | "timestamp_sub"
    | "date_diff"
    | "make_date"
    | "timestamp_diff"
    | "array"
    | "split"
    | "generate_array"
    | "array_to_string"
    | "format_strings"
    | "to_json_string"
    | "json_value"
    | "array_concat"
    | "vector_concat"
    | "current_timestamp"
    | "current_date" => Arguments(tag)
    "to_decimal"
    | "typed_literal"
    | "join_field"
    | "cast"
    | "property"
    | "subscript"
    | "array_offset"
    | "array_safe_offset"
    | "empty_array"
    | "case"
    | "try_decimal"
    | "quantize"
    | "decimal_divide"
    | "split_part"
    | "substring"
    | "utf8_truncate"
    | "try_number"
    | "parse_timestamp"
    | "try_timestamp"
    | "format_timestamp"
    | "regex_match"
    | "regex_extract"
    | "regex_replace"
    | "vector_score" => Body(tag)
    "object" => ObjectFields
    _ => invalid(cursor, origin, UnknownTag(tag))
  }
}

///|
fn arity(
  tag : String,
  size : Int32,
  cursor : @decode.Cursor,
  origin : Origin,
) -> Unit raise Stop {
  let valid = match tag {
    "current_timestamp" | "current_date" => size == 0
    "array" => true
    "instr" => size >= 2 && size <= 4
    "translate" => size == 3
    "split" => size == 1 || size == 2
    "generate_array" | "array_to_string" => size == 2 || size == 3
    "to_json_string" | "json_value" => size == 1 || size == 2
    "lpad" | "rpad" => size == 2 || size == 3
    "and"
    | "or"
    | "concat_strict"
    | "coalesce"
    | "concat"
    | "array_concat"
    | "format_strings"
    | "greatest"
    | "least" => size >= 1
    "vector_concat" => size >= 2
    "if"
    | "between"
    | "replace"
    | "date_add"
    | "date_interval_add"
    | "date_boundary_diff"
    | "date_diff"
    | "make_date"
    | "timestamp_diff"
    | "timestamp_add"
    | "timestamp_sub" => size == 3
    _ => size == 2
  }
  if !valid {
    invalid(cursor, origin, InvalidArguments)
  }
}

///|
fn body_fields(tag : String) -> (Array[String], Array[String]) {
  let required = match tag {
    "typed_literal" => ["type", "value"]
    "to_decimal" | "try_decimal" => ["value", "precision", "scale"]
    "quantize" => ["value", "precision", "scale", "rounding"]
    "decimal_divide" => ["left", "right", "precision", "scale", "rounding"]
    "join_field" => ["side", "name"]
    "cast" => ["value", "target"]
    "property" => ["value", "name"]
    "subscript" | "array_offset" | "array_safe_offset" => ["value", "index"]
    "empty_array" => ["items"]
    "case" => ["when"]
    "split_part" => ["value", "delimiter", "index"]
    "substring" => ["value", "start"]
    "utf8_truncate" => ["value", "max_bytes"]
    "try_number" => ["value"]
    "try_timestamp" => ["value"]
    "parse_timestamp" | "format_timestamp" | "regex_match" | "regex_extract" =>
      ["value", "pattern"]
    "regex_replace" => ["value", "pattern", "replacement"]
    "vector_score" => ["left", "right", "metric"]
    _ => []
  }
  let allowed = required.copy()
  if tag == "substring" {
    allowed.push("length")
  }
  if tag == "try_timestamp" {
    allowed.push("pattern")
  }
  if tag == "regex_extract" {
    allowed.push("capture")
  }
  if tag == "regex_replace" {
    allowed.push("dialect")
  }
  if tag == "case" {
    allowed.push("else")
    allowed.push("operand")
  }
  if ["regex_match", "regex_extract", "regex_replace"].contains(tag) {
    allowed.push("flags")
  }
  (required, allowed)
}

///|
fn body_role(tag : String, name : String) -> Role {
  match (tag, name) {
    ("typed_literal", _) => Data
    ("cast", "target") => CastTarget
    ("empty_array", "items") => ItemContract
    ("case", "when") => Branches
    ("case", "else" | "operand") => Expr
    ("regex_replace", "dialect") => Data
    (
      _,
      "precision"
      | "scale"
      | "rounding"
      | "side"
      | "name"
      | "flags"
      | "metric",
    ) => Data
    _ => Expr
  }
}

///|
fn closed(
  cursor : @decode.Cursor,
  origin : Origin,
  required : Array[String],
  allowed : Array[String],
) -> @decode.ObjectView raise Stop {
  let view = decoded(@decode.closed_object(cursor, allowed), origin)
  for name in required {
    ignore(decoded(@decode.required(view, name), origin))
  }
  view
}

///|
fn part(value : Node, name : String) -> Node? {
  if value.value is @map.Object(fields) {
    for f in fields {
      if f.key == name {
        return Some(f.value)
      }
    }
  }
  None
}

///|
fn literal(value : Node) -> Node? {
  if value.value is @map.Object(fields) &&
    fields.length() == 1 &&
    fields[0].key == "literal" {
    Some(fields[0].value)
  } else {
    None
  }
}

///|
fn param(value : Node) -> Bool {
  if value.value is @map.Object(fields) {
    fields.length() == 1 && fields[0].key == "$param"
  } else {
    false
  }
}

///|
fn literal_or_param(value : Node) -> Bool {
  param(value) || literal(value) is Some({ value: @map.String(_), .. })
}

///|
fn decimal_fields(
  value : Node,
  cursor : @decode.Cursor,
  origin : Origin,
) -> Unit raise Stop {
  match (part(value, "precision"), part(value, "scale")) {
    (Some({ value: @map.Number(p), .. }), Some({ value: @map.Number(s), .. })) =>
      if p < 1.0 ||
        p > 38.0 ||
        s < 0.0 ||
        s > p ||
        p.trunc() != p ||
        s.trunc() != s {
        invalid(cursor, origin, InvalidArguments)
      }
    _ => invalid(cursor, origin, InvalidArguments)
  }
}

///|
fn template(
  text : String,
  cursor : @decode.Cursor,
  origin : Origin,
) -> Unit raise Stop {
  let chars = text.iter().to_array()
  let mut i = 0
  while i < chars.length() {
    if chars[i] == '{' || chars[i] == '}' {
      let opening = chars[i] == '{'
      if i + 1 < chars.length() && chars[i] == chars[i + 1] {
        i += 2
        continue
      }
      if !opening {
        invalid(cursor, origin, InvalidArguments)
      }
      i += 1
      let name = StringBuilder()
      while i < chars.length() && chars[i] != '}' {
        if chars[i] == '{' {
          invalid(cursor, origin, InvalidArguments)
        }
        name.write_char(chars[i])
        i += 1
      }
      let name = name.to_string()
      canonical(name, cursor, origin)
      let valid = if name.has_prefix("left.") || name.has_prefix("right.") {
        let parts = name.split(".").to_array()
        parts.length() == 2 && field_name(parts[1].to_owned())
      } else {
        field_name(name)
      }
      if i == chars.length() || !valid {
        invalid(cursor, origin, InvalidArguments)
      }
    }
    i += 1
  }
}
