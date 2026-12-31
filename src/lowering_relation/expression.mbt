///|
/// Typed in-memory representation of actql-expression-node/0.1. Source and
/// resolved field identity are non-wire sidecars, not a new expression language.
struct Expression {
  typed_owner : @typing.TypedExpression
  body : ExpressionBody
  contract : @contract.Contract
  source : @decode.Cursor
  location : @syntax.Location
  uses_veca : Bool
  text_bound : ExpressionTextBound?
  text_bounds : Map[Int32, ExpressionTextBound]
  like_pattern : @context.LikePatternResolution?
}

///|
pub enum ExpressionBody {
  Field(String, @relation.ReferenceTarget)
  Literal(@value.CheckedValue)
  DateLiteral(@value.CheckedValue)
  TypedNull
  Array(Array[Expression])
  EmptyArray
  Object(Array[(String, Expression)])
  Property(Expression, String, Int32)
  Subscript(Expression, Expression)
  ArrayOffset(Expression, Expression, Bool)
  Cast(Expression)
  Unary(UnaryOperator, Expression)
  Binary(BinaryOperator, Expression, Expression)
  VectorScore(VectorMetric, Expression, Expression)
  VectorConcat(Array[Expression])
  Many(ManyOperator, Array[Expression])
  Conditional(Expression, Expression, Expression)
  Case(Array[(Expression, Expression)], Expression)
  SimpleCase(Expression, Array[(Expression, Expression)], Expression)
  CurrentTimestamp
  CurrentDate
}

///|
#derive(Eq, Debug)
pub(all) enum VectorMetric {
  Cosine
  Dot
  L2
}

///|
#derive(Eq, Debug)
pub(all) enum UnaryOperator {
  Negate
  Not
  IsNull
  NotNull
  IsTrue
  IsFalse
  IsUnknown
  Length
  ArrayLength
  UnixSeconds
  ByteLength
  FarmFingerprint
  Sha256
  Unicode
  Chr
  Reverse
  Upper
  Lower
  Trim
  LTrim
  RTrim
  Floor
  Sqrt
  Cbrt
  Sin
  Cos
  Tan
  Asin
  Acos
  Atan
  Sinh
  Cosh
  Tanh
  Asinh
  Acosh
  Atanh
  Exp
  Ln
  Log10
  Abs
  Sign
  Round
  Trunc
  SafeNegate
  TryDecimal
  Quantize(String)
  TryNumber
  TryTimestamp
  Nfkc
  CaseFold
}

///|
#derive(Eq, Debug)
pub(all) enum BinaryOperator {
  Add
  Subtract
  Multiply
  Divide
  SafeDivide
  SafeAdd
  SafeSubtract
  SafeMultiply
  Modulo
  ExactModulo
  IntegerDivide
  Pow
  Atan2
  Log
  RoundAt
  TruncAt
  Strpos
  TrimSet
  LTrimSet
  RTrimSet
  StartsWith
  EndsWith
  Equal
  NotEqual
  IsDistinctFrom
  Less
  LessEqual
  Greater
  GreaterEqual
  NullIf
  In
  NotIn
  Contains
  Like
  DateTruncate
  TimestampTruncate
  DateBoundaryTruncate
  ExtractTimestamp
  DecimalDivide(String)
  Utf8Truncate
  ParseTimestamp
  TryPatternedTimestamp
  FormatTimestamp
  RegexMatch
}

///|
#derive(Eq, Debug)
pub(all) enum ManyOperator {
  And
  Or
  Coalesce
  Greatest
  Least
  Concat
  ConcatStrict
  Replace
  Repeat
  Translate
  Instr
  Split
  SplitPart
  GenerateArray
  ArrayConcat
  ArrayToString
  FormatStrings
  ToJsonString
  JsonValue
  RegexExtract
  RegexReplace
  Substring
  LeftString
  RightString
  LPad
  RPad
  Between
  DateDifference
  DateAddition
  TimestampAddition
  TimestampSubtraction
  TimestampDifference
  DateBoundaryDifference
  DateIntervalAddition
  MakeDate
}

///|
#derive(Eq, Debug)
pub(all) struct ExpressionLimits {
  max_nodes : Int32
  max_work : Int32
  max_depth : Int32
  max_literal_nodes : Int32
  max_literal_text_bytes : Int32
}

///|
#derive(Eq, Debug)
pub(all) enum ExpressionIssueKind {
  InvalidExpressionLimits
  ExpressionBudgetExceeded
  MissingCheckedBinding
  MissingParameter(String)
  MissingTypeAnnotation
  MissingResolvedField(String)
  PendingValidation(@typing.ObligationKind)
  ExpressionNotImplemented(String)
  LiteralAdmission(@value.Issue)
  JsonLiteralAdmission(@value.JsonLiteralIssue)
}

///|
pub struct ExpressionIssue {
  kind : ExpressionIssueKind
  source : @decode.Cursor
}

///|
priv suberror ExpressionStop {
  ExpressionStop(ExpressionIssue)
}

///|
pub fn expression_body(value : Expression) -> ExpressionBody {
  match value.body {
    Array(children) => Array(children.copy())
    Object(fields) => Object(fields.copy())
    VectorConcat(children) => VectorConcat(children.copy())
    Many(op, children) => Many(op, children.copy())
    Case(clauses, otherwise) => Case(clauses.copy(), otherwise)
    SimpleCase(operand, clauses, otherwise) =>
      SimpleCase(operand, clauses.copy(), otherwise)
    other => other
  }
}

///|
/// A partial Source filter may skip rows only when every demanded predicate
/// within that filter is total on admitted rows. In particular, ActQL's eager
/// AND still evaluates every operand when any earlier operand is false.
pub fn expression_source_prefilter_preserves_failures(
  value : Expression,
) -> Bool {
  let pending = [value]
  while pending.pop() is Some(value) {
    match value.body {
      Many(And, operands) => pending.append(operands)
      _ => if !source_prefilter_total_leaf(value) { return false }
    }
  }
  true
}

///|
fn source_prefilter_total_leaf(value : Expression) -> Bool {
  match value.body {
    Field(_, @relation.InputField(_)) | Literal(_) | TypedNull =>
      value.contract.shape is @contract.Boolean
    Unary(IsNull | NotNull, operand) => source_prefilter_operand(operand)
    Binary(
      Equal
      | NotEqual
      | Less
      | LessEqual
      | Greater
      | GreaterEqual,
      left,
      right,
    ) =>
      source_prefilter_operand(left) &&
      source_prefilter_operand(right) &&
      (
        (
          left.contract.shape is @contract.Number &&
          right.contract.shape is @contract.Number
        ) ||
        (
          left.contract.shape is @contract.Signed64 &&
          right.contract.shape is @contract.Signed64
        ) ||
        (
          value.body is Binary(Equal, _, _) &&
          (
            (
              left.contract.shape is @contract.Text(_) &&
              right.contract.shape is @contract.Text(_)
            ) ||
            (
              left.contract.shape is @contract.Boolean &&
              right.contract.shape is @contract.Boolean
            )
          )
        )
      )
    _ => false
  }
}

///|
fn source_prefilter_operand(value : Expression) -> Bool {
  match value.body {
    Field(_, @relation.InputField(_)) | Literal(_) | TypedNull => true
    _ => false
  }
}

