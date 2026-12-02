///|
fn Parser::cast_target(
  self : Parser,
  token : Token,
  value : Node,
) -> Node raise ExpressionError {
  self.take(Reserved(As))
  let type_token = self.advance()
  let name = match type_token.kind {
    Word(name) => name.to_lower()
    _ => raise SyntaxFailure(type_token.start, type_token.end)
  }
  if !["number", "int64", "string", "boolean", "timestamp", "decimal"].contains(
      name,
    ) {
    raise SyntaxFailure(type_token.start, type_token.end)
  }
  let fields = [("type", self.node(@map.String(name)))]
  if name == "decimal" {
    self.take(Punctuation(OpenParen))
    let numbers = []
    for field in ["precision", "scale"] {
      let next = self.advance()
      let number = match next.kind {
        NumberLiteral(spelling~, value~) if spelling.iter().all(digit) => value
        _ => raise InvalidArguments(next.start, next.end)
      }
      numbers.push(number)
      fields.push((field, self.node(@map.Number(number))))
      if field == "precision" {
        self.take(Punctuation(Comma))
      }
    }
    self.take(Punctuation(CloseParen))
    if numbers[0] < 1.0 ||
      numbers[0] > 38.0 ||
      numbers[1] < 0.0 ||
      numbers[1] > numbers[0] {
      raise InvalidArguments(token.start, token.end)
    }
  }
  self.take(Punctuation(CloseParen))
  self.form(
    "cast",
    self.object([("value", value), ("target", self.object(fields))]),
  )
}

