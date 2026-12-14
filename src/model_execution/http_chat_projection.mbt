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
  mode~ : PortableGenerationHttp = ChatCompletions,
) -> Result[(String, String, String, String, String), OpenAIChatProjectionIssue] {
  if model_id.is_empty() {
    return Err(Unsupported)
  }
  let cursor = match
    start_openai_chat_projection(
      provider, request, max_bytes, max_nodes, max_depth, max_frames, max_work,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  while true {
    match advance_openai_chat_projection(cursor) {
      Ok(Some(_)) =>
        return finish_openai_chat_http_projection(cursor, model_id, mode)
      Ok(None) => ()
      Err(issue) => {
        retire_openai_chat_projection(cursor)
        return Err(issue)
      }
    }
  } nobreak {
    Err(Limit)
  }
}

///|
fn finish_openai_chat_http_projection(
  cursor : OpenAIChatProjection,
  model_id : String,
  mode : PortableGenerationHttp,
) -> Result[(String, String, String, String, String), OpenAIChatProjectionIssue] {
  guard cursor.phase is Ready(value) &&
    cursor.request is Some(request) &&
    !model_id.is_empty() else {
    retire_openai_chat_projection(cursor)
    return Err(ForeignRequest)
  }
  defer retire_openai_chat_projection(cursor)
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
) -> Result[String, OpenAIChatProjectionIssue] {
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
  if mode != ChatCompletions &&
    (
      generation.seed_requested is Some(_) ||
      (mode == AnthropicMessages && generation.top_p != 1.0)
    ) {
    return Err(Unsupported)
  }
  let mut remaining = max_remaining
  // Account complete string scans before the synchronous bounded convenience
  // writer. This is codec-local work, not a Ledger planning-token conversion.
  // The initial HTTP profile has 43 fixed calls. Seed adds two. This
  // structural work definition is independent of physical bytes and of the
  // checked schema emitter's own transition count below.
  let seed_work = if generation.seed_requested is Some(_) { 2 } else { 0 }
  let structural_work = if mode == ChatCompletions {
    43 + seed_work
  } else {
    64
  }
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
  let mut failure : OpenAIChatProjectionIssue = Limit
  try {
    let writer = @encode.writer(max_bytes, max_nodes, max_depth)
    if mode != ChatCompletions {
      let schema = out => {
        match emit_model_http_schema(request, out, max_frames, remaining) {
          Ok(_) => ()
          Err(issue) => {
            failure = issue
            raise @encode.OutputLimit
          }
        }
      }
      match mode {
        AnthropicMessages =>
          @llm_wire.emit_anthropic_messages_request_with_schema(
            writer,
            model_id,
            value.0,
            value.1,
            generation.max_output_tokens,
            schema,
            generation.temperature,
          )
        GeminiGenerateContent =>
          @llm_wire.emit_gemini_generate_content_request_with_schema(
            writer,
            value.0,
            value.1,
            generation.max_output_tokens,
            schema,
            generation.temperature,
            generation.top_p,
          )
        ChatCompletions => ()
      }
      return Ok(@encode.finish(writer))
    }
    @encode.begin_object(writer)
    @encode.key(writer, "max_tokens")
    @encode.number_value(writer, generation.max_output_tokens.to_double())
    @encode.key(writer, "messages")
    @encode.begin_array(writer)
    for (role, content) in [("system", value.0), ("user", value.1)] {
      @encode.begin_object(writer)
      @encode.key(writer, "content")
      @encode.string_value(writer, content)
      @encode.key(writer, "role")
      @encode.string_value(writer, role)
      @encode.end_object(writer)
    }
    @encode.end_array(writer)
    @encode.key(writer, "model")
    @encode.string_value(writer, model_id)
    @encode.key(writer, "n")
    @encode.number_value(writer, 1)
    @encode.key(writer, "response_format")
    @encode.begin_object(writer)
    @encode.key(writer, "json_schema")
    @encode.begin_object(writer)
    @encode.key(writer, "name")
    @encode.string_value(writer, "actql_output")
    @encode.key(writer, "schema")
    // Use the existing checked contract emitter, not a JS parse/rebuild or a
    // second schema interpretation. The projection's schema wire remains an
    // explicitly simultaneous temporary until this convenience returns.
    match emit_model_http_schema(request, writer, max_frames, remaining) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
    @encode.key(writer, "strict")
    @encode.bool_value(writer, true)
    @encode.end_object(writer)
    @encode.key(writer, "type")
    @encode.string_value(writer, "json_schema")
    @encode.end_object(writer)
    if generation.seed_requested is Some(seed) {
      @encode.key(writer, "seed")
      @encode.number_value(writer, seed.to_double())
    }
    @encode.key(writer, "stream")
    @encode.bool_value(writer, false)
    @encode.key(writer, "temperature")
    @encode.number_value(writer, generation.temperature)
    @encode.key(writer, "top_p")
    @encode.number_value(writer, generation.top_p)
    @encode.end_object(writer)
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
) -> Result[Unit, OpenAIChatProjectionIssue] {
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