///|
/// O(1), allocation-free number of entries copied by expression_body.
pub fn expression_view_entries(value : Expression) -> Int32 {
  match value.body {
    Array(children) => children.length()
    Object(fields) => fields.length()
    VectorConcat(children) => children.length()
    Many(_, children) => children.length()
    Case(clauses, _) | SimpleCase(_, clauses, _) => clauses.length()
    Field(_, _)
    | Literal(_)
    | DateLiteral(_)
    | TypedNull
    | CurrentTimestamp
    | CurrentDate
    | EmptyArray
    | Property(_, _, _)
    | Subscript(_, _)
    | ArrayOffset(_, _, _)
    | Cast(_)
    | Unary(_, _)
    | Binary(_, _, _)
    | VectorScore(_, _, _)
    | Conditional(_, _, _) => 0
  }
}

///|
/// Whether the returned scalar has no newly constructed payload. This walks
/// the original owned branches without exporting copied expression views.
/// Conditions may still construct scratch: callers must retain their complete
/// original evaluation, work, frame and physical traversal allowances.
pub fn expression_result_borrows_payload(value : Expression) -> Bool {
  let nodes = @typing.node_count(value.typed_owner)
  nodes > 0 && expression_borrowed_result_nodes(value, nodes) >= 0
}

///|
// The existing checked typed-tree geometry is the visit budget. Return only
// its remaining integer; no branch views, callbacks or persistent facts escape.
fn expression_borrowed_result_nodes(
  value : Expression,
  remaining : Int32,
) -> Int32 {
  if remaining <= 0 {
    return -1
  }
  let next = remaining - 1
  match value.contract.shape {
    @contract.Number | @contract.Boolean => next
    @contract.Signed64 =>
      match value.body {
        Field(_, @relation.InputField(_)) | Literal(_) | TypedNull => next
        _ => -1
      }
    @contract.Text(_) =>
      match value.body {
        Field(_, @relation.InputField(_)) | TypedNull => next
        Literal(checked) =>
          if checked.value is @value.Text(_) || checked.value is @value.Null {
            next
          } else {
            -1
          }
        Conditional(_, yes, no) => {
          let next = expression_borrowed_result_nodes(yes, next)
          if next < 0 {
            -1
          } else {
            expression_borrowed_result_nodes(no, next)
          }
        }
        Case(clauses, otherwise) | SimpleCase(_, clauses, otherwise) => {
          let mut next = next
          for (_, branch) in clauses {
            next = expression_borrowed_result_nodes(branch, next)
            if next < 0 {
              return -1
            }
          }
          expression_borrowed_result_nodes(otherwise, next)
        }
        _ => -1
      }
    _ => -1
  }
}

///|
/// Constructor DATA from the original checked Array, without exporting its
/// child view. Nonliteral, recursive and Text items keep the general recipe.
pub fn expression_primitive_array_length(value : Expression) -> Int32? {
  guard value.body is Array(children) else { return None }
  for child in children {
    match child.body {
      TypedNull => ()
      Literal(value) =>
        match value.value {
          @value.Null | @value.Number(_) | @value.Boolean(_) => ()
          _ => return None
        }
      _ => return None
    }
  }
  Some(children.length())
}

///|
pub fn expression_contract(value : Expression) -> @contract.Contract {
  value.contract
}

///|
pub fn expression_source(value : Expression) -> @decode.Cursor {
  value.source
}

///|
pub fn expression_location(value : Expression) -> @syntax.Location {
  value.location
}

///|
/// Allocation-free capability summary computed during bounded lowering.
pub fn expression_uses_veca(value : Expression) -> Bool {
  value.uses_veca
}

///|
fn[T] expression_fail(
  source : @decode.Cursor,
  kind : ExpressionIssueKind,
) -> T raise ExpressionStop {
  raise ExpressionStop({ source, kind, })
}

///|
fn expression_tag(
  tag : String,
  source : @decode.Cursor,
) -> Unit raise ExpressionStop {
  match tag {
    "current_timestamp"
    | "current_date"
    | "field"
    | "literal"
    | "date_literal"
    | "typed_literal"
    | "$param"
    | "negate"
    | "upper"
    | "lower"
    | "trim"
    | "ltrim"
    | "rtrim"
    | "floor"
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
    | "round"
    | "trunc"
    | "safe_negate"
    | "is_true"
    | "is_false"
    | "is_unknown"
    | "not"
    | "is_null"
    | "not_null"
    | "add"
    | "subtract"
    | "multiply"
    | "divide"
    | "safe_divide"
    | "safe_add"
    | "safe_subtract"
    | "safe_multiply"
    | "modulo"
    | "exact_modulo"
    | "integer_divide"
    | "pow"
    | "atan2"
    | "log"
    | "strpos"
    | "contains"
    | "like"
    | "starts_with"
    | "ends_with"
    | "eq"
    | "neq"
    | "is_distinct_from"
    | "lt"
    | "lte"
    | "gt"
    | "gte"
    | "nullif"
    | "in"
    | "not_in"
    | "between"
    | "and"
    | "or"
    | "coalesce"
    | "greatest"
    | "least"
    | "concat"
    | "concat_strict"
    | "len"
    | "array_length"
    | "unix_seconds"
    | "byte_length"
    | "farm_fingerprint"
    | "sha256"
    | "unicode"
    | "chr"
    | "reverse"
    | "repeat"
    | "translate"
    | "instr"
    | "replace"
    | "split"
    | "split_part"
    | "generate_array"
    | "array_concat"
    | "array_to_string"
    | "format_strings"
    | "to_json_string"
    | "json_value"
    | "substring"
    | "left"
    | "right"
    | "lpad"
    | "rpad"
    | "vector_score"
    | "vector_concat"
    | "cast"
    | "try_decimal"
    | "try_number"
    | "try_timestamp"
    | "parse_timestamp"
    | "format_timestamp"
    | "regex_match"
    | "regex_extract"
    | "regex_replace"
    | "nfkc"
    | "case_fold"
    | "utf8_truncate"
    | "quantize"
    | "decimal_divide"
    | "if"
    | "case"
    | "date_diff"
    | "make_date"
    | "timestamp_diff"
    | "date_add"
    | "timestamp_add"
    | "timestamp_sub"
    | "timestamp_trunc"
    | "date_boundary_trunc"
    | "date_boundary_diff"
    | "date_interval_add"
    | "extract_timestamp"
    | "date_trunc" => ()
    "array"
    | "empty_array"
    | "object"
    | "property"
    | "subscript"
    | "array_offset"
    | "array_safe_offset" => ()
    other => expression_fail(source, ExpressionNotImplemented(other))
  }
}