///|
fn Parser::call(
  self : Parser,
  name : String,
  args : Array[Node],
  token : Token,
) -> Node raise ExpressionError {
  let (minimum, maximum) = match name {
    "current_timestamp" | "current_date" => (0, 0)
    "byte_length"
    | "octet_length"
    | "farm_fingerprint"
    | "sha256"
    | "unicode"
    | "chr"
    | "reverse"
    | "len"
    | "array_length"
    | "unix_seconds"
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
    | "to_number"
    | "to_string"
    | "to_boolean"
    | "to_timestamp"
    | "negate"
    | "try_number"
    | "nfkc"
    | "case_fold" => (1, 1)
    "try_timestamp" | "trim" | "ltrim" | "rtrim" | "round" | "trunc" | "log" =>
      (1, 2)
    "repeat"
    | "left"
    | "right"
    | "contains"
    | "pow"
    | "power"
    | "atan2"
    | "strpos"
    | "starts_with"
    | "ends_with"
    | "safe_div"
    | "safe_divide"
    | "safe_add"
    | "safe_subtract"
    | "safe_multiply"
    | "nullif"
    | "utf8_truncate"
    | "parse_timestamp"
    | "format_timestamp"
    | "array_offset"
    | "array_safe_offset" => (2, 2)
    "translate"
    | "replace"
    | "if"
    | "date_trunc"
    | "date_add"
    | "timestamp_add"
    | "timestamp_sub"
    | "date_interval_add"
    | "date_boundary_diff"
    | "date_boundary_trunc"
    | "date_diff"
    | "to_decimal"
    | "try_decimal"
    | "split_part"
    | "vector_score" => if name == "date_trunc" { (2, 2) } else { (3, 3) }
    "instr" => (2, 4)
    "split" | "to_json_string" | "json_value" => (1, 2)
    "substring" | "lpad" | "rpad" | "array_to_string" => (2, 3)
    "quantize" => (2, 4)
    "decimal_divide" => (3, 5)
    "regex_match" => (2, 3)
    "regex_extract" | "regex_replace" => (3, 4)
    "concat"
    | "concat_strict"
    | "array_concat"
    | "format_strings"
    | "coalesce"
    | "greatest"
    | "least" => (1, self.tokens.length())
    "vector_concat" => (2, self.tokens.length())
    _ => raise UnknownFunction(token.start, token.end)
  }
  if args.length() < minimum || args.length() > maximum {
    raise InvalidArguments(token.start, token.end)
  }
  if name == "quantize" && args.length() != 2 && args.length() != 4 {
    raise InvalidArguments(token.start, token.end)
  }
  if name == "decimal_divide" && args.length() != 3 && args.length() != 5 {
    raise InvalidArguments(token.start, token.end)
  }
  // Normalize only documented aliases after validating their own arity.
  if name == "log" && args.length() == 1 {
    return self.form("ln", args[0])
  }
  let name = if name == "power" {
    "pow"
  } else if name == "octet_length" {
    "byte_length"
  } else {
    name
  }
  if ["to_number", "to_string", "to_boolean", "to_timestamp"].contains(name) {
    return self.form(
      "cast",
      self.object([
        ("value", args[0]),
        (
          "target",
          self.object([("type", self.node(@map.String(name[3:].to_owned())))]),
        ),
      ]),
    )
  }
  if name == "vector_score" {
    let metric = literal_value(args[2])
    if !(metric is Some({ value: @map.String("cosine" | "dot" | "l2"), .. })) {
      raise InvalidArguments(token.start, token.end)
    }
    return self.form(
      name,
      self.object([
        ("left", args[0]),
        ("right", args[1]),
        ("metric", metric.unwrap()),
      ]),
    )
  }
  if ["date_trunc", "date_add", "date_diff"].contains(name) {
    let index = if name == "date_trunc" { 0 } else { 2 }
    if !(literal_value(args[index])
      is Some({ value: @map.String("ms" | "s" | "m" | "h" | "d"), .. })) {
      raise InvalidArguments(token.start, token.end)
    }
  }
  let fields : Array[String] = match name {
    "to_decimal" | "try_decimal" => ["value", "precision", "scale"]
    "quantize" =>
      if args.length() == 2 {
        ["value", "scale"]
      } else {
        ["value", "precision", "scale", "rounding"]
      }
    "decimal_divide" =>
      if args.length() == 3 {
        ["left", "right", "scale"]
      } else {
        ["left", "right", "precision", "scale", "rounding"]
      }
    "array_offset" | "array_safe_offset" => ["value", "index"]
    "split_part" => ["value", "delimiter", "index"]
    "substring" => ["value", "start", "length"]
    "utf8_truncate" => ["value", "max_bytes"]
    "try_number" => ["value"]
    "try_timestamp" =>
      if args.length() == 1 {
        ["value"]
      } else {
        ["value", "pattern"]
      }
    "parse_timestamp" | "format_timestamp" => ["value", "pattern"]
    "regex_match" => ["value", "pattern", "flags"]
    "regex_extract" => ["value", "pattern", "capture", "flags"]
    "regex_replace" => ["value", "pattern", "replacement", "flags"]
    _ => []
  }
  if !fields.is_empty() {
    let body = []
    for i, arg in args {
      let key = fields[i]
      if (name == "quantize" && args.length() == 2 && i == 1) ||
        (name == "decimal_divide" && args.length() == 3 && i == 2) {
        // The adopted public authoring default becomes a complete old body;
        // no structured reader or evaluator guesses omitted fields.
        body.push(("precision", self.node(@map.Number(38.0))))
      }
      if key == "pattern" || key == "delimiter" {
        if !(literal_value(arg) is Some({ value: @map.String(_), .. })) &&
          object_get(arg, "$param") is None {
          raise InvalidArguments(token.start, token.end)
        }
      }
      let value = if ["precision", "scale", "rounding", "flags"].contains(key) {
        let raw = match literal_value(arg) {
          Some(value) => value
          None => raise InvalidArguments(token.start, token.end)
        }
        if key == "precision" || key == "scale" {
          match raw.value {
            @map.Number(value) if value >= -9007199254740991.0 &&
              value <= 9007199254740991.0 &&
              value.trunc() == value => ()
            _ => raise InvalidArguments(token.start, token.end)
          }
        } else if !(raw.value is @map.String(_)) {
          raise InvalidArguments(token.start, token.end)
        }
        raw
      } else {
        arg
      }
      body.push((key, value))
    }
    if name == "quantize" && args.length() == 2 {
      body.push(("rounding", self.node(@map.String("half_even"))))
    }
    if name == "decimal_divide" && args.length() == 3 {
      body.push(("rounding", self.node(@map.String("exact"))))
    }
    if ["to_decimal", "try_decimal", "quantize", "decimal_divide"].contains(
        name,
      ) {
      let offset = if name == "decimal_divide" { 2 } else { 1 }
      match (body[offset].1.value, body[offset + 1].1.value) {
        (@map.Number(precision), @map.Number(scale)) if precision >= 1.0 &&
          precision <= 38.0 &&
          scale >= 0.0 &&
          scale <= precision => ()
        _ => raise InvalidArguments(token.start, token.end)
      }
    }
    if name == "quantize" || name == "decimal_divide" {
      match body[body.length() - 1].1.value {
        @map.String("exact") if name == "decimal_divide" => ()
        @map.String(
          "half_even"
          | "half_up"
          | "toward_zero"
          | "floor"
          | "ceiling",
        ) => ()
        _ => raise InvalidArguments(token.start, token.end)
      }
    }
    if name == "to_decimal" {
      return self.form(
        "cast",
        self.object([
          ("value", args[0]),
          (
            "target",
            self.object([
              ("type", self.node(@map.String("decimal"))),
              ("precision", body[1].1),
              ("scale", body[2].1),
            ]),
          ),
        ]),
      )
    }
    return self.form(name, self.object(body))
  }
  if (minimum == 1 && maximum == 1) ||
    (
      ["trim", "ltrim", "rtrim", "round", "trunc"].contains(name) &&
      args.length() == 1
    ) {
    self.form(name, args[0])
  } else {
    self.arguments(name, args)
  }
}
