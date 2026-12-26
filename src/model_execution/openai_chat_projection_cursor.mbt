///|
priv enum ChatProjectionPhase {
  Schema(@encode.Writer, @contract.CheckedEmission)
  InputStart(String)
  InputRole(String, @encode.Writer, Int32)
  InputKey(String, @encode.Writer, Int32, @encode.OrderedKeyEmitCursor)
  InputValue(String, @encode.Writer, Int32, @admitted.WireEmitCursor)
  Ready((String, String, String, String, String, String, String))
  Failed(ChatProjectionIssue)
  Retired
}

///|
/// Read-only child of the existing Model preparation, never an execution or
/// funding owner. Original inputs and writers remain borrowed until retirement.
struct ChatProjection {
  mut request : ModelRequest?
  mut instructions : String?
  max_bytes : Int32
  max_nodes : Int32
  max_depth : Int32
  max_frames : Int32
  max_work : Int32
  mut work : Int32
  mut phase : ChatProjectionPhase
}

///|
pub fn start_chat_projection(
  provider : AdmittedModelProvider,
  request : ModelRequest,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_frames : Int32,
  max_work : Int32,
) -> Result[ChatProjection, ChatProjectionIssue] {
  let task = @environment.model_execution_task(provider.execution)
  if !physical_equal(task, request.task) ||
    !@environment.single_attempt_model_dependencies_match(
      provider.dependencies,
      provider.execution,
    ) {
    return Err(ForeignRequest)
  }
  if @environment.model_task_kind(task) != @environment.StructuredGenerate {
    return Err(Unsupported)
  }
  let prompt = @environment.single_attempt_model_prompt(provider.dependencies)
  let instructions = match @environment.model_chat_instructions(prompt) {
    Some(value) => value
    None => return Err(Unsupported)
  }
  if max_bytes < 1 ||
    max_nodes < 1 ||
    max_depth < 1 ||
    max_frames < 1 ||
    max_work < 0 ||
    instructions.length() > max_work {
    return Err(Limit)
  }
  try {
    let writer = @encode.writer(max_bytes, max_nodes, max_depth)
    let emission = match
      @contract.start_json_schema_emission(
        @environment.model_task_output(task),
        writer,
        max_frames,
      ) {
      Ok(value) => value
      Err(@contract.Unsupported) => return Err(Unsupported)
      Err(_) => return Err(Limit)
    }
    Ok({
      request: Some(request),
      instructions: Some(instructions),
      max_bytes,
      max_nodes,
      max_depth,
      max_frames,
      max_work,
      work: instructions.length(),
      phase: Schema(writer, emission),
    })
  } catch {
    _ => Err(Limit)
  }
}

///|
pub fn retire_chat_projection(cursor : ChatProjection) -> Unit {
  match cursor.phase {
    Schema(writer, emission) => {
      @contract.cancel_checked_emission(emission)
      @encode.cancel_writer(writer)
    }
    InputKey(_, writer, _, key) => {
      @encode.cancel_ordered_key(key)
      @encode.cancel_writer(writer)
    }
    InputValue(_, writer, _, value) => {
      @admitted.cancel_wire_emit(value)
      @encode.cancel_writer(writer)
    }
    InputRole(_, writer, _) => @encode.cancel_writer(writer)
    _ => ()
  }
  cursor.phase = Retired
  cursor.request = None
  cursor.instructions = None
}

///|
fn chat_projection_fail(
  cursor : ChatProjection,
  issue : ChatProjectionIssue,
) -> Result[
  (String, String, String, String, String, String, String)?,
  ChatProjectionIssue,
] {
  retire_chat_projection(cursor)
  cursor.phase = Failed(issue)
  Err(issue)
}

///|
pub fn chat_projection_work(cursor : ChatProjection) -> Int32 {
  cursor.work
}