///|
fn expression_children(
  tag : String,
  body : @decode.Cursor,
  max_nodes : Int32,
) -> Array[@decode.Cursor] raise ExpressionStop {
  match tag {
    "split_part" => {
      let object = @decode.open_object(body).unwrap()
      [
        @decode.lookup(object, "value").unwrap(),
        @decode.lookup(object, "delimiter").unwrap(),
        @decode.lookup(object, "index").unwrap(),
      ]
    }
    "utf8_truncate" => {
      let obj = @decode.open_object(body).unwrap()
      [
        @decode.lookup(obj, "value").unwrap(),
        @decode.lookup(obj, "max_bytes").unwrap(),
      ]
    }
    "substring" => {
      let obj = @decode.open_object(body).unwrap()
      let children = [
        @decode.lookup(obj, "value").unwrap(),
        @decode.lookup(obj, "start").unwrap(),
      ]
      if @decode.lookup(obj, "length") is Some(length) {
        children.push(length)
      }
      children
    }
    "property" =>
      [@decode.lookup(@decode.open_object(body).unwrap(), "value").unwrap()]
    "subscript" | "array_offset" | "array_safe_offset" => {
      let object = @decode.open_object(body).unwrap()
      [
        @decode.lookup(object, "value").unwrap(),
        @decode.lookup(object, "index").unwrap(),
      ]
    }
    "object" => {
      let count = @decode.object_length(body).unwrap()
      if count > max_nodes {
        expression_fail(body, ExpressionBudgetExceeded)
      }
      let children = []
      for i in 0..<count {
        children.push(@decode.field_at(body, i).unwrap().1)
      }
      children
    }
    "empty_array"
    | "literal"
    | "date_literal"
    | "typed_literal"
    | "field"
    | "$param"
    | "current_timestamp"
    | "current_date" => []
    "decimal_divide" => {
      let obj = @decode.open_object(body).unwrap()
      [
        @decode.lookup(obj, "left").unwrap(),
        @decode.lookup(obj, "right").unwrap(),
      ]
    }
    "parse_timestamp" | "try_timestamp" | "format_timestamp" | "regex_match" => {
      let obj = @decode.open_object(body).unwrap()
      let value = @decode.lookup(obj, "value").unwrap()
      if @decode.lookup(obj, "pattern") is Some(pattern) {
        [value, pattern]
      } else {
        [value]
      }
    }
    "regex_extract" => {
      let obj = @decode.open_object(body).unwrap()
      let children = [
        @decode.lookup(obj, "value").unwrap(),
        @decode.lookup(obj, "pattern").unwrap(),
      ]
      if @decode.lookup(obj, "capture") is Some(capture) {
        children.push(capture)
      }
      children
    }
    "regex_replace" => {
      let obj = @decode.open_object(body).unwrap()
      [
        @decode.lookup(obj, "value").unwrap(),
        @decode.lookup(obj, "pattern").unwrap(),
        @decode.lookup(obj, "replacement").unwrap(),
      ]
    }
    "cast" | "try_decimal" | "quantize" | "try_number" => {
      let obj = @decode.open_object(body).unwrap()
      [@decode.lookup(obj, "value").unwrap()]
    }
    "trim" | "ltrim" | "rtrim" | "round" | "trunc" =>
      if @decode.array_length(body) is Some(_) {
        @decode.elements(body).unwrap()
      } else {
        [body]
      }
    "negate"
    | "nfkc"
    | "case_fold"
    | "upper"
    | "lower"
    | "floor"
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
    | "not"
    | "is_null"
    | "not_null"
    | "is_true"
    | "is_false"
    | "is_unknown" => [body]
    "len"
    | "array_length"
    | "unix_seconds"
    | "byte_length"
    | "farm_fingerprint"
    | "sha256"
    | "unicode"
    | "chr"
    | "reverse" => [body]
    "case" => {
      let obj = @decode.open_object(body).unwrap()
      let clauses = @decode.lookup(obj, "when").unwrap()
      let count = @decode.array_length(clauses).unwrap()
      let operand = @decode.lookup(obj, "operand")
      let extra = if operand is Some(_) { 1 } else { 0 }
      if max_nodes < extra || count > (max_nodes - extra) / 2 {
        expression_fail(body, ExpressionBudgetExceeded)
      }
      let children = []
      if operand is Some(operand) {
        children.push(operand)
      }
      for i = 0; i < count; i = i + 1 {
        let clause = @decode.open_object(
          @decode.element_at(clauses, i).unwrap(),
        ).unwrap()
        children.push(@decode.lookup(clause, "when").unwrap())
        children.push(@decode.lookup(clause, "then").unwrap())
      }
      if @decode.lookup(obj, "else") is Some(otherwise) {
        children.push(otherwise)
      }
      children
    }
    "vector_score" => {
      let obj = @decode.open_object(body).unwrap()
      [
        @decode.lookup(obj, "left").unwrap(),
        @decode.lookup(obj, "right").unwrap(),
      ]
    }
    _ => {
      if @decode.array_length(body).unwrap() > max_nodes {
        expression_fail(body, ExpressionBudgetExceeded)
      }
      @decode.elements(body).unwrap()
    }
  }
}

///|
priv struct ExpressionBudget {
  limits : ExpressionLimits
  mut work : Int32
  mut nodes : Int32
  mut literal_nodes : Int32
  mut literal_bytes : Int32
}

///|
fn expression_spend(
  b : ExpressionBudget,
  source : @decode.Cursor,
) -> Unit raise ExpressionStop {
  if b.work >= b.limits.max_work {
    expression_fail(source, ExpressionBudgetExceeded)
  }
  b.work += 1
}

///|
/// Charge every nested literal node, without treating business objects as AST.
fn charge_literal(
  b : ExpressionBudget,
  root : @decode.Cursor,
) -> Unit raise ExpressionStop {
  let todo = [(root, 0)]
  while todo.pop() is Some((cursor, depth)) {
    expression_spend(b, cursor)
    if b.literal_nodes >= b.limits.max_literal_nodes ||
      depth > b.limits.max_depth {
      expression_fail(cursor, ExpressionBudgetExceeded)
    }
    b.literal_nodes += 1
    match @decode.view(cursor) {
      NullValue | BoolValue(_) | NumberValue(_) => ()
      TextValue(s) => charge_expression_text(b, cursor, s)
      ArrayValue(children) => {
        if children.length() >
          b.limits.max_literal_nodes - b.literal_nodes - todo.length() {
          expression_fail(cursor, ExpressionBudgetExceeded)
        }
        for child in children {
          todo.push((child, depth + 1))
        }
      }
      ObjectValue(_) => {
        let count = @decode.object_length(cursor).unwrap()
        if count > b.limits.max_literal_nodes - b.literal_nodes - todo.length() {
          expression_fail(cursor, ExpressionBudgetExceeded)
        }
        for i = 0; i < count; i = i + 1 {
          let (name, child) = @decode.field_at(cursor, i).unwrap()
          charge_expression_text(b, cursor, name)
          todo.push((child, depth + 1))
        }
      }
    }
  }
}

///|
fn charge_expression_text(
  b : ExpressionBudget,
  source : @decode.Cursor,
  s : String,
) -> Unit raise ExpressionStop {
  let left = b.limits.max_literal_text_bytes - b.literal_bytes
  if s.length() > left {
    expression_fail(source, ExpressionBudgetExceeded)
  }
  let bytes = @utf8.encode(s).length()
  if bytes > left {
    expression_fail(source, ExpressionBudgetExceeded)
  }
  b.literal_bytes += bytes
}

