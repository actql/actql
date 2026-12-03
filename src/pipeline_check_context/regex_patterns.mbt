///|
#derive(Eq, Debug)
pub(all) struct RegexPatternLimits {
  max_work : Int32
  max_text_bytes : Int32
  max_ast_bytes : Int32
  max_ast_nodes : Int32
  max_pattern_depth : Int32
}

///|
#derive(Eq, Debug)
pub(all) enum RegexPatternIssue {
  InvalidLimits
  BudgetExceeded
  MissingPolicy(Int32)
  MissingBindings(Int32)
  InvalidSite(Int32)
  InvalidArgument(Int32, String)
  PatternCeiling(Int32)
  UnknownCapture(Int32)
  MultipleCaptures(Int32)
  Pattern(Int32, @regex.Issue)
  Replacement(Int32, @replacement.Issue)
  SqlReplacement(Int32, @replacement.Issue)
  SqlReplacementCapture(Int32)
}

///|
pub(all) enum RegexOperation {
  Match
  Extract(Int32)
  Replace(@replacement.Replacement)
}

///|
#derive(Eq, Debug)
pub(all) struct RegexPatternUsage {
  work : Int32
  text_bytes : Int32
  ast_bytes : Int32
  ast_nodes : Int32
}

///|
struct RegexPatternResolution {
  site : ExpressionValidationSite
  pattern : @regex.Pattern
  operation : RegexOperation
  flags : String?
  pattern_parameter : @parameter.BoundParameter?
  option_parameter : @parameter.BoundParameter?
  policy : @environment.TextTime
}

///|
struct RegexPatternChecks {
  context : ExpressionValidationContext
  entries : Array[RegexPatternResolution]
  usage : RegexPatternUsage
}

///|
priv struct RegexBudget {
  mut work : Int32
}

///|
priv suberror RegexStop {
  RegexStop(RegexPatternIssue)
}

///|
fn regex_spend(b : RegexBudget, n : Int32) -> Unit raise RegexStop {
  if n > b.work {
    raise RegexStop(BudgetExceeded)
  }
  b.work -= n
}

///|
fn[T] regex_decoded(
  v : Result[T, @decode.Issue],
  i : Int32,
) -> T raise RegexStop {
  match v {
    Ok(v) => v
    Err(_) => raise RegexStop(InvalidSite(i))
  }
}

///|
priv enum StaticRegexValue {
  Text(String)
  Number(Double)
}

///|
fn regex_argument(
  site : ExpressionValidationSite,
  body : @decode.ObjectView,
  name : String,
  i : Int32,
  b : RegexBudget,
) -> (StaticRegexValue, @parameter.BoundParameter?) raise RegexStop {
  regex_spend(b, 1)
  let source = regex_decoded(@decode.required(body, name), i)
  let source = regex_decoded(@decode.open_object(source), i)
  if @decode.lookup(source, "literal") is Some(v) {
    let value = match @decode.view(v) {
      TextValue(v) => Text(v)
      NumberValue(v) => Number(v)
      _ => raise RegexStop(InvalidArgument(i, name))
    }
    return (value, None)
  }
  let parameter = regex_decoded(
    @decode.text(regex_decoded(@decode.required(source, "$param"), i)),
    i,
  )
  let index = match validation_site_parameters(site).bound {
    Some(v) => v
    None => raise RegexStop(MissingBindings(i))
  }
  let values = @references.bound_values(index)
  let (entry, remaining) = match
    search_bound_parameter(
      parameter,
      @parameter.bound_value_count(values),
      position => @parameter.bound_value_at(values, position),
      b.work,
    ) {
    Ok(value) => value
    Err(_) => raise RegexStop(BudgetExceeded)
  }
  b.work = remaining
  match entry {
    Some(value) => {
      let decoded = match value.value.value {
        @value.Text(text) => Text(text)
        @value.Number(number) => Number(number)
        _ => raise RegexStop(InvalidArgument(i, name))
      }
      (decoded, Some(value))
    }
    None => raise RegexStop(MissingBindings(i))
  }
}

///|
fn regex_text(
  value : StaticRegexValue,
  i : Int32,
  name : String,
) -> String raise RegexStop {
  match value {
    Text(v) => v
    _ => raise RegexStop(InvalidArgument(i, name))
  }
}

