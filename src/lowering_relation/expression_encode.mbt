///|
priv enum ExpressionFrame {
  Expr(Expression)
  Value(@value.Value)
  Expressions(Array[Expression], Int32)
  Values(@value.FrozenArray[@value.Value], Int32)
  Fields(@value.FrozenArray[(String, @value.Value)], Int32)
  Vectors(@value.FrozenArray[Double], Int32)
  EndObject
  Op(String)
  CaseWhen(Array[(Expression, Expression)])
  CaseOperand(Expression)
  Clauses(Array[(Expression, Expression)], Int32)
  ClauseWhen(Expression)
  VectorScoreRest(VectorMetric, Expression)
  ObjectExpressions(Array[(String, Expression)], Int32)
  RegexExtractTail(String?, Expression, Expression)
  PropertyValue(Expression)
  DecimalDivisionRight(Expression, String, Int32, Int32)
  DecimalDivisionTail(String, Int32)
}

///|
fn binary_name(op : BinaryOperator) -> String {
  match op {
    Add => "add"
    Subtract => "subtract"
    Multiply => "multiply"
    Divide => "divide"
    SafeDivide => "safe_divide"
    SafeAdd => "safe_add"
    SafeSubtract => "safe_subtract"
    SafeMultiply => "safe_multiply"
    Modulo => "modulo"
    ExactModulo => "exact_modulo"
    IntegerDivide => "integer_divide"
    Pow => "pow"
    Atan2 => "atan2"
    Log => "log"
    RoundAt => "round"
    TruncAt => "trunc"
    Strpos => "strpos"
    TrimSet => "trim"
    LTrimSet => "ltrim"
    RTrimSet => "rtrim"
    Contains => "contains"
    Like => "like"
    DateTruncate => "date_trunc"
    TimestampTruncate => "timestamp_trunc"
    DateBoundaryTruncate => "date_boundary_trunc"
    ExtractTimestamp => "extract_timestamp"
    DecimalDivide(_) => "decimal_divide"
    Utf8Truncate => "utf8_truncate"
    ParseTimestamp => "parse_timestamp"
    TryPatternedTimestamp => "try_timestamp"
    FormatTimestamp => "format_timestamp"
    RegexMatch => "regex_match"
    StartsWith => "starts_with"
    EndsWith => "ends_with"
    Equal => "eq"
    NotEqual => "neq"
    IsDistinctFrom => "is_distinct_from"
    Less => "lt"
    LessEqual => "lte"
    Greater => "gt"
    GreaterEqual => "gte"
    NullIf => "nullif"
    In => "in"
    NotIn => "not_in"
  }
}

///|
fn decimal_wire(d : @value.DecimalValue) -> String {
  if d.scale == 0 {
    return d.coefficient
  }
  let negative = d.coefficient.has_prefix("-")
  let chars = d.coefficient.to_array()
  let digits = if negative {
    String::from_array(chars[1:])
  } else {
    d.coefficient
  }
  let padded = String::make((d.scale + 1 - digits.length()).max(0), '0') +
    digits
  let chars = padded.to_array()
  let split = chars.length() - d.scale
  (if negative { "-" } else { "" }) +
  String::from_array(chars[:split]) +
  "." +
  String::from_array(chars[split:])
}

///|
/// Emits only the normative expression node, never a Plan or execution permit.
/// The writer owns byte/value-node/depth limits and publishes only on finish.
pub fn emit_expression(
  root : Expression,
  output : @encode.Writer,
) -> Unit raise @encode.EncodeFailure {
  emit_frames([Expr(root)], output)
}

///|
/// Typed wire projection shared by values lowering and runtime measurement.
/// Does not create a canonical identity or re-admit caller-provided values.
pub fn emit_wire_value(
  value : @value.Value,
  output : @encode.Writer,
) -> Unit raise @encode.EncodeFailure {
  emit_frames([Value(value)], output)
}