///|
fn charge_bound_literal(
  b : ExpressionBudget,
  source : @decode.Cursor,
  value : @value.Value,
) -> Unit raise ExpressionStop {
  let todo = [(value, 0)]
  while todo.pop() is Some((value, depth)) {
    expression_spend(b, source)
    if b.literal_nodes >= b.limits.max_literal_nodes ||
      depth > b.limits.max_depth {
      expression_fail(source, ExpressionBudgetExceeded)
    }
    b.literal_nodes += 1
    match value {
      @value.Null | @value.Number(_) | @value.Boolean(_) => ()
      @value.Text(s) | @value.Date(s) | @value.Timestamp(s) =>
        charge_expression_text(b, source, s)
      @value.Decimal(d) => charge_expression_text(b, source, decimal_wire(d))
      @value.Signed64(value) =>
        charge_expression_text(b, source, value.to_string())
      @value.Binary(value) => {
        let bytes = @value.bytes_wire_text(value).length()
        if bytes > b.limits.max_literal_text_bytes - b.literal_bytes {
          expression_fail(source, ExpressionBudgetExceeded)
        }
        b.literal_bytes += bytes
      }
      @value.Array(items) => {
        let count = @value.element_count(items)
        if count > b.limits.max_literal_nodes - b.literal_nodes - todo.length() {
          expression_fail(source, ExpressionBudgetExceeded)
        }
        for i = 0; i < count; i = i + 1 {
          todo.push((@value.element_at(items, i).unwrap(), depth + 1))
        }
      }
      @value.Object(fields) => {
        let count = @value.element_count(fields)
        if count > b.limits.max_literal_nodes - b.literal_nodes - todo.length() {
          expression_fail(source, ExpressionBudgetExceeded)
        }
        for i = 0; i < count; i = i + 1 {
          let (name, child) = @value.element_at(fields, i).unwrap()
          charge_expression_text(b, source, name)
          todo.push((child, depth + 1))
        }
      }
      @value.Vector(items) => {
        let count = @value.element_count(items)
        if (count > 0 && depth >= b.limits.max_depth) ||
          count > b.limits.max_literal_nodes - b.literal_nodes - todo.length() ||
          count > b.limits.max_work - b.work {
          expression_fail(source, ExpressionBudgetExceeded)
        }
        b.literal_nodes += count
        b.work += count
      }
      @value.Reference(_) => abort("opaque reference literal")
      @value.JsonData(payload) => {
        b.literal_nodes -= 1
        todo.push((payload, depth))
      }
    }
  }
}

///|
fn graph_predicate_fields(
  predicate : @graph.CheckedPredicate,
) -> Array[(String, @relation.ReferenceTarget)]? {
  let references : Array[(String, @relation.ReferenceTarget)] = []
  for index in 0..<@graph.predicate_reference_count(predicate) {
    guard @graph.predicate_reference_name(predicate, index) is Some(name) &&
      @graph.predicate_reference_field(predicate, index) is Some(field) else {
      return None
    }
    references.push((name, @relation.InputField(field)))
  }
  Some(references)
}

///|
pub fn lower_expression(
  bound : BoundPrepared,
  step_index : Int32,
  binding_index : Int32,
  limits : ExpressionLimits,
) -> Result[Expression, ExpressionIssue] {
  lower_expression_measured(bound, step_index, binding_index, limits).map(p => {
    p.0
  })
}

///|
fn lower_expression_measured(
  bound : BoundPrepared,
  step_index : Int32,
  binding_index : Int32,
  limits : ExpressionLimits,
) -> Result[(Expression, ExpressionBudget), ExpressionIssue] {
  try {
    let source = @pipeline.source(bound.prepared.owner)
    if limits.max_nodes < 0 ||
      limits.max_work < 0 ||
      limits.max_depth < 0 ||
      limits.max_literal_nodes < 0 ||
      limits.max_literal_text_bytes < 0 {
      expression_fail(source, InvalidExpressionLimits)
    }
    guard bound.prepared.nodes.get(step_index) is Some(step) else {
      expression_fail(source, MissingCheckedBinding)
    }
    let (typed, resolved_fields) = match step.payload {
      Infer(_) | Serialize(_) =>
        expression_fail(step.source, MissingCheckedBinding)
      Derive(op)
      | Where(op)
      | CountGroup(op)
      | WindowGroup(op)
      | Analytic(op)
      | AssertRows(op) => {
        guard @relation.binding_at(op, binding_index) is Some(binding) else {
          expression_fail(step.source, MissingCheckedBinding)
        }
        let references : Array[(String, @relation.ReferenceTarget)] = []
        for ref_ in @relation.references(binding) {
          references.push((ref_.occurrence.name, ref_.target))
        }
        (binding.expression, references)
      }
      GraphMatchRows(checked) => {
        if binding_index != 0 {
          expression_fail(step.source, MissingCheckedBinding)
        }
        guard @graph.match_predicate(checked) is Some(predicate) else {
          expression_fail(step.source, MissingCheckedBinding)
        }
        guard graph_predicate_fields(predicate) is Some(references) else {
          expression_fail(step.source, MissingResolvedField(""))
        }
        (@graph.predicate_expression(predicate), references)
      }
      GraphSubgraphValue(checked) => {
        if binding_index != 0 {
          expression_fail(step.source, MissingCheckedBinding)
        }
        guard @graph.subgraph_edges(checked) is Some(predicate) else {
          expression_fail(step.source, MissingCheckedBinding)
        }
        guard graph_predicate_fields(predicate) is Some(references) else {
          expression_fail(step.source, MissingResolvedField(""))
        }
        (@graph.predicate_expression(predicate), references)
      }
      GraphTraverseRows(checked) => {
        let selector = @graph.traverse_start(checked)
        let predicate = if binding_index ==
          @graph.traverse_hop_count(checked) * 2 {
          @graph.selector_predicate(selector)
        } else if binding_index == @graph.traverse_hop_count(checked) * 2 + 1 {
          @graph.traverse_shortest(checked)
          .map(@graph.shortest_targets)
          .bind(@graph.selector_predicate)
        } else {
          let hop_index = binding_index / 2
          guard binding_index >= 0 &&
            @graph.traverse_hop_at(checked, hop_index) is Some(hop) else {
            expression_fail(step.source, MissingCheckedBinding)
          }
          if binding_index % 2 == 0 {
            @graph.hop_edge_predicate(hop)
          } else {
            @graph.hop_node_predicate(hop)
          }
        }
        guard predicate is Some(predicate) else {
          expression_fail(step.source, MissingCheckedBinding)
        }
        guard graph_predicate_fields(predicate) is Some(references) else {
          expression_fail(step.source, MissingResolvedField(""))
        }
        (@graph.predicate_expression(predicate), references)
      }
      SequenceRows(checked) => {
        guard @relation.sequence_pattern_at(checked, binding_index)
          is Some(pattern) else {
          expression_fail(step.source, MissingCheckedBinding)
        }
        let syntax = @typing.expression(pattern.predicate)
        let references : Array[(String, @relation.ReferenceTarget)] = []
        for reference in @syntax.field_references(syntax) {
          references.push(
            (
              reference.name,
              @relation.InputField(@schema.Unqualified(reference.name)),
            ),
          )
        }
        (pattern.predicate, references)
      }
      Values(_)
      | TimeSeriesValue(_)
      | CalendarValue(_)
      | RowWindow(_)
      | Select(_)
      | Limit(_)
      | TopK(_)
      | TopKBy(_)
      | Pivot(_)
      | Unnest(_)
      | Unpivot(_)
      | Distinct(_)
      | Dedupe(_)
      | Sort(_)
      | Lag(_)
      | Watermark(_)
      | JsonPick(_)
      | InnerJoin(_)
      | IntervalJoinRows(_)
      | AsOfJoinRows(_)
      | CrossJoinRows(_)
      | AppendRows(_)
      | SetRows(_)
      | NestRows(_)
      | GraphBoundsRows(_)
      | GraphDegreeRows(_)
      | GraphEqualityRows(_)
      | GraphNormalizeValue(_)
      | GraphDeltaValue(_)
      | GraphUnionValue(_)
      | GraphMeanValue(_)
      | GraphSubtractionValue(_)
      | GraphComponentsRows(_)
      | GraphConstructionValue(_)
      | VectorValue(_)
      | NearestValue(_)
      | PoolValue(_)
      | RankingValue(_)
      | EventValue(_)
      | CarrierProjection(_) =>
        expression_fail(step.source, MissingCheckedBinding)
    }
    lower_typed_expression_measured(
      typed,
      resolved_fields,
      bound.by_name,
      profile => expression_profile_admitted(bound, profile),
      limits,
      original_context=Some((bound, step_index)),
    )
  } catch {
    ExpressionStop(issue) => Err(issue)
  }
}