///|
/// Admit patterns and static regex options from the same owned expression visit.
/// Profile and output-envelope obligations remain pending in the retained context.
pub fn check_regex_patterns(
  context : ExpressionValidationContext,
  limits : RegexPatternLimits,
) -> Result[RegexPatternChecks, RegexPatternIssue] {
  if limits.max_work < 0 ||
    limits.max_text_bytes < 0 ||
    limits.max_ast_bytes < 0 ||
    limits.max_ast_nodes < 0 ||
    limits.max_pattern_depth < 0 ||
    limits.max_pattern_depth > 1073741822 {
    return Err(InvalidLimits)
  }
  let before = context.usage
  if before.work > limits.max_work || before.text_bytes > limits.max_text_bytes {
    return Err(BudgetExceeded)
  }
  let b : RegexBudget = { work: limits.max_work - before.work, }
  let mut text = before.text_bytes
  let mut ast_bytes = 0
  let mut ast_nodes = 0
  let entries : Array[RegexPatternResolution] = []
  try {
    for i in 0..<expression_validation_count(context) {
      regex_spend(b, 1)
      let site = expression_validation_at(context, i).unwrap()
      let requirement = validation_site_requirement(site)
      let op = match requirement.obligation.kind {
        PatternValidation(op) if op == "regex_match" ||
          op == "regex_extract" ||
          op == "regex_replace" => op
        _ => continue
      }
      let policy = match context.text_time {
        Some(v) => v
        None => raise RegexStop(MissingPolicy(i))
      }
      let body = match
        @typing.node_form(
          requirement.expression,
          requirement.obligation.node_index,
        ) {
        Some(@typing.Expression(tag, body)) if tag == op => body
        _ => raise RegexStop(InvalidSite(i))
      }
      let body = regex_decoded(@decode.open_object(body), i)
      let flags = match @decode.lookup(body, "flags") {
        None => None
        Some(v) => {
          let flags = regex_decoded(@decode.text(v), i)
          regex_spend(b, flags.length())
          // Retain authored order and absent versus empty; typing has checked the set.
          if !["", "m", "s", "ms", "sm"].contains(flags) {
            raise RegexStop(InvalidArgument(i, "flags"))
          }
          if flags.length() > limits.max_text_bytes - text {
            raise RegexStop(BudgetExceeded)
          }
          text += flags.length()
          Some(flags)
        }
      }
      let (value, pattern_parameter) = regex_argument(
        site, body, "pattern", i, b,
      )
      let source = regex_text(value, i, "pattern")
      regex_spend(b, source.length())
      let ceiling = @text_policy.ceiling_value(
        @text_policy.ceiling(
          @environment.text_time_policy(policy),
          "max_pattern_bytes",
        ).unwrap(),
      )
      let bytes = match @scalar.admit_utf8_length64(source, ceiling) {
        Ok(n) => n
        Err(_) => raise RegexStop(PatternCeiling(i))
      }
      if bytes > (limits.max_text_bytes - text).to_int64() {
        raise RegexStop(BudgetExceeded)
      }
      let bytes = bytes.to_int()
      regex_spend(b, bytes)
      let pattern = match
        @regex.parse(source, {
          max_input_bytes: bytes,
          max_nodes: b.work,
          max_depth: limits.max_pattern_depth,
          max_ast_bytes: limits.max_ast_bytes - ast_bytes,
          max_ast_nodes: Int32::min(limits.max_ast_nodes - ast_nodes, b.work),
        }) {
        Ok(v) => v
        Err(@regex.BudgetExceeded) => raise RegexStop(BudgetExceeded)
        Err(e) => raise RegexStop(Pattern(i, e))
      }
      let (_, out, nodes) = @regex.usage(pattern)
      regex_spend(b, nodes)
      text += bytes
      ast_bytes += out
      ast_nodes += nodes
      let (operation, option_parameter) = if op == "regex_extract" &&
        @decode.lookup(body, "capture") is None {
        // The closed SQL form selects the whole match or its sole group.
        // Use the original parsed pattern, including invocation Parameters.
        regex_spend(b, 1)
        let capture = @regex.capture_count(pattern)
        if capture > 1 {
          raise RegexStop(MultipleCaptures(i))
        }
        (RegexOperation::Extract(capture), None)
      } else if op == "regex_extract" {
        let (value, parameter) = regex_argument(site, body, "capture", i, b)
        let n = match value {
          Number(n) => n
          _ => raise RegexStop(InvalidArgument(i, "capture"))
        }
        if @scalar.read_integer_number(n) is None || n < 0.0 {
          raise RegexStop(InvalidArgument(i, "capture"))
        }
        if n > @regex.capture_count(pattern).to_double() {
          raise RegexStop(UnknownCapture(i))
        }
        (RegexOperation::Extract(n.to_int()), parameter)
      } else if op == "regex_replace" {
        let (value, parameter) = regex_argument(site, body, "replacement", i, b)
        let source = regex_text(value, i, "replacement")
        regex_spend(b, source.length())
        let bytes = match
          @scalar.admit_utf8_length(source, limits.max_text_bytes - text) {
          Ok(n) => n
          Err(_) => raise RegexStop(BudgetExceeded)
        }
        regex_spend(b, bytes)
        let syntax = match @decode.lookup(body, "dialect") {
          None => @replacement.Actql
          Some(data) => {
            regex_spend(b, 1)
            guard @decode.text(data) is Ok("googlesql") else {
              raise RegexStop(InvalidArgument(i, "dialect"))
            }
            @replacement.GoogleSql
          }
        }
        let replacement = match
          @replacement.parse(
            source,
            {
              max_input_bytes: bytes,
              max_parts: b.work,
              max_ast_bytes: limits.max_ast_bytes - ast_bytes,
              max_ast_nodes: Int32::min(
                limits.max_ast_nodes - ast_nodes,
                b.work,
              ),
            },
            syntax~,
          ) {
          Ok(v) => v
          Err(@replacement.BudgetExceeded) => raise RegexStop(BudgetExceeded)
          Err(e) =>
            raise RegexStop(
              if syntax == @replacement.GoogleSql {
                SqlReplacement(i, e)
              } else {
                Replacement(i, e)
              },
            )
        }
        if @replacement.stats(replacement).max_capture_index >
          @regex.capture_count(pattern) {
          raise RegexStop(
            if syntax == @replacement.GoogleSql {
              SqlReplacementCapture(i)
            } else {
              UnknownCapture(i)
            },
          )
        }
        let (_, out, nodes) = @replacement.usage(replacement)
        regex_spend(b, nodes)
        text += bytes
        ast_bytes += out
        ast_nodes += nodes
        (RegexOperation::Replace(replacement), parameter)
      } else {
        (RegexOperation::Match, None)
      }
      entries.push({
        site,
        pattern,
        operation,
        flags,
        pattern_parameter,
        option_parameter,
        policy,
      })
    }
    Ok({
      context,
      entries,
      usage: {
        work: limits.max_work - b.work,
        text_bytes: text,
        ast_bytes,
        ast_nodes,
      },
    })
  } catch {
    RegexStop(e) => Err(e)
  }
}

