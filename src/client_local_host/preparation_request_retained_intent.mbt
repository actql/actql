///|
// Private views of this Request's own parsed intent. They perform no Resource,
// current, permission or provider operation and cannot supply an input grant.
let submitted_request_source_reader : @source.JsonDataReader[@source.Node?] = {
  kind: value => {
    match value {
      None => 6
      Some(node) =>
        match node.value {
          @source.Null => 0
          @source.Bool(_) => 1
          @source.Number(_) => 2
          @source.String(_) => 3
          @source.Array(_) => 4
          @source.Object(_) => 5
        }
    }
  },
  boolean: value => {
    match value {
      Some({ value: @source.Bool(value), .. }) => value
      _ => false
    }
  },
  number_text: value => {
    match value {
      Some({ value: @source.Number(value), .. }) => value.to_string()
      _ => ""
    }
  },
  text: value => {
    match value {
      Some({ value: @source.String(value), .. }) => value
      _ => ""
    }
  },
  keys: value => {
    match value {
      Some({ value: @source.Object(fields), .. }) => {
        let keys = FixedArray::make(fields.length(), "")
        for index, field in fields {
          keys[index] = field.key
        }
        keys
      }
      _ => []
    }
  },
  length: value => {
    match value {
      Some({ value: @source.Array(values), .. }) => values.length()
      _ => 0
    }
  },
  field: (value, key) => {
    match value {
      Some({ value: @source.Object(fields), .. }) => {
        let mut selected : @source.Node? = None
        for field in fields {
          if field.key == key {
            selected = Some(field.value)
            break
          }
        }
        selected
      }
      Some({ value: @source.Array(values), .. }) => {
        let index = @string.parse_int(key) catch { _ => -1 }
        values.get(index)
      }
      _ => None
    }
  },
}

///|
priv struct ClientRequestQueryRefusalInputs {
  declarations : BytesView?
  parameters : BytesView?
}

///|
/// The retained-intent entrance preserves the existing Request's distinctions
/// between input, custody and typed semantic refusal.
pub(all) struct ClientRequestStructuralRefusal {
  issue : ClientRequestTerminalIssue
  document : BytesView
  parameters : BytesView?
}

///|
pub(all) enum ClientRequestRetainedIntentIssue {
  InvalidInput
  Preparation(ClientRequestPreparationIssue)
  Request(ClientRequestTerminalIssue)
  StructuralRefusal(ClientRequestStructuralRefusal)
}

///|
/// Admit the same canonical intent under the original Request before invoking
/// the existing Program or Source checker. The returned limits belong to that
/// check; the caller still owns policy callbacks and subsequent compilation.
pub fn[I] check_request_retained_submitted_intent(
  owner : ClientRequestPreparation[I],
  input : I,
  intent : @publication_host.ClientSubmittedIntent,
  environment : @checked.CheckEnvironment,
  publication : @source_publication.PreparedPublishedQueryEnvironment,
  public_primary~ : Bool,
  values_max_rows~ : Int32? = None,
) -> Result[
  @publication_host.ClientProgramPreparationLimits,
  ClientRequestRetainedIntentIssue,
] {
  match retain_request_submitted_intent(owner, input, intent) {
    Err(issue) => return Err(Preparation(issue))
    Ok(_) => ()
  }
  check_request_owned_submitted_intent(
    owner,
    input,
    environment,
    publication,
    public_primary~,
    values_max_rows~,
  )
}