///|
/// One lowering implementation for checked Relation and acquisition bindings.
/// Callers retain their own exact checked owner and declaration association.
fn lower_typed_expression_measured(
  typed : @typing.TypedExpression,
  resolved_fields : Array[(String, @relation.ReferenceTarget)],
  parameters : Map[String, @value.CheckedValue],
  profile_admitted : (String) -> Bool,
  limits : ExpressionLimits,
  original_context~ : (BoundPrepared, Int32)? = None,
) -> Result[(Expression, ExpressionBudget), ExpressionIssue] {
  try {
    let syntax = @typing.expression(typed)
    let root = @syntax.tree(syntax)
    let budget : ExpressionBudget = {
      limits,
      work: 0,
      nodes: 0,
      literal_nodes: 0,
      literal_bytes: 0,
    }
    let annotations : Map[Int32, @contract.Contract] = Map([])
    let implicit_else : Map[Int32, @contract.Contract] = Map([])
    let membership_lists : Map[Int32, Int32] = Map([])
    for i = 0; i < @typing.node_count(typed); i = i + 1 {
      expression_spend(budget, root)
      let node = @typing.node_at(typed, i).unwrap()
      if node.role == @typing.ExpressionNode ||
        node.role == @typing.MembershipList ||
        node.role == @typing.ImplicitElse {
        if annotations.length() + implicit_else.length() >= limits.max_nodes {
          expression_fail(node.source, ExpressionBudgetExceeded)
        }
        guard @decode.tree_index(root, node.source) is Some(index) else {
          expression_fail(node.source, MissingTypeAnnotation)
        }
        if node.role == @typing.ImplicitElse {
          implicit_else[index] = node.contract
        } else {
          annotations[index] = node.contract
          if node.role == @typing.MembershipList {
            membership_lists[index] = i
          }
        }
      }
    }
    let text_bounds : Map[Int32, ExpressionTextBound] = Map([])
    let mut like_patterns : Map[Int32, @context.LikePatternResolution]? = None
    for obligation in @typing.pending_validations(typed) {
      let admitted = match obligation.kind {
        @typing.ProfileAdmission(profile) => profile_admitted(profile)
        @typing.PatternValidation(operation) =>
          match
            original_expression_discharge(
              typed,
              obligation.node_index,
              obligation.kind,
              budget,
              bound=original_context,
            ) {
            Some(@context.Pattern(@context.Timestamp(_))) =>
              ["parse_timestamp", "try_timestamp", "format_timestamp"].contains(
                operation,
              )
            Some(@context.Pattern(@context.Regex(regex))) =>
              regex_resolution_matches(operation, regex)
            Some(@context.Pattern(@context.Like(pattern))) if operation ==
              "like" => {
              let node = @typing.node_at(typed, obligation.node_index).unwrap()
              let index = @decode.tree_index(root, node.source).unwrap()
              // The bounded original node walk owns this transient index. No
              // table is allocated for expressions without a LIKE obligation.
              expression_spend(budget, node.source)
              let selected = match like_patterns {
                Some(selected) => selected
                None => {
                  let selected : Map[Int32, @context.LikePatternResolution] = Map([],
                  )
                  like_patterns = Some(selected)
                  selected
                }
              }
              if selected.length() >= limits.max_nodes {
                expression_fail(node.source, ExpressionBudgetExceeded)
              }
              selected[index] = pattern
              true
            }
            _ => false
          }
        @typing.HostEnvelope => {
          let node = @typing.node_at(typed, obligation.node_index).unwrap()
          let (operation, _) = @decode.field_at(node.source, 0).unwrap()
          let original = match original_context {
            Some((bound, step)) =>
              original_expression_text_bound(
                bound, step, typed, obligation, budget,
              )
            None => None
          }
          if [
              "split_part", "try_number", "utf8_truncate", "nfkc", "case_fold", "parse_timestamp",
              "try_timestamp", "format_timestamp", "regex_match", "regex_extract",
              "regex_replace",
            ].contains(operation) &&
            original is Some(original) {
            let index = @decode.tree_index(root, node.source).unwrap()
            text_bounds[index] = original
            true
          } else {
            false
          }
        }
      }
      if !admitted {
        expression_fail(
          @typing.node_at(typed, obligation.node_index).unwrap().source,
          PendingValidation(obligation.kind),
        )
      }
    }
    let fields : Map[String, @relation.ReferenceTarget] = Map([])
    for (name, target) in resolved_fields {
      expression_spend(budget, root)
      fields[name] = target
    }
    let completed : Map[Int32, Expression] = Map([])
    let todo = [(root, 0, false)]
    while todo.pop() is Some((cursor, depth, visited)) {
      expression_spend(budget, cursor)
      if depth > limits.max_depth {
        expression_fail(cursor, ExpressionBudgetExceeded)
      }
      let (tag, body) = @decode.field_at(cursor, 0).unwrap()
      expression_tag(tag, cursor)
      let index = @decode.tree_index(root, cursor).unwrap()
      let children = expression_children(tag, body, limits.max_nodes)
      if !visited {
        if budget.nodes >= limits.max_nodes {
          expression_fail(cursor, ExpressionBudgetExceeded)
        }
        budget.nodes += 1
        if children.length() > limits.max_nodes - budget.nodes {
          expression_fail(cursor, ExpressionBudgetExceeded)
        }
        todo.push((cursor, depth, true))
        for i = children.length() - 1; i >= 0; i = i - 1 {
          todo.push((children[i], depth + 1, false))
        }
        continue
      }
      guard annotations.get(index) is Some(contract) else {
        expression_fail(cursor, MissingTypeAnnotation)
      }
      let args = children.map(c => {
        completed.get(@decode.tree_index(root, c).unwrap()).unwrap()
      })
      let lowered = match tag {
        "array" => Array(args)
        "empty_array" => EmptyArray
        "subscript" => Subscript(args[0], args[1])
        "array_offset" => ArrayOffset(args[0], args[1], false)
        "array_safe_offset" => ArrayOffset(args[0], args[1], true)
        "object" => {
          guard contract.shape is @contract.Object(contracts) else {
            expression_fail(cursor, MissingTypeAnnotation)
          }
          let fields = []
          let object = @decode.open_object(body).unwrap()
          for i in 0..<@contract.field_count(contracts) {
            expression_spend(budget, cursor)
            let name = @contract.field_at(contracts, i).unwrap().name
            let child = @decode.lookup(object, name).unwrap()
            fields.push(
              (
                name,
                completed.get(@decode.tree_index(root, child).unwrap()).unwrap(),
              ),
            )
          }
          // Checked syntax fixes canonical field evaluation order.
          Object(fields)
        }
        "property" => {
          let name = @decode.text(
            @decode.lookup(@decode.open_object(body).unwrap(), "name").unwrap(),
          ).unwrap()
          guard args[0].contract.shape is @contract.Object(fields) else {
            expression_fail(cursor, MissingTypeAnnotation)
          }
          let mut ordinal = -1
          for i in 0..<@contract.field_count(fields) {
            expression_spend(budget, cursor)
            if @contract.field_at(fields, i).unwrap().name == name {
              ordinal = i
            }
          }
          if ordinal < 0 {
            expression_fail(cursor, MissingResolvedField(name))
          }
          Property(args[0], name, ordinal)
        }
        "current_timestamp" => CurrentTimestamp
        "current_date" => CurrentDate
        "field" => {
          let name = @decode.text(body).unwrap()
          guard fields.get(name) is Some(target) else {
            expression_fail(cursor, MissingResolvedField(name))
          }
          ExpressionBody::Field(name, target)
        }
        "date_literal" =>
          DateLiteral(lower_comparison_literal(contract, body, budget))
        "typed_literal" => {
          let literal_type = @decode.text(
            @decode.lookup(@decode.open_object(body).unwrap(), "type").unwrap(),
          ).unwrap()
          if literal_type == "int64" {
            let value = @decode.lookup(
              @decode.open_object(body).unwrap(),
              "value",
            ).unwrap()
            charge_literal(budget, value)
            let checked = match
              @value.admit(contract, value, {
                max_nodes: limits.max_literal_nodes,
                max_depth: limits.max_depth,
                max_text_bytes: limits.max_literal_text_bytes,
              }) {
              Ok(checked) => checked
              Err(issue) => expression_fail(cursor, LiteralAdmission(issue))
            }
            Literal(checked)
          } else {
            let text = @decode.text(
              @decode.lookup(@decode.open_object(body).unwrap(), "value").unwrap(),
            ).unwrap()
            let (value, nodes, _) = match
              @value.admit_json_literal(text, {
                max_nodes: limits.max_literal_nodes - budget.literal_nodes,
                max_depth: limits.max_depth,
                max_text_bytes: limits.max_literal_text_bytes -
                budget.literal_bytes,
              }) {
              Ok(value) => value
              Err(issue) => expression_fail(cursor, JsonLiteralAdmission(issue))
            }
            let bytes = @scalar.admit_utf8_length(
              text,
              limits.max_literal_text_bytes - budget.literal_bytes,
            ).unwrap()
            budget.literal_nodes += nodes
            budget.literal_bytes += bytes
            if nodes > limits.max_work - budget.work {
              expression_fail(cursor, ExpressionBudgetExceeded)
            }
            budget.work += nodes
            if bytes > limits.max_work - budget.work {
              expression_fail(cursor, ExpressionBudgetExceeded)
            }
            budget.work += bytes
            Literal(value)
          }
        }
        "literal" =>
          if membership_lists.get(index) is Some(list_index) {
            Literal(
              lower_membership_literal(
                typed, list_index, parameters, budget, depth,
              ),
            )
          } else if @decode.is_null(body) {
            charge_literal(budget, body)
            TypedNull
          } else {
            Literal(lower_comparison_literal(contract, body, budget))
          }
        "$param" => {
          let name = @decode.text(body).unwrap()
          guard parameters.get(name) is Some(value) else {
            expression_fail(cursor, MissingParameter(name))
          }
          charge_bound_literal(budget, cursor, value.value)
          if value.value is @value.Null {
            TypedNull
          } else {
            Literal(value)
          }
        }
        "negate" => Unary(Negate, args[0])
        "upper" => Unary(Upper, args[0])
        "lower" => Unary(Lower, args[0])
        "trim" =>
          if args.length() == 1 {
            Unary(Trim, args[0])
          } else {
            Binary(TrimSet, args[0], args[1])
          }
        "ltrim" =>
          if args.length() == 1 {
            Unary(LTrim, args[0])
          } else {
            Binary(LTrimSet, args[0], args[1])
          }
        "rtrim" =>
          if args.length() == 1 {
            Unary(RTrim, args[0])
          } else {
            Binary(RTrimSet, args[0], args[1])
          }
        "floor" => Unary(Floor, args[0])
        "sqrt" => Unary(Sqrt, args[0])
        "cbrt" => Unary(Cbrt, args[0])
        "sin" => Unary(Sin, args[0])
        "cos" => Unary(Cos, args[0])
        "tan" => Unary(Tan, args[0])
        "asin" => Unary(Asin, args[0])
        "acos" => Unary(Acos, args[0])
        "atan" => Unary(Atan, args[0])
        "sinh" => Unary(Sinh, args[0])
        "cosh" => Unary(Cosh, args[0])
        "tanh" => Unary(Tanh, args[0])
        "asinh" => Unary(Asinh, args[0])
        "acosh" => Unary(Acosh, args[0])
        "atanh" => Unary(Atanh, args[0])
        "exp" => Unary(Exp, args[0])
        "ln" => Unary(Ln, args[0])
        "log10" => Unary(Log10, args[0])
        "abs" => Unary(Abs, args[0])
        "sign" => Unary(Sign, args[0])
        "round" =>
          if args.length() == 1 {
            Unary(Round, args[0])
          } else {
            Binary(RoundAt, args[0], args[1])
          }
        "trunc" =>
          if args.length() == 1 {
            Unary(Trunc, args[0])
          } else {
            Binary(TruncAt, args[0], args[1])
          }
        "safe_negate" => Unary(SafeNegate, args[0])
        "len" => Unary(Length, args[0])
        "array_length" => Unary(ArrayLength, args[0])
        "unix_seconds" => Unary(UnixSeconds, args[0])
        "byte_length" => Unary(ByteLength, args[0])
        "farm_fingerprint" => Unary(FarmFingerprint, args[0])
        "sha256" => Unary(Sha256, args[0])
        "unicode" => Unary(Unicode, args[0])
        "chr" => Unary(Chr, args[0])
        "reverse" => Unary(Reverse, args[0])
        "cast" => Cast(args[0])
        "try_decimal" => Unary(TryDecimal, args[0])
        "try_number" => Unary(TryNumber, args[0])
        "nfkc" => Unary(Nfkc, args[0])
        "case_fold" => Unary(CaseFold, args[0])
        "try_timestamp" =>
          if args.get(1) is Some(pattern) {
            Binary(TryPatternedTimestamp, args[0], pattern)
          } else {
            Unary(TryTimestamp, args[0])
          }
        "parse_timestamp" => Binary(ParseTimestamp, args[0], args[1])
        "format_timestamp" => Binary(FormatTimestamp, args[0], args[1])
        "regex_match" => Binary(RegexMatch, args[0], args[1])
        "regex_extract" => Many(RegexExtract, args)
        "regex_replace" => Many(RegexReplace, args)
        "utf8_truncate" => Binary(Utf8Truncate, args[0], args[1])
        "decimal_divide" => {
          let obj = @decode.open_object(body).unwrap()
          let mode = @decode.text(@decode.lookup(obj, "rounding").unwrap()).unwrap()
          Binary(DecimalDivide(mode), args[0], args[1])
        }
        "quantize" => {
          let obj = @decode.open_object(body).unwrap()
          let mode = @decode.text(@decode.lookup(obj, "rounding").unwrap()).unwrap()
          Unary(Quantize(mode), args[0])
        }
        "not" => Unary(Not, args[0])
        "is_null" => Unary(IsNull, args[0])
        "not_null" => Unary(NotNull, args[0])
        "is_true" => Unary(IsTrue, args[0])
        "is_false" => Unary(IsFalse, args[0])
        "is_unknown" => Unary(IsUnknown, args[0])
        "add" => Binary(Add, args[0], args[1])
        "subtract" => Binary(Subtract, args[0], args[1])
        "multiply" => Binary(Multiply, args[0], args[1])
        "divide" => Binary(Divide, args[0], args[1])
        "safe_divide" => Binary(SafeDivide, args[0], args[1])
        "safe_add" => Binary(SafeAdd, args[0], args[1])
        "safe_subtract" => Binary(SafeSubtract, args[0], args[1])
        "safe_multiply" => Binary(SafeMultiply, args[0], args[1])
        "modulo" => Binary(Modulo, args[0], args[1])
        "exact_modulo" => Binary(ExactModulo, args[0], args[1])
        "integer_divide" => Binary(IntegerDivide, args[0], args[1])
        "pow" => Binary(Pow, args[0], args[1])
        "atan2" => Binary(Atan2, args[0], args[1])
        "log" => Binary(Log, args[0], args[1])
        "strpos" => Binary(Strpos, args[0], args[1])
        "date_diff" => Many(DateDifference, args)
        "make_date" => Many(MakeDate, args)
        "timestamp_diff" => Many(TimestampDifference, args)
        "date_add" => Many(DateAddition, args)
        "timestamp_add" => Many(TimestampAddition, args)
        "timestamp_sub" => Many(TimestampSubtraction, args)
        "date_trunc" => Binary(DateTruncate, args[0], args[1])
        "date_interval_add" => Many(DateIntervalAddition, args)
        "date_boundary_diff" => Many(DateBoundaryDifference, args)
        "date_boundary_trunc" => Binary(DateBoundaryTruncate, args[0], args[1])
        "timestamp_trunc" => Binary(TimestampTruncate, args[0], args[1])
        "extract_timestamp" => Binary(ExtractTimestamp, args[0], args[1])
        "contains" => Binary(Contains, args[0], args[1])
        "like" => Binary(Like, args[0], args[1])
        "starts_with" => Binary(StartsWith, args[0], args[1])
        "ends_with" => Binary(EndsWith, args[0], args[1])
        "eq" => Binary(Equal, args[0], args[1])
        "neq" => Binary(NotEqual, args[0], args[1])
        "is_distinct_from" => Binary(IsDistinctFrom, args[0], args[1])
        "lt" => Binary(Less, args[0], args[1])
        "lte" => Binary(LessEqual, args[0], args[1])
        "gt" => Binary(Greater, args[0], args[1])
        "gte" => Binary(GreaterEqual, args[0], args[1])
        "nullif" => Binary(NullIf, args[0], args[1])
        "in" => Binary(In, args[0], args[1])
        "not_in" => Binary(NotIn, args[0], args[1])
        "vector_score" => {
          let obj = @decode.open_object(body).unwrap()
          let metric = match
            @decode.text(@decode.lookup(obj, "metric").unwrap()).unwrap() {
            "cosine" => VectorMetric::Cosine
            "dot" => VectorMetric::Dot
            "l2" => VectorMetric::L2
            other => expression_fail(cursor, ExpressionNotImplemented(other))
          }
          VectorScore(metric, args[0], args[1])
        }
        "vector_concat" => VectorConcat(args)
        "and" => Many(And, args)
        "or" => Many(Or, args)
        "coalesce" => Many(Coalesce, args)
        "greatest" => Many(Greatest, args)
        "least" => Many(Least, args)
        "concat" => Many(Concat, args)
        "concat_strict" => Many(ConcatStrict, args)
        "between" => Many(Between, args)
        "replace" => Many(Replace, args)
        "repeat" => Many(Repeat, args)
        "translate" => Many(Translate, args)
        "instr" => Many(Instr, args)
        "split" => Many(Split, args)
        "split_part" => Many(SplitPart, args)
        "array_concat" => Many(ArrayConcat, args)
        "array_to_string" => Many(ArrayToString, args)
        "format_strings" => Many(FormatStrings, args)
        "to_json_string" => Many(ToJsonString, args)
        "json_value" => Many(JsonValue, args)
        "generate_array" => Many(GenerateArray, args)
        "substring" => Many(Substring, args)
        "left" => Many(LeftString, args)
        "right" => Many(RightString, args)
        "lpad" => Many(LPad, args)
        "rpad" => Many(RPad, args)
        "if" => Conditional(args[0], args[1], args[2])
        "case" => {
          let obj = @decode.open_object(body).unwrap()
          let simple = @decode.lookup(obj, "operand") is Some(_)
          let first = if simple { 1 } else { 0 }
          let count = args.length() - first
          let otherwise = if count % 2 == 1 {
            args[args.length() - 1]
          } else {
            guard implicit_else.get(@decode.tree_index(root, body).unwrap())
              is Some(null_contract) else {
              expression_fail(body, MissingTypeAnnotation)
            }
            if budget.nodes >= limits.max_nodes {
              expression_fail(body, ExpressionBudgetExceeded)
            }
            budget.nodes += 1
            {
              typed_owner: typed,
              body: TypedNull,
              contract: null_contract,
              source: body,
              location: @syntax.origin(syntax, body).unwrap(),
              uses_veca: false,
              text_bound: None,
              text_bounds,
              like_pattern: None,
            }
          }
          let clauses = []
          for i = first; i + 1 < args.length(); i = i + 2 {
            clauses.push((args[i], args[i + 1]))
          }
          if simple {
            SimpleCase(args[0], clauses, otherwise)
          } else {
            Case(clauses, otherwise)
          }
        }
        other => expression_fail(cursor, ExpressionNotImplemented(other))
      }
      completed[index] = {
        typed_owner: typed,
        body: lowered,
        contract,
        source: cursor,
        location: @syntax.origin(syntax, cursor).unwrap(),
        text_bound: text_bounds.get(index),
        text_bounds,
        like_pattern: like_patterns.bind(selected => selected.get(index)),
        uses_veca: match lowered {
          VectorScore(_, _, _) | VectorConcat(_) => true
          Unary(_, child) => child.uses_veca
          Property(child, _, _) => child.uses_veca
          Subscript(value, index) | ArrayOffset(value, index, _) =>
            value.uses_veca || index.uses_veca
          Array(children) => children.any(child => child.uses_veca)
          Object(fields) => fields.any(field => field.1.uses_veca)
          Cast(child) => child.uses_veca
          Binary(_, left, right) => left.uses_veca || right.uses_veca
          Many(_, children) => children.any(child => child.uses_veca)
          Conditional(condition, yes, no) =>
            condition.uses_veca || yes.uses_veca || no.uses_veca
          Case(clauses, otherwise) | SimpleCase(_, clauses, otherwise) =>
            (lowered is SimpleCase(operand, _, _) && operand.uses_veca) ||
            otherwise.uses_veca ||
            clauses.any(pair => pair.0.uses_veca || pair.1.uses_veca)
          Field(_, _)
          | Literal(_)
          | DateLiteral(_)
          | TypedNull
          | EmptyArray
          | CurrentTimestamp
          | CurrentDate => false
        },
      }
    }
    Ok(
      (completed.get(@decode.tree_index(root, root).unwrap()).unwrap(), budget),
    )
  } catch {
    ExpressionStop(issue) => Err(issue)
  }
}

