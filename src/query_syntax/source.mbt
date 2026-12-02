///|
#derive(Eq, Debug)
pub(all) enum Resource {
  Tokens
  LiteralBytes
  Work
}

///|
pub(all) struct LexicalLimits {
  max_source_bytes : Int32
  max_tokens : Int32
  max_literal_bytes : Int32
  max_work : Int32
}

///|
#derive(Debug)
pub(all) enum Issue {
  InvalidLimits
  Syntax(String)
  AggregateOrderRequired
  Source(@origin.Issue)
  Lexical(LexicalIssue)
  Limit(Resource)
}

///|
#derive(Debug)
pub(all) struct Diagnostic {
  issue : Issue
  span : @span.Span?
}

///|
priv suberror LimitAbort {
  LimitAbort(Resource, Int32)
}

///|
priv struct Budget {
  caps : Array[Int32]
  used : Array[Int32]
}

///|
fn resource_index(resource : Resource) -> Int32 {
  match resource {
    Tokens => 0
    LiteralBytes => 1
    Work => 2
  }
}

///|
fn Budget::charge(
  self : Budget,
  resource : Resource,
  amount : Int32,
  at : Int32,
) -> Unit raise LimitAbort {
  let i = resource_index(resource)
  if amount < 0 || amount > self.caps[i] - self.used[i] {
    raise LimitAbort(resource, at)
  }
  self.used[i] += amount
}

///|
struct Tokens {
  document : @origin.Document
  tokens : Array[Token]
  usage : Array[Int32]
  identifiers : Map[String, String]
  // Set only while constructing actual scalar Call nodes from this source.
  // Shared CTE/set expressions retain this same parser-owned token original.
  mut integer_context_required : Bool
  // Count original unnamed outputs during their bounded construction.
  mut anonymous_output_demands : Int32
  // Saturation31 already exceeds every positive Int-sized builder node bound.
  // This is construction DATA, never a cardinality or language policy limit.
  mut anonymous_star_growth : Int32
  // Original constructor geometry. These are bounded DATA counters, not limits.
  mut namespace_events : Int32
  mut namespace_seed_fields : Int32
  mut namespace_field_factor : Int32
  mut namespace_added_fields : Int32
  mut namespace_references : Int32
  // Set only at parser-owned source/peer selection, never from a caller hint.
  mut published_namespace_possible : Bool
  mut rollup_items : Int32
  mut scalar_projections : Int32
}

///|
// Lexemes retain decoded spelling and original spans. Grammar-owned names use
// the common identifier contract, separately from STRING data values.
fn Tokens::identifier(self : Tokens, decoded : String) -> String {
  self.identifiers.get(decoded).unwrap()
}

///|
pub fn usage(tokens : Tokens, resource : Resource) -> Int32 {
  tokens.usage[resource_index(resource)]
}

///|
pub fn tokenize(
  text : String,
  limits : LexicalLimits,
  source_path~ : String = "<query>",
) -> Result[Tokens, Diagnostic] {
  scan_tokens(text, limits, source_path, false)
}