///|
pub fn regex_pattern_context(
  v : RegexPatternChecks,
) -> ExpressionValidationContext {
  v.context
}

///|
pub fn regex_pattern_count(v : RegexPatternChecks) -> Int32 {
  v.entries.length()
}

///|
pub fn regex_pattern_at(
  v : RegexPatternChecks,
  i : Int32,
) -> RegexPatternResolution? {
  v.entries.get(i)
}

///|
pub fn regex_pattern_usage(v : RegexPatternChecks) -> RegexPatternUsage {
  v.usage
}

///|
pub fn regex_pattern_site(
  v : RegexPatternResolution,
) -> ExpressionValidationSite {
  v.site
}

///|
pub fn regex_pattern_ast(v : RegexPatternResolution) -> @regex.Pattern {
  v.pattern
}

///|
pub fn regex_pattern_operation(v : RegexPatternResolution) -> RegexOperation {
  v.operation
}

///|
pub fn regex_pattern_flags(v : RegexPatternResolution) -> String? {
  v.flags
}

///|
pub fn regex_pattern_parameter(
  v : RegexPatternResolution,
) -> @parameter.BoundParameter? {
  v.pattern_parameter
}

///|
pub fn regex_option_parameter(
  v : RegexPatternResolution,
) -> @parameter.BoundParameter? {
  v.option_parameter
}

///|
pub fn regex_pattern_policy(
  v : RegexPatternResolution,
) -> @environment.TextTime {
  v.policy
}