///|
// Consume only the checked comparison annotation. This is not schema-directed
// Number admission to int64 and does not reinterpret the source Number token.
fn lower_comparison_literal(
  contract : @contract.Contract,
  body : @decode.Cursor,
  budget : ExpressionBudget,
) -> @value.CheckedValue raise ExpressionStop {
  let limits = budget.limits
  if contract.shape is @contract.Signed64 &&
    @decode.view(body) is NumberValue(number) &&
    @value.signed64_comparison_literal_value(number) is Some(value) {
    charge_bound_literal(budget, body, value)
    guard @value.recheck_runtime_value(value, contract, {
        max_nodes: limits.max_literal_nodes,
        max_depth: limits.max_depth,
        max_text_bytes: limits.max_literal_text_bytes,
      })
      is Some(checked) else {
      expression_fail(body, MissingTypeAnnotation)
    }
    return checked
  }
  charge_literal(budget, body)
  match
    @value.admit(contract, body, {
      max_nodes: limits.max_literal_nodes,
      max_depth: limits.max_depth,
      max_text_bytes: limits.max_literal_text_bytes,
    }) {
    Ok(value) => value
    Err(issue) => expression_fail(body, LiteralAdmission(issue))
  }
}

///|
/// Bind only the checker's immediate membership elements. A parameter hole is
/// not generic JSON substitution, and the emitted RHS remains one typed literal.
fn lower_membership_literal(
  typed : @typing.TypedExpression,
  index : Int32,
  parameters : Map[String, @value.CheckedValue],
  budget : ExpressionBudget,
  depth : Int32,
) -> @value.CheckedValue raise ExpressionStop {
  let node = @typing.node_at(typed, index).unwrap()
  let limits = budget.limits
  let count = @typing.child_count(typed, index).unwrap()
  if count > limits.max_nodes - budget.nodes ||
    budget.literal_nodes >= limits.max_literal_nodes ||
    (count > 0 && depth >= limits.max_depth) {
    expression_fail(node.source, ExpressionBudgetExceeded)
  }
  budget.nodes += count
  budget.literal_nodes += 1
  let values : Array[@value.Value] = []
  for i in 0..<count {
    expression_spend(budget, node.source)
    let child_index = @typing.child_at(typed, index, i).unwrap()
    let child = @typing.node_at(typed, child_index).unwrap()
    guard child.role == @typing.MembershipElement &&
      @typing.node_form(typed, child_index)
      is Some(@typing.Expression(tag, body)) else {
      expression_fail(child.source, MissingTypeAnnotation)
    }
    let value = match tag {
      "$param" => {
        let name = @decode.text(body).unwrap()
        guard parameters.get(name) is Some(value) else {
          expression_fail(child.source, MissingParameter(name))
        }
        charge_bound_literal(budget, child.source, value.value)
        value.value
      }
      "literal" => lower_comparison_literal(child.contract, body, budget).value
      other => expression_fail(child.source, ExpressionNotImplemented(other))
    }
    values.push(value)
  }
  guard @value.recheck_runtime_value(
      @value.array_value(values),
      node.contract,
      {
        max_nodes: limits.max_literal_nodes,
        max_depth: limits.max_depth,
        max_text_bytes: limits.max_literal_text_bytes,
      },
    )
    is Some(value) else {
    expression_fail(node.source, MissingTypeAnnotation)
  }
  value
}