///|
/// Continue an input already constructed on this Request. The same canonical
/// intent supplies the Native-decoder input and the later Run correspondence.
/// The caller still owns currentness, policy supplementation and compilation.
pub fn[I] check_request_owned_submitted_intent(
  owner : ClientRequestPreparation[I],
  input : I,
  environment : @checked.CheckEnvironment,
  publication : @source_publication.PreparedPublishedQueryEnvironment,
  public_primary~ : Bool,
  values_max_rows~ : Int32? = None,
) -> Result[
  @publication_host.ClientProgramPreparationLimits,
  ClientRequestRetainedIntentIssue,
] {
  let limits = match reserve_request_retained_intent_source(owner, input) {
    Err(issue) => return Err(Preparation(issue))
    Ok(value) => value
  }
  guard request_submitted_intent_original(owner, input) is Some(intent) else {
    return Err(Preparation(WrongPhase))
  }
  let original_wire = @utf8.encode(
    @publication_host.client_submitted_intent_wire(intent),
  )
  let source = match
    @source.parse_json_bytes_preserving(original_wire, {
      max_input_bytes: limits.max_input_bytes,
      max_nodes: limits.max_nodes,
      max_depth: limits.max_depth,
    }) {
    Err(_) => return Err(InvalidInput)
    Ok(value) => value
  }
  let reader = submitted_request_source_reader
  let source = Some(source)
  let kind = (reader.text)((reader.field)(source, "kind"))
  // Program and Source select the same observed default inventory. The Source
  // entrance selects it once below, after retaining its original document.
  let program_limits = if kind == "program" {
    request_default_program_preparation_limits(
      owner,
      input,
      structural_nodes=Some(limits.max_nodes),
    ) catch {
      issue => return Err(Request(issue))
    }
  } else {
    @publication_host.client_standard_program_preparation_limits()
  }
  let program_limits = { ..program_limits, values_max_rows, }
  let supplied = (reader.field)(source, "parameters")
  let supplied = if (reader.kind)(supplied) == 0 {
    None
  } else {
    Some(supplied)
  }
  let selected = (reader.field)(source, "input")
  let effect_limits = {
    ..@publication_host.client_standard_effect_computation_limits(),
    program: program_limits,
  }
  let prepared = if kind == "program" {
    Ok(
      prepare_request_native_computation_check(
        owner,
        input,
        selected,
        reader,
        environment,
        publication,
        [],
        program_limits,
        effect_limits,
        supplied~,
      ),
    ) catch {
      issue => Err(issue)
    }
  } else if kind == "aql" {
    Ok(
      prepare_request_default_source_computation_check(
        owner,
        input,
        selected,
        reader,
        environment,
        publication,
        [],
        program_limits.values_max_rows,
        effect_limits,
        supplied~,
        // The installed caller retains its original result convention.
        public_primary~,
      ),
    ) catch {
      issue => Err(issue)
    }
  } else {
    return Err(InvalidInput)
  }
  match prepared {
    Err(issue) => {
      if kind == "program" &&
        issue is Preparation(ProgramJson(Syntax(syntax))) &&
        owner.program_json is Some(program) &&
        program.structural_issue is Some(original) &&
        physical_equal(original, syntax) &&
        selected is Some(body) {
        // The admitted intent already verified the SDK's canonical input.
        // Its original spans supply the evidence without reading either tree again.
        let document = original_wire[body.span.start_byte:body.span.end_byte]
        let parameters = supplied
          .bind(node => node)
          .map(node => original_wire[node.span.start_byte:node.span.end_byte])
        return Err(StructuralRefusal({ issue, document, parameters, }))
      }
      if kind == "aql" && owner.query_syntax is Some(query) {
        let declarations = (reader.field)(selected, "parameterDeclarations")
        let parameters = supplied.bind(node => node)
        if declarations is Some(_) || parameters is Some(_) {
          // The same funded intent parse provides these original byte ranges.
          query.refusal_inputs = Some({
            declarations: declarations.map(node => {
              original_wire[node.span.start_byte:node.span.end_byte]
            }),
            parameters: parameters.map(node => {
              original_wire[node.span.start_byte:node.span.end_byte]
            }),
          })
        }
      }
      if kind == "aql" &&
        owner.query_syntax is None &&
        issue is CheckOutcome(@checked.Rejected(_)) &&
        owner.program_check is Some(child) &&
        @frontend.select_format(
          (reader.text)((reader.field)(selected, "format")),
        )
        is Ok(format) &&
        (format == @frontend.Json || format == @frontend.Yaml) {
        // Structured Sources have no Query syntax child. Borrow the text and
        // parameter slice from the same funded parse until the report is made.
        child.submitted_program = RejectedDocument(
          (reader.text)((reader.field)(selected, "text")),
          format,
          supplied
          .bind(node => node)
          .map(node => original_wire[node.span.start_byte:node.span.end_byte]),
        )
      }
      return Err(Request(issue))
    }
    Ok(_) => ()
  }
  // These checkers read the authored Program and Parameters directly from
  // this retained intent. JSON/YAML Source documents use the same structured
  // compiler as Program input. A lowered Query keeps its own Source child.
  let structured_source = kind == "aql" &&
    owner.source_input is None &&
    owner.query_syntax is None
  if (kind == "program" || structured_source) &&
    owner.program_check is Some(child) &&
    child.effect_limits is Some(_) {
    guard owner.submitted_intent is Some(original) &&
      physical_equal(original, intent) else {
      return Err(Preparation(ForeignOriginal))
    }
    if @publication_host.client_submitted_intent_requests_read_only(original) {
      return Err(Preparation(SourceInput(Source(ReadOnly))))
    }
    child.submitted_program = Submitted(original)
  }
  Ok(program_limits)
}