///|
/// One existing emitter transition or one fixed structural transition. This
/// child work is not a Ledger planning-token conversion or execution grant.
pub fn advance_chat_projection(
  cursor : ChatProjection,
) -> Result[
  (String, String, String, String, String, String, String)?,
  ChatProjectionIssue,
] {
  match cursor.phase {
    Ready(value) => return Ok(Some(value))
    Failed(issue) => return Err(issue)
    Retired => return Err(ForeignRequest)
    _ => ()
  }
  if cursor.work >= cursor.max_work {
    return chat_projection_fail(cursor, Limit)
  }
  cursor.work += 1
  guard cursor.request is Some(request) else {
    return chat_projection_fail(cursor, ForeignRequest)
  }
  try {
    match cursor.phase {
      Schema(writer, emission) =>
        match @contract.advance_json_schema_emission(emission) {
          Ok(true) => cursor.phase = InputStart(@encode.finish(writer))
          Ok(false) => ()
          Err(@contract.Unsupported) =>
            return chat_projection_fail(cursor, Unsupported)
          Err(_) => return chat_projection_fail(cursor, Limit)
        }
      InputStart(schema) => {
        let writer = @encode.writer(
          cursor.max_bytes,
          cursor.max_nodes,
          cursor.max_depth,
        )
        @encode.begin_ordered_object(writer)
        cursor.phase = InputRole(schema, writer, 0)
      }
      InputRole(schema, writer, index) => {
        if index == request.inputs.length() {
          @encode.end_object(writer)
          guard cursor.instructions is Some(instructions) else {
            return chat_projection_fail(cursor, ForeignRequest)
          }
          let task = request.task
          let value = (
            instructions,
            @encode.finish(writer),
            schema,
            @environment.model_task_identity(task).2,
            @environment.model_task_prompt_cid(task),
            @environment.model_task_schema_cids(task).1,
            @environment.model_task_model_selector(task),
          )
          cursor.phase = Ready(value)
          return Ok(Some(value))
        }
        cursor.phase = InputKey(
          schema,
          writer,
          index,
          @encode.start_ordered_key(writer, request.inputs[index].0),
        )
      }
      InputKey(schema, writer, index, key) =>
        if @encode.advance_ordered_key(key) {
          cursor.phase = InputValue(
            schema,
            writer,
            index,
            @admitted.start_wire_emit(request.inputs[index].1.value, writer),
          )
        }
      InputValue(schema, writer, index, value) => {
        if @admitted.wire_emit_pending_frames(value) >= cursor.max_frames {
          return chat_projection_fail(cursor, Limit)
        }
        if @admitted.advance_wire_emit(value) {
          cursor.phase = InputRole(schema, writer, index + 1)
        }
      }
      _ => return chat_projection_fail(cursor, ForeignRequest)
    }
    Ok(None)
  } catch {
    _ => chat_projection_fail(cursor, Limit)
  }
}

///|
/// Borrow the exact instruction and role object handed to the transport.
/// Only this completed projection knows both. No provider-side context is
/// inferred, and a colliding role cannot replace the instruction field.
pub fn ChatProjection::physical_evidence(
  self : Self,
) -> ModelPhysicalRequestEvidence? {
  guard self.phase is Ready(input) &&
    self.request is Some(request) &&
    input.1.has_prefix("{") &&
    input.1.has_suffix("}") else {
    return None
  }
  try {
    let writer = @encode.writer(self.max_bytes, self.max_nodes, self.max_depth)
    @encode.begin_object(writer)
    @encode.key(writer, "knownExternalContext")
    @encode.begin_array(writer)
    @encode.end_array(writer)
    @encode.key(writer, "promptTemplateCid")
    @encode.string_value(writer, input.4)
    @encode.key(writer, "providerHiddenContext")
    @encode.string_value(writer, "unknown")
    @encode.key(writer, "retrievalPolicy")
    @encode.string_value(writer, "none")
    @encode.key(writer, "selectedFields")
    @encode.begin_array(writer)
    for role in request.inputs {
      if role.0 == "instructions" {
        return None
      }
      @encode.string_value(writer, role.0)
    }
    @encode.end_array(writer)
    @encode.end_object(writer)
    let context_manifest = @encode.finish(writer)
    let prefix = @encode.writer(self.max_bytes, self.max_nodes, self.max_depth)
    @encode.begin_object(prefix)
    @encode.key(prefix, "instructions")
    @encode.string_value(prefix, input.0)
    @encode.end_object(prefix)
    let header = @encode.finish(prefix)
    guard header.length().to_int64() +
      input.1.length().to_int64() +
      context_manifest.length().to_int64() <=
      self.max_bytes.to_int64() else {
      return None
    }
    // Both object shells were emitted by the same checked writer. Copy
    // the already encoded values verbatim, including exact numerics.
    let rendered_input = if input.1 == "{}" {
      header
    } else {
      header[:header.length() - 1].to_owned() + "," + input.1[1:].to_owned()
    }
    Some({ rendered_input, context_manifest, })
  } catch {
    _ => None
  }
}
