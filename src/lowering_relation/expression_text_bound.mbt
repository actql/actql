///|
/// The original occurrence-bound resolution, retained by lowering only after
/// producer and typed-node identity checks. This view is not Host admission.
struct ExpressionTextBound {
  original : @context.TextBoundResolution
  pattern : @context.PatternResolution?
}

///|
pub fn text_bound_output(value : ExpressionTextBound) -> @text_bounds.Output {
  @context.text_bound_output(value.original)
}

///|
pub fn text_bound_policy(value : ExpressionTextBound) -> @environment.TextTime {
  @context.text_bound_policy(value.original)
}

///|
/// Preserve the original typed filter identity without exposing a checker site.
pub fn text_bound_filter(
  value : ExpressionTextBound,
) -> @typing.TypedExpression? {
  let requirement = @context.validation_site_requirement(
    @context.text_bound_site(value.original),
  )
  requirement.filter.map(filter => filter.expression)
}

///|
/// The actual checked pattern attached to the same typed occurrence and producer.
/// No wire reparse, Parameter rebind or pattern issuance occurs at execution.
pub fn text_bound_timestamp_pattern(
  value : ExpressionTextBound,
) -> @timestamp.Pattern? {
  if value.pattern is Some(@context.Timestamp(pattern)) {
    Some(@context.timestamp_pattern_ast(pattern))
  } else {
    None
  }
}

///|
/// The exact checked regex and its authored flags remain sidecar data of this
/// occurrence. The runtime receives the original AST without another parser.
pub fn text_bound_regex_pattern(
  value : ExpressionTextBound,
) -> (@regex.Pattern, String?)? {
  if value.pattern is Some(@context.Regex(pattern)) &&
    @context.regex_pattern_operation(pattern) is @context.Match {
    Some(
      (
        @context.regex_pattern_ast(pattern),
        @context.regex_pattern_flags(pattern),
      ),
    )
  } else {
    None
  }
}

///|
/// The capture index is the Check-owned literal or bound Parameter result.
pub fn text_bound_regex_extract(
  value : ExpressionTextBound,
) -> (@regex.Pattern, String?, Int32)? {
  if value.pattern is Some(@context.Regex(pattern)) &&
    @context.regex_pattern_operation(pattern) is @context.Extract(capture) {
    Some(
      (
        @context.regex_pattern_ast(pattern),
        @context.regex_pattern_flags(pattern),
        capture,
      ),
    )
  } else {
    None
  }
}

///|
/// Both ASTs and the flags belong to the original checked occurrence.
pub fn text_bound_regex_replace(
  value : ExpressionTextBound,
) -> (@regex.Pattern, String?, @replacement.Replacement)? {
  if value.pattern is Some(@context.Regex(pattern)) &&
    @context.regex_pattern_operation(pattern) is @context.Replace(replacement) {
    Some(
      (
        @context.regex_pattern_ast(pattern),
        @context.regex_pattern_flags(pattern),
        replacement,
      ),
    )
  } else {
    None
  }
}

///|
/// Bound constructed Text from the original checked input and literal terms.
/// Keep evaluation and its Fragment inventory independent of this output quote.
/// Return the remaining work even if the quote is refused.
pub fn expression_text_output_bytes(
  expression : Expression,
  input_bytes : Int32,
  max_bytes : Int32,
  depth : Int32,
  work : Int32,
) -> (Int32?, Int32) {
  let remaining = Ref(work)
  let quote = expression_text_output_bytes_with_work(
    expression, input_bytes, max_bytes, depth, remaining,
  )
  (quote, remaining.val)
}

///|
fn expression_text_output_bytes_with_work(
  expression : Expression,
  input_bytes : Int32,
  max_bytes : Int32,
  depth : Int32,
  work : Ref[Int32],
) -> Int32? {
  guard input_bytes >= 0 &&
    input_bytes <= max_bytes &&
    depth >= 0 &&
    work.val > 0 else {
    return None
  }
  work.val -= 1
  let child_quote = fn(child) {
    expression_text_output_bytes_with_work(
      child,
      input_bytes,
      max_bytes,
      depth - 1,
      work,
    )
  }
  match expression.body {
    Field(_, @relation.InputField(_)) => Some(input_bytes)
    Literal(value) =>
      match value.value {
        @value.Text(text) =>
          @scalar.utf8_length_within(text, Int32::min(work.val, max_bytes)).map(bytes => {
              work.val -= bytes
              bytes
            },
          )
        @value.Null => Some(0)
        _ => None
      }
    TypedNull => Some(0)
    Many(Concat | ConcatStrict, children) => {
      let mut sum = 0
      for child in children {
        guard child_quote(child) is Some(bytes) && bytes <= max_bytes - sum else {
          return None
        }
        sum += bytes
      }
      Some(sum)
    }
    Conditional(_, yes, no) => {
      guard child_quote(yes) is Some(left) && child_quote(no) is Some(right) else {
        return None
      }
      Some(Int32::max(left, right))
    }
    Case(clauses, otherwise) | SimpleCase(_, clauses, otherwise) => {
      guard child_quote(otherwise) is Some(fallback) else { return None }
      let mut largest = fallback
      for (_, branch) in clauses {
        guard child_quote(branch) is Some(bytes) else { return None }
        largest = Int32::max(largest, bytes)
      }
      Some(largest)
    }
    _ => None
  }
}
