///|
// Domain DATA on the existing Request, not a new Resource or cleanup owner.
priv struct ClientRequestQuerySyntax {
  document : String
  format : @frontend.Format
  source_path : String
  lexical_work : Int32?
  quote : (Int64, Int64)
  // Reuse the existing outcome slot for the original success or failure.
  mut query : Result[@query_syntax.Query, ClientRequestQuerySyntaxIssue]?
  mut known_work : Int64
  mut counters_complete : Bool
  mut lowering : ClientRequestQueryLowering?
  mut refusal_inputs : ClientRequestQueryRefusalInputs?
}

///|
pub(all) suberror ClientRequestQuerySyntaxIssue {
  Request(ClientRequestPreparationIssue)
  Frontend(@frontend.Issue)
  Work(@resources.PreparationWorkIssue)
  Overflow
}

///|
// One coarse input-proportional envelope for the original document index,
// decoded token/identifier storage, syntax records and live parsing overlap.
// The original borrowed source String is not another owned input. This uses
// the existing shared representation tariff, not a wrapper census or a heap
// measurement. Catalog/Context/lowering and external backing are separate.
fn request_query_syntax_data_bytes(
  document : String,
  lexical_work~ : Int32? = None,
) -> Int64? {
  let units = document.length().to_int64() + 1L
  guard @execution.preparation_representation_cost({
      record_headers: 4L * units,
      reference_slots: 12L * units,
      // The Tokens owner includes the ROLLUP and scalar-projection counts.
      scalar_words: 20L * units + 11L,
      owned_utf16_units: 4L * units,
      owned_wire_bytes: 4L * units,
    })
    is Some(bytes) else {
    return None
  }
  if lexical_work is None {
    return Some(bytes)
  }
  // Coheld original and selected Lexical/Expression/Query limit records:
  // 3H/3R/10W. The Request fixed control already backs the original Some.
  guard @execution.preparation_representation_cost({
      record_headers: 3L,
      reference_slots: 3L,
      scalar_words: 10L,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    })
    is Some(controls) else {
    return None
  }
  @execution.checked_preparation_add_product(bytes, controls, 1L)
}

///|
/// The completed immutable query original, not a currentness/Run permission.
/// No external callback or constructor is entered by this DATA projection.
pub fn[I] prepared_request_query_syntax(
  owner : ClientRequestPreparation[I],
  input : I,
) -> @query_syntax.Query raise ClientRequestQuerySyntaxIssue {
  guard owner.input is Some(original) && physical_equal(original, input) else {
    raise Request(ForeignOriginal)
  }
  guard owner.phase == QuerySyntaxParsed &&
    owner.query_syntax is Some(selected) &&
    selected.query is Some(Ok(query)) else {
    raise Request(WrongPhase)
  }
  query
}

///|
/// Original declared counter DATA, including an explicitly incomplete prefix.
/// This does not report total preparation work, physical stop or permission.
pub fn[I] request_query_syntax_work(
  owner : ClientRequestPreparation[I],
  input : I,
) -> (Int64, Bool) raise ClientRequestQuerySyntaxIssue {
  guard owner.input is Some(original) && physical_equal(original, input) else {
    raise Request(ForeignOriginal)
  }
  guard (owner.phase == QuerySyntaxParsed || owner.phase == QuerySyntaxFailed) &&
    owner.query_syntax is Some(selected) else {
    raise Request(WrongPhase)
  }
  (selected.known_work, selected.counters_complete)
}

