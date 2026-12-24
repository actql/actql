///|
/// Read-only outbound codec for the initial non-reasoning Chat HTTP profile.
/// The installed Host owns model/endpoint selection. This function issues no
/// installation, capacity, Entry, capture, completion or transmission grant.
/// Physical driving must retain the original request and fund this preparation.
pub fn project_http_chat_request(
  provider : AdmittedModelProvider,
  request : ModelRequest,
  model_id : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_frames : Int32,
  max_work : Int32,
  mode~ : PortableGenerationHttp = default_portable_generation_http(),
) -> Result[(String, String, String, String, String), ChatProjectionIssue] {
  if model_id.is_empty() {
    return Err(Unsupported)
  }
  let cursor = match
    start_chat_projection(
      provider, request, max_bytes, max_nodes, max_depth, max_frames, max_work,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  while true {
    match advance_chat_projection(cursor) {
      Ok(Some(_)) => return finish_http_chat_projection(cursor, model_id, mode)
      Ok(None) => ()
      Err(issue) => {
        retire_chat_projection(cursor)
        return Err(issue)
      }
    }
  } nobreak {
    Err(Limit)
  }
}

///|
fn finish_http_chat_projection(
  cursor : ChatProjection,
  model_id : String,
  mode : PortableGenerationHttp,
) -> Result[(String, String, String, String, String), ChatProjectionIssue] {
  guard cursor.phase is Ready(value) &&
    cursor.request is Some(request) &&
    !model_id.is_empty() else {
    retire_chat_projection(cursor)
    return Err(ForeignRequest)
  }
  defer retire_chat_projection(cursor)
  match
    emit_http_chat_request(
      request,
      value,
      model_id,
      mode,
      cursor.max_bytes,
      cursor.max_nodes,
      cursor.max_depth,
      cursor.max_frames,
      cursor.max_work - cursor.work,
    ) {
    Ok(wire) => Ok((wire, value.3, value.4, value.5, value.6))
    Err(issue) => Err(issue)
  }
}

///|
fn emit_http_chat_request(
  request : ModelRequest,
  value : (String, String, String, String, String, String, String),
  model_id : String,
  mode : PortableGenerationHttp,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_frames : Int32,
  max_remaining : Int32,
) -> Result[String, ChatProjectionIssue] {
  guard @environment.model_task_generation_config(request.task)
    is Some(generation) else {
    return Err(Unsupported)
  }
  // This finite physical subset shares the initial SDK route's exact integer
  // range. It does not redefine the Task's wider Int64 domain or claim every
  // compatible endpoint preserves arbitrary integer token/seed semantics.
  if generation.max_output_tokens > 9007199254740991L {
    return Err(Unsupported)
  }
  if generation.seed_requested is Some(seed) &&
    (seed < -9007199254740991L || seed > 9007199254740991L) {
    return Err(Unsupported)
  }
  let input : @llm_wire.HttpGenerationRequest = {
    model: model_id,
    instructions: value.0,
    user: value.1,
    max_output_tokens: generation.max_output_tokens,
    seed: generation.seed_requested,
    temperature: generation.temperature,
    top_p: generation.top_p,
  }
  guard mode.request_work(input) is Some(structural_work) else {
    return Err(Unsupported)
  }
  let mut remaining = max_remaining
  // Charge complete string scans and the registered wire shape before emission.
  for
    cost in [
      model_id.length(),
      value.0.length(),
      value.1.length(),
      structural_work,
    ] {
    if cost > remaining {
      return Err(Limit)
    }
    remaining -= cost
  }
  let mut failure : ChatProjectionIssue = Limit
  try {
    let writer = @encode.writer(max_bytes, max_nodes, max_depth)
    mode.emit_request(writer, input, out => {
      match emit_model_http_schema(request, out, max_frames, remaining) {
        Ok(_) => ()
        Err(issue) => {
          failure = issue
          raise @encode.OutputLimit
        }
      }
    })
    Ok(@encode.finish(writer))
  } catch {
    _ => Err(failure)
  }
}

///|
fn emit_model_http_schema(
  request : ModelRequest,
  writer : @encode.Writer,
  max_frames : Int32,
  work : Int32,
) -> Result[Unit, ChatProjectionIssue] {
  let emission = match
    @contract.start_json_schema_emission(
      @environment.model_task_output(request.task),
      writer,
      max_frames,
    ) {
    Ok(value) => value
    Err(@contract.Unsupported) => return Err(Unsupported)
    Err(_) => return Err(Limit)
  }
  for _ in 0..<work {
    match @contract.advance_json_schema_emission(emission) {
      Ok(true) => return Ok(())
      Ok(false) => ()
      Err(_) => return Err(Limit)
    }
  }
  @contract.cancel_checked_emission(emission)
  @encode.cancel_writer(writer)
  Err(Limit)
}