///|
// Routing validates the source envelope but lets the selected parser own
// its body grammar, including structural JSON string escapes.
fn scan_tokens(
  text : String,
  limits : LexicalLimits,
  source_path : String,
  first_only : Bool,
  query_route~ : Bool? = None,
  read_document~ : (String, Int32, String) -> Result[
    @origin.Document,
    @origin.Issue,
  ] = (text, max_bytes, path) => {
    @origin.document(text, max_bytes, source_path=path)
  },
  observe_work~ : ((Int32) -> Unit)? = None,
) -> Result[Tokens, Diagnostic] {
  let caps = [limits.max_tokens, limits.max_literal_bytes, limits.max_work]
  if limits.max_source_bytes < 0 || caps.any(n => n < 0 || n == 2147483647) {
    return Err({ issue: InvalidLimits, span: None, })
  }
  let document = match
    read_document(text, limits.max_source_bytes, source_path) {
    Ok(d) => d
    Err(e) => return Err({ issue: Source(e), span: None, })
  }
  let budget : Budget = { caps, used: [0, 0, 0], }
  let scanner : Scanner = { text, budget, offset: 0, byte_offset: 0, }
  let tokens : Array[Token] = []
  let identifiers : Map[String, String] = Map([])
  let mut sql_from = false
  let result = try {
    while true {
      let t = scanner.next()
      match t.value {
        QuotedName(decoded) | Parameter(decoded) =>
          if !identifiers.contains(decoded) {
            // Normalize once per spelling, after escape decoding and before
            // any clause resolves it. Bound input work and NFC byte expansion.
            budget.charge(Work, decoded.length(), t.start)
            let identifier = match @canonical.normalize_nfc_lf(decoded) {
              Ok(value) => value
              Err(_) => raise LexicalAbort(InvalidScalar, t.start)
            }
            let extra = @utf8.encode(identifier).length() -
              @utf8.encode(decoded).length()
            if extra > 0 {
              budget.charge(LiteralBytes, extra, t.start)
            }
            identifiers[decoded] = identifier
          }
        _ => ()
      }
      tokens.push(t)
      if tokens.length() == 1 {
        sql_from = query_route == Some(true) && keyword(t, "FROM")
      }
      // A selected query keeps one scanner and budget. Inspect the second
      // token of a SQL FROM head, then stop at a foreign Source or Pipe.
      let rejected_route = match query_route {
        Some(sql_only) if tokens.length() == 1 =>
          !query_head(t) ||
          (sql_only && !sql_from && t.value != Symbol(40) && !sql_head(t))
        Some(true) if sql_from =>
          if tokens.length() == 2 {
            !keyword(t, "UNNEST")
          } else {
            t.value == Pipe
          }
        _ => false
      }
      if (first_only && !sql_from) || rejected_route || t.value == End {
        break
      }
    }
    Ok({
      document,
      tokens,
      usage: budget.used,
      identifiers,
      integer_context_required: false,
      anonymous_output_demands: 0,
      anonymous_star_growth: 0,
      namespace_events: 0,
      namespace_seed_fields: 0,
      namespace_field_factor: 1,
      namespace_added_fields: 0,
      namespace_references: 0,
      published_namespace_possible: false,
      rollup_items: 0,
      scalar_projections: 0,
    })
  } catch {
    LexicalAbort(issue, at) =>
      Err({
        issue: Lexical(issue),
        span: @origin.position(document, at).map(_ => {
          @origin.span(@origin.range(document, at, at).unwrap())
        }),
      })
    LimitAbort(resource, at) =>
      Err({
        issue: Limit(resource),
        span: @origin.position(document, at).map(_ => {
          @origin.span(@origin.range(document, at, at).unwrap())
        }),
      })
    _ => Err({ issue: Lexical(UnexpectedToken), span: None, })
  }
  if observe_work is Some(observe) {
    observe(budget.used[resource_index(Work)])
  }
  result
}

///|
pub fn tokenize_bytes(
  bytes : Bytes,
  limits : LexicalLimits,
  source_path~ : String = "<query>",
) -> Result[Tokens, Diagnostic] {
  if bytes.length() > limits.max_source_bytes {
    return Err({ issue: Source(@origin.InputLimit), span: None, })
  }
  let text = @utf8.decode(bytes[:], ignore_bom=false) catch {
    _ => return Err({ issue: Source(@origin.InvalidUtf8), span: None, })
  }
  tokenize(text, limits, source_path~)
}

///|
pub fn token_count(tokens : Tokens) -> Int32 {
  tokens.tokens.length()
}

///|
pub fn token_at(tokens : Tokens, index : Int32) -> Token? {
  if index < 0 || index >= tokens.tokens.length() {
    None
  } else {
    Some(tokens.tokens[index])
  }
}

///|
pub fn token_origin(tokens : Tokens, index : Int32) -> @origin.Origin? {
  match token_at(tokens, index) {
    Some(t) => Some(@origin.range(tokens.document, t.start, t.end).unwrap())
    None => None
  }
}

///|
// Every represented field/array count is Int-indexed. Saturation retains a
// conservative construction ceiling; it never rejects syntax or grants space.
fn namespace_count_add(left : Int32, right : Int32) -> Int32 {
  (left.to_int64() + right.to_int64()).min(2147483647L).to_int()
}