///|
fn emit_frames(
  pending : Array[ExpressionFrame],
  output : @encode.Writer,
) -> Unit raise @encode.EncodeFailure {
  while pending.pop() is Some(frame) {
    match frame {
      EndObject => @encode.end_object(output)
      Op(name) => {
        @encode.key(output, "op")
        @encode.string_value(output, name)
      }
      Expr(expr) => {
        @encode.begin_object(output)
        @encode.key(output, "body")
        pending.push(EndObject)
        match expr.body {
          CurrentTimestamp | CurrentDate => {
            pending.push(
              Op(
                if expr.body is CurrentDate {
                  "current_date"
                } else {
                  "current_timestamp"
                },
              ),
            )
            @encode.begin_array(output)
            @encode.end_array(output)
          }
          Field(name, _) => {
            pending.push(Op("field"))
            @encode.string_value(output, name)
          }
          Literal(value) => {
            pending.push(
              Op(
                if value.value is @value.JsonData(_) {
                  "typed_literal"
                } else {
                  "literal"
                },
              ),
            )
            pending.push(Value(value.value))
          }
          DateLiteral(value) => {
            pending.push(Op("date_literal"))
            pending.push(Value(value.value))
          }
          TypedNull => {
            pending.push(Op("typed_null"))
            @encode.begin_object(output)
            @encode.key(output, "contract")
            @contract.emit_checked(expr.contract, output)
            @encode.end_object(output)
          }
          Array(children) => {
            pending.push(Op("array"))
            @encode.begin_array(output)
            pending.push(Expressions(children, 0))
          }
          EmptyArray => {
            pending.push(Op("empty_array"))
            @encode.begin_object(output)
            @encode.key(output, "items")
            guard expr.contract.shape is @contract.Array(items, ..) else {
              raise @encode.InvalidStructure
            }
            @contract.emit_checked(items, output)
            @encode.end_object(output)
          }
          Object(fields) => {
            pending.push(Op("object"))
            @encode.begin_object(output)
            pending.push(ObjectExpressions(fields, 0))
          }
          Property(value, name, _) => {
            pending.push(Op("property"))
            @encode.begin_object(output)
            @encode.key(output, "name")
            @encode.string_value(output, name)
            pending.push(EndObject)
            pending.push(PropertyValue(value))
          }
          ArrayOffset(value, index, safe) => {
            pending.push(
              Op(if safe { "array_safe_offset" } else { "array_offset" }),
            )
            @encode.begin_object(output)
            @encode.key(output, "index")
            pending.push(EndObject)
            pending.push(PropertyValue(value))
            pending.push(Expr(index))
          }
          Subscript(value, index) => {
            pending.push(Op("subscript"))
            @encode.begin_object(output)
            @encode.key(output, "index")
            pending.push(EndObject)
            pending.push(PropertyValue(value))
            pending.push(Expr(index))
          }
          Cast(child) => {
            pending.push(Op("cast"))
            @encode.begin_object(output)
            @encode.key(output, "target")
            emit_cast_target(expr.contract, output)
            @encode.key(output, "value")
            pending.push(EndObject)
            pending.push(Expr(child))
          }
          Unary(Quantize(rounding), arg) => {
            guard expr.contract.shape is @contract.Decimal(precision~, scale~) &&
              ["half_even", "half_up", "toward_zero", "floor", "ceiling"].contains(
                rounding,
              ) else {
              raise @encode.InvalidStructure
            }
            pending.push(Op("quantize"))
            @encode.begin_object(output)
            @encode.key(output, "precision")
            @encode.number_value(output, precision.to_double())
            @encode.key(output, "rounding")
            @encode.string_value(output, rounding)
            @encode.key(output, "scale")
            @encode.number_value(output, scale.to_double())
            @encode.key(output, "value")
            pending.push(EndObject)
            pending.push(Expr(arg))
          }
          Unary(TryNumber, arg) | Unary(TryTimestamp, arg) => {
            // Keep the original authored node and operand, including identity.
            pending.push(
              Op(
                if expr.body is Unary(TryTimestamp, _) {
                  "try_timestamp"
                } else {
                  "try_number"
                },
              ),
            )
            @encode.begin_object(output)
            @encode.key(output, "value")
            pending.push(EndObject)
            pending.push(Expr(arg))
          }
          Unary(TryDecimal, arg) => {
            // Preserve the existing distinct closed operation shape. P/S are
            // projected from the original checked result, not caller data.
            guard expr.contract.shape is @contract.Decimal(precision~, scale~) else {
              raise @encode.InvalidStructure
            }
            pending.push(Op("try_decimal"))
            @encode.begin_object(output)
            @encode.key(output, "precision")
            @encode.number_value(output, precision.to_double())
            @encode.key(output, "scale")
            @encode.number_value(output, scale.to_double())
            @encode.key(output, "value")
            pending.push(EndObject)
            pending.push(Expr(arg))
          }
          Unary(op, arg) => {
            pending.push(
              Op(
                match op {
                  Negate => "negate"
                  Upper => "upper"
                  Lower => "lower"
                  Nfkc => "nfkc"
                  CaseFold => "case_fold"
                  Trim => "trim"
                  LTrim => "ltrim"
                  RTrim => "rtrim"
                  Floor => "floor"
                  Sqrt => "sqrt"
                  Cbrt => "cbrt"
                  Sin => "sin"
                  Cos => "cos"
                  Tan => "tan"
                  Asin => "asin"
                  Acos => "acos"
                  Atan => "atan"
                  Sinh => "sinh"
                  Cosh => "cosh"
                  Tanh => "tanh"
                  Asinh => "asinh"
                  Acosh => "acosh"
                  Atanh => "atanh"
                  Exp => "exp"
                  Ln => "ln"
                  Log10 => "log10"
                  Abs => "abs"
                  Sign => "sign"
                  Round => "round"
                  Trunc => "trunc"
                  SafeNegate => "safe_negate"
                  TryDecimal | Quantize(_) | TryNumber | TryTimestamp =>
                    raise @encode.InvalidStructure
                  Not => "not"
                  IsNull => "is_null"
                  NotNull => "not_null"
                  IsTrue => "is_true"
                  IsFalse => "is_false"
                  IsUnknown => "is_unknown"
                  Length => "len"
                  ArrayLength => "array_length"
                  UnixSeconds => "unix_seconds"
                  ByteLength => "byte_length"
                  FarmFingerprint => "farm_fingerprint"
                  Sha256 => "sha256"
                  Unicode => "unicode"
                  Chr => "chr"
                  Reverse => "reverse"
                },
              ),
            )
            pending.push(Expr(arg))
          }
          Binary(DecimalDivide(mode), left, right) => {
            guard expr.contract.shape is @contract.Decimal(precision~, scale~) &&
              [
                "half_even", "half_up", "toward_zero", "floor", "ceiling", "exact",
              ].contains(mode) else {
              raise @encode.InvalidStructure
            }
            pending.push(Op("decimal_divide"))
            @encode.begin_object(output)
            @encode.key(output, "left")
            pending.push(EndObject)
            pending.push(DecimalDivisionRight(right, mode, precision, scale))
            pending.push(Expr(left))
          }
          Binary(Utf8Truncate, value, max_bytes) => {
            pending.push(Op("utf8_truncate"))
            @encode.begin_object(output)
            pending.push(
              ObjectExpressions([("max_bytes", max_bytes), ("value", value)], 0),
            )
          }
          Binary(op, value, pattern) if op == ParseTimestamp ||
            op == TryPatternedTimestamp ||
            op == FormatTimestamp => {
            pending.push(Op(binary_name(op)))
            @encode.begin_object(output)
            pending.push(
              ObjectExpressions([("pattern", pattern), ("value", value)], 0),
            )
          }
          Binary(RegexMatch, value, pattern) => {
            guard expr.text_bound is Some(bound) &&
              text_bound_regex_pattern(bound) is Some((_, flags)) else {
              raise @encode.InvalidStructure
            }
            pending.push(Op("regex_match"))
            @encode.begin_object(output)
            if flags is Some(flags) {
              @encode.key(output, "flags")
              @encode.string_value(output, flags)
            }
            pending.push(
              ObjectExpressions([("pattern", pattern), ("value", value)], 0),
            )
          }
          Binary(op, left, right) => {
            pending.push(Op(binary_name(op)))
            @encode.begin_array(output)
            pending.push(Expressions([left, right], 0))
          }
          VectorScore(metric, left, right) => {
            pending.push(Op("vector_score"))
            @encode.begin_object(output)
            @encode.key(output, "left")
            pending.push(EndObject)
            pending.push(VectorScoreRest(metric, right))
            pending.push(Expr(left))
          }
          VectorConcat(children) => {
            pending.push(Op("vector_concat"))
            @encode.begin_array(output)
            pending.push(Expressions(children, 0))
          }
          Many(Substring, args) => {
            pending.push(Op("substring"))
            @encode.begin_object(output)
            let fields = []
            if args.get(2) is Some(length) {
              fields.push(("length", length))
            }
            fields.push(("start", args[1]))
            fields.push(("value", args[0]))
            pending.push(ObjectExpressions(fields, 0))
          }
          Many(RegexExtract, args) => {
            guard expr.text_bound is Some(bound) &&
              text_bound_regex_extract(bound) is Some((_, flags, _)) else {
              raise @encode.InvalidStructure
            }
            pending.push(Op("regex_extract"))
            @encode.begin_object(output)
            pending.push(RegexExtractTail(flags, args[1], args[0]))
            if args.get(2) is Some(capture) {
              @encode.key(output, "capture")
              pending.push(Expr(capture))
            }
          }
          Many(RegexReplace, args) => {
            guard expr.text_bound is Some(bound) &&
              text_bound_regex_replace(bound) is Some((_, flags, replacement)) else {
              raise @encode.InvalidStructure
            }
            pending.push(Op("regex_replace"))
            @encode.begin_object(output)
            if @replacement.syntax(replacement) is GoogleSql {
              @encode.key(output, "dialect")
              @encode.string_value(output, "googlesql")
            }
            if flags is Some(flags) {
              @encode.key(output, "flags")
              @encode.string_value(output, flags)
            }
            pending.push(
              ObjectExpressions(
                [
                  ("pattern", args[1]),
                  ("replacement", args[2]),
                  ("value", args[0]),
                ],
                0,
              ),
            )
          }
          Many(SplitPart, args) => {
            pending.push(Op("split_part"))
            @encode.begin_object(output)
            pending.push(
              ObjectExpressions(
                [("delimiter", args[1]), ("index", args[2]), ("value", args[0])],
                0,
              ),
            )
          }
          Many(op, args) => {
            pending.push(
              Op(
                match op {
                  And => "and"
                  Or => "or"
                  Coalesce => "coalesce"
                  Greatest => "greatest"
                  Least => "least"
                  Concat => "concat"
                  ConcatStrict => "concat_strict"
                  Replace => "replace"
                  Repeat => "repeat"
                  Translate => "translate"
                  Instr => "instr"
                  Split => "split"
                  GenerateArray => "generate_array"
                  ArrayConcat => "array_concat"
                  ArrayToString => "array_to_string"
                  FormatStrings => "format_strings"
                  ToJsonString => "to_json_string"
                  JsonValue => "json_value"
                  SplitPart | RegexExtract | RegexReplace =>
                    raise @encode.InvalidStructure
                  Substring => "substring"
                  LeftString => "left"
                  RightString => "right"
                  LPad => "lpad"
                  RPad => "rpad"
                  Between => "between"
                  DateDifference => "date_diff"
                  MakeDate => "make_date"
                  TimestampDifference => "timestamp_diff"
                  DateBoundaryDifference => "date_boundary_diff"
                  DateIntervalAddition => "date_interval_add"
                  DateAddition => "date_add"
                  TimestampAddition => "timestamp_add"
                  TimestampSubtraction => "timestamp_sub"
                },
              ),
            )
            @encode.begin_array(output)
            pending.push(Expressions(args, 0))
          }
          Conditional(condition, yes, no) => {
            pending.push(Op("if"))
            @encode.begin_array(output)
            pending.push(Expressions([condition, yes, no], 0))
          }
          Case(clauses, otherwise) | SimpleCase(_, clauses, otherwise) => {
            pending.push(Op("case"))
            @encode.begin_object(output)
            @encode.key(output, "else")
            pending.push(EndObject)
            pending.push(CaseWhen(clauses))
            if expr.body is SimpleCase(operand, _, _) {
              pending.push(CaseOperand(operand))
            }
            pending.push(Expr(otherwise))
          }
        }
      }
      Expressions(items, index) =>
        if items.get(index) is Some(value) {
          pending.push(Expressions(items, index + 1))
          pending.push(Expr(value))
        } else {
          @encode.end_array(output)
        }
      RegexExtractTail(flags, pattern, value) => {
        if flags is Some(flags) {
          @encode.key(output, "flags")
          @encode.string_value(output, flags)
        }
        pending.push(
          ObjectExpressions([("pattern", pattern), ("value", value)], 0),
        )
      }
      PropertyValue(value) => {
        @encode.key(output, "value")
        pending.push(Expr(value))
      }
      ObjectExpressions(fields, index) =>
        if fields.get(index) is Some((name, value)) {
          @encode.key(output, name)
          pending.push(ObjectExpressions(fields, index + 1))
          pending.push(Expr(value))
        } else {
          @encode.end_object(output)
        }
      CaseOperand(operand) => {
        @encode.key(output, "operand")
        pending.push(Expr(operand))
      }
      CaseWhen(clauses) => {
        @encode.key(output, "when")
        @encode.begin_array(output)
        pending.push(Clauses(clauses, 0))
      }
      Clauses(clauses, index) =>
        if clauses.get(index) is Some((condition, then_)) {
          pending.push(Clauses(clauses, index + 1))
          @encode.begin_object(output)
          @encode.key(output, "then")
          pending.push(EndObject)
          pending.push(ClauseWhen(condition))
          pending.push(Expr(then_))
        } else {
          @encode.end_array(output)
        }
      ClauseWhen(condition) => {
        @encode.key(output, "when")
        pending.push(Expr(condition))
      }
      VectorScoreRest(metric, right) => {
        @encode.key(output, "metric")
        @encode.string_value(
          output,
          match metric {
            Cosine => "cosine"
            Dot => "dot"
            L2 => "l2"
          },
        )
        @encode.key(output, "right")
        pending.push(Expr(right))
      }
      Value(value) =>
        match value {
          @value.Null => @encode.null_value(output)
          @value.Number(n) => @encode.number_value(output, n)
          @value.Boolean(b) => @encode.bool_value(output, b)
          @value.Text(s) | @value.Date(s) | @value.Timestamp(s) =>
            @encode.string_value(output, s)
          @value.Decimal(d) => @encode.string_value(output, decimal_wire(d))
          @value.Signed64(value) =>
            @encode.string_value(output, value.to_string())
          @value.Binary(value) =>
            @encode.string_value(output, @value.bytes_wire_text(value))
          @value.Array(items) => {
            @encode.begin_array(output)
            pending.push(Values(items, 0))
          }
          @value.Object(fields) => {
            @encode.begin_object(output)
            pending.push(Fields(fields, 0))
          }
          @value.Vector(items) => {
            @encode.begin_array(output)
            pending.push(Vectors(items, 0))
          }
          @value.Reference(_) => abort("opaque reference literal")
          @value.JsonData(payload) => {
            @encode.begin_object(output)
            @encode.key(output, "$json")
            pending.push(EndObject)
            pending.push(Value(payload))
          }
        }
      Values(items, index) =>
        if @value.element_at(items, index) is Some(value) {
          pending.push(Values(items, index + 1))
          pending.push(Value(value))
        } else {
          @encode.end_array(output)
        }
      DecimalDivisionRight(right, mode, precision, scale) => {
        @encode.key(output, "precision")
        @encode.number_value(output, precision.to_double())
        @encode.key(output, "right")
        pending.push(DecimalDivisionTail(mode, scale))
        pending.push(Expr(right))
      }
      DecimalDivisionTail(mode, scale) => {
        @encode.key(output, "rounding")
        @encode.string_value(output, mode)
        @encode.key(output, "scale")
        @encode.number_value(output, scale.to_double())
      }
      Fields(fields, index) =>
        if @value.element_at(fields, index) is Some((name, value)) {
          @encode.key(output, name)
          pending.push(Fields(fields, index + 1))
          pending.push(Value(value))
        } else {
          @encode.end_object(output)
        }
      Vectors(items, index) =>
        if @value.element_at(items, index) is Some(value) {
          @encode.number_value(output, value)
          pending.push(Vectors(items, index + 1))
        } else {
          @encode.end_array(output)
        }
    }
  }
}