///|
/// Fund and parse the selected SQL/Pipe syntax on this SAME original Request.
/// A declined grow retains its original document/format/quote. The successful
/// query is the original next lowerer's input, not a checked/runnable Program.
pub fn[I] parse_request_query_syntax(
  owner : ClientRequestPreparation[I],
  input : I,
  document : String,
  format : @frontend.Format,
  source_path~ : String = "<source>",
  lexical_work~ : Int32? = None,
) -> @query_syntax.Query raise ClientRequestQuerySyntaxIssue {
  if !request_intent_input_ready(owner) ||
    (owner.phase != Open && owner.phase != QuerySyntaxQuoted) {
    raise Request(WrongPhase)
  }
  guard owner.input is Some(original) && physical_equal(original, input) else {
    raise Request(ForeignOriginal)
  }
  let source = if owner.source_input is Some(_) {
    guard request_source_input_original(owner) is Some(source) else {
      raise Request(ForeignOriginal)
    }
    let parts = match @publication_host.client_source_input_parts(source) {
      Err(issue) => raise Request(SourceInput(Source(issue)))
      Ok(parts) => parts
    }
    if parts.0 != document || parts.1 != format {
      raise Request(ForeignOriginal)
    }
    Some(source)
  } else {
    None
  }
  if format != @frontend.Sql && format != @frontend.Text {
    raise Frontend(@frontend.InvalidFormat)
  }
  if owner.phase == Open {
    guard request_query_syntax_data_bytes(document, lexical_work~)
      is Some(bytes) else {
      raise Overflow
    }
    let (r, e) = match
      @resources.preparation_capacity_working_extents(owner.capacity, input) {
      Err(issue) => raise Request(Capacity(issue))
      Ok(value) => value
    }
    guard @execution.checked_preparation_add_product(r, bytes, 1L) is Some(r) &&
      @execution.checked_preparation_add_product(e, bytes, 1L) is Some(e) else {
      raise Overflow
    }
    owner.query_syntax = Some({
      document,
      format,
      source_path,
      lexical_work,
      quote: (r, e),
      query: None,
      known_work: 0L,
      counters_complete: false,
      lowering: None,
      refusal_inputs: None,
    })
    owner.phase = QuerySyntaxQuoted
  }
  guard owner.query_syntax is Some(selected) &&
    selected.document == document &&
    selected.format == format &&
    selected.source_path == source_path &&
    selected.lexical_work == lexical_work else {
    raise Request(ForeignOriginal)
  }
  owner.phase = Selecting
  match
    @resources.reserve_working_preparation_phase(
      owner.capacity,
      input,
      selected.quote.0,
      selected.quote.1,
    ) {
    Err(issue) => {
      owner.phase = QuerySyntaxQuoted
      raise Request(Capacity(issue))
    }
    Ok(_) => ()
  }
  let program_limits = match owner.computation_limits {
    Some(selected) => selected
    None => {
      // Standalone legacy callers have no separately selected intake. Retain
      // its default once in the same existing slot, after the actual grow.
      let selected = @publication_host.client_standard_program_preparation_limits()
      owner.computation_limits = Some(selected)
      selected
    }
  }
  let syntax_limits = @publication_host.client_program_query_syntax_limits(
    program_limits,
  )
  let syntax_limits = match selected.lexical_work {
    None => syntax_limits
    Some(maximum) => {
      let lexical = { ..syntax_limits.lexical, max_work: maximum, }
      {
        ..syntax_limits,
        lexical,
        expression: { ..syntax_limits.expression, lexical, },
      }
    }
  }
  let work = match
    @resources.begin_preparation_phase_work64(
      owner.capacity,
      input,
      @resources.LexicalScan,
      @frontend.query_syntax_work_limit(limits=Some(syntax_limits)),
    ) {
    Err(issue) => {
      owner.phase = QuerySyntaxFailed
      raise Work(issue)
    }
    Ok(value) => value
  }
  // The existing parser observer reports actual work after its own guards.
  // A Source wrapper's pre-work refusal cannot manufacture a parser call.
  let calls = Ref(0L)
  let (outcome, known, complete) = match source {
    None =>
      @frontend.observe_parse_query(
        selected.document,
        selected.format,
        source_path=selected.source_path,
        calls_out=Some(calls),
        limits=Some(syntax_limits),
      )
    Some(source) =>
      match
        @publication_host.observe_client_source_input_query(
          source,
          source_path=selected.source_path,
          calls_out=Some(calls),
          limits=Some(syntax_limits),
        ) {
        Ok(observed) => observed
        Err(issue) => {
          let closed = @resources.finish_preparation_phase_work64(work)
          owner.phase = QuerySyntaxFailed
          match closed {
            Err(failure) => raise Work(failure)
            Ok(_) => {
              let failure = ClientRequestQuerySyntaxIssue::Request(
                SourceInput(Source(issue)),
              )
              selected.query = Some(Err(failure))
              raise failure
            }
          }
        }
      }
  }
  owner._observed_query_parse_calls += calls.val
  selected.known_work = known
  selected.counters_complete = complete
  let charged = @resources.spend_preparation_phase_work64(work, known)
  let closed = @resources.finish_preparation_phase_work64(work)
  owner.phase = QuerySyntaxFailed
  match charged {
    Err(issue) => raise Work(issue)
    Ok(_) => ()
  }
  match closed {
    Err(issue) => raise Work(issue)
    Ok(_) => ()
  }
  let result = outcome.map_err(issue => {
    ClientRequestQuerySyntaxIssue::Frontend(issue)
  })
  selected.query = Some(result)
  match result {
    Ok(query) => {
      owner.phase = QuerySyntaxParsed
      query
    }
    Err(issue) => raise issue
  }
}

///|
// Same raw lexical unit as Scanner.advance and first-spelling normalization.
// No traversal or Resource grant; keep the original signed-Int headroom.
fn request_source_lexical_work(document : String) -> Int32? {
  let units = document.length().to_int64()
  if units > 1073741823L {
    None
  } else {
    Some((2L * units).to_int())
  }
}