///|
/// Read the original checked runtime bound retained at this exact occurrence.
/// It is neither an operational Host admission nor a completed preflight.
pub fn expression_text_bound(value : Expression) -> ExpressionTextBound? {
  value.text_bound
}

///|
fn original_expression_discharge(
  typed : @typing.TypedExpression,
  node_index : Int32,
  kind : @typing.ObligationKind,
  budget : ExpressionBudget,
  bound~ : (BoundPrepared, Int32)?,
) -> @context.ExpressionDischarge? raise ExpressionStop {
  guard bound is Some((bound, step)) &&
    bound.expression_context is Some((closure, stage)) else {
    return None
  }
  let identity = @context.expression_closure_identity(closure)
  for i in 0..<@context.expression_closure_count(closure) {
    expression_spend(budget, @syntax.tree(@typing.expression(typed)))
    let entry = @context.expression_closure_at(closure, i).unwrap()
    if @context.validation_site_location(entry.site).0 != stage {
      continue
    }
    let requirement = @context.validation_site_requirement(entry.site)
    if requirement.step != step ||
      !physical_equal(requirement.expression, typed) ||
      requirement.obligation.node_index != node_index ||
      requirement.obligation.kind != kind {
      continue
    }
    if @context.program_identity_producer_is_local(
        identity,
        stage,
        requirement.visit,
      )
      is Some(true) &&
      @context.program_identity_producer_at(identity, stage, requirement.visit)
      is Some(pipeline) &&
      physical_equal(bound.prepared.owner, pipeline) {
      return Some(entry.resolution)
    }
  }
  None
}

///|
fn regex_resolution_matches(
  operation : String,
  regex : @context.RegexPatternResolution,
) -> Bool {
  match @context.regex_pattern_operation(regex) {
    Match => operation == "regex_match"
    Extract(_) => operation == "regex_extract"
    Replace(_) => operation == "regex_replace"
  }
}

///|
fn original_expression_text_bound(
  bound : BoundPrepared,
  step : Int32,
  typed : @typing.TypedExpression,
  obligation : @typing.Obligation,
  budget : ExpressionBudget,
) -> ExpressionTextBound? raise ExpressionStop {
  guard original_expression_discharge(
      typed,
      obligation.node_index,
      obligation.kind,
      budget,
      bound=Some((bound, step)),
    )
    is Some(@context.Envelope(original)) else {
    return None
  }
  let pattern = match @typing.node_form(typed, obligation.node_index) {
    Some(@typing.Expression(operation, _)) if [
        "parse_timestamp", "try_timestamp", "format_timestamp", "regex_match", "regex_extract",
        "regex_replace",
      ].contains(operation) =>
      match
        original_expression_discharge(
          typed,
          obligation.node_index,
          @typing.PatternValidation(operation),
          budget,
          bound=Some((bound, step)),
        ) {
        Some(@context.Pattern(pattern)) => {
          let matches = match pattern {
            @context.Timestamp(_) =>
              ["parse_timestamp", "try_timestamp", "format_timestamp"].contains(
                operation,
              )
            @context.Regex(regex) => regex_resolution_matches(operation, regex)
            @context.Like(_) => false
          }
          if !matches {
            return None
          }
          Some(pattern)
        }
        _ => return None
      }
    _ => None
  }
  Some({ original, pattern, })
}

///|
/// The index belongs to this original typed expression, not a serialized node.
/// All lowered children share the same immutable private resolution map.
pub fn expression_text_bound_at(
  value : Expression,
  node_index : Int32,
) -> ExpressionTextBound? {
  guard @typing.node_at(value.typed_owner, node_index) is Some(node) &&
    @decode.tree_index(
      @syntax.tree(@typing.expression(value.typed_owner)),
      node.source,
    )
    is Some(index) else {
    return None
  }
  value.text_bounds.get(index)
}

///|
/// Constant-time inventory; no detached resolution array is allocated.
pub fn expression_text_bound_count(value : Expression) -> Int32 {
  value.text_bounds.length()
}

///|
/// Borrowed DATA from the SAME checked expression's original pattern owner.
/// The private expression constructor cannot issue this from a copied wire.
pub fn expression_like_pattern_source(value : Expression) -> String? {
  value.like_pattern.map(@context.like_pattern_source)
}
