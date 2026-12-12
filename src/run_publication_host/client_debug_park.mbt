///|
/// Original task coordinates at a committed Debug boundary.
#derive(Eq)
pub(all) struct ClientDebugTaskPark {
  start_revision : Int32
  control_revision : Int32
  committed_generation : Int32
  next_step_id : String?
}

///|
/// Park metadata belongs to the Run that owns the original execution.
#derive(Eq)
pub struct ClientDebugPark {
  paused_at : String
  expires_at : String
  step_id : String?
  logical_map_cid : String?
  task : ClientDebugTaskPark?
}

///|
// Includes the key and preceding delimiter in the Run row.
fn ClientDebugPark::row_member_bound(self : Self) -> Int64 {
  match (self.step_id, self.task) {
    (_, Some(task)) if task.next_step_id is Some(_) => 460L
    (_, Some(_)) => 391L
    (Some(_), None) => 270L
    (None, None) => 132L
  }
}

///|
fn client_debug_park_timestamp(original : String) -> Int64? {
  guard original.length() == 24 &&
    @values.timestamp_epoch_milliseconds(original) is Some(at) &&
    @values.epoch_milliseconds_timestamp(at) == Some(original) else {
    return None
  }
  Some(at)
}

///|
fn ClientDebugPark::valid(self : Self) -> Bool {
  guard client_debug_park_timestamp(self.paused_at) is Some(paused) &&
    client_debug_park_timestamp(self.expires_at) is Some(expires) &&
    paused < expires else {
    return false
  }
  match (self.step_id, self.logical_map_cid) {
    (None, None) => self.task is None
    (Some(step), Some(map)) =>
      valid_client_request_cid(step) &&
      valid_client_request_cid(map) &&
      self.task
      .map(task => {
        task.start_revision > 0 &&
        task.control_revision > 0 &&
        task.committed_generation > 0 &&
        task.next_step_id.map(valid_client_request_cid).unwrap_or(true)
      })
      .unwrap_or(true)
    _ => false
  }
}

///|
fn write_client_debug_park(
  writer : @encode.Writer,
  park : ClientDebugPark,
) -> Unit raise @encode.EncodeFailure {
  let optional_cid = fn(value : String?) raise @encode.EncodeFailure {
    match value {
      Some(cid) => @encode.string_value(writer, cid)
      None => @encode.null_value(writer)
    }
  }
  @encode.begin_ordered_object(writer)
  @encode.ordered_key(writer, "expires_at")
  @encode.string_value(writer, park.expires_at)
  @encode.ordered_key(writer, "logical_map_cid")
  optional_cid(park.logical_map_cid)
  @encode.ordered_key(writer, "paused_at")
  @encode.string_value(writer, park.paused_at)
  @encode.ordered_key(writer, "step_id")
  optional_cid(park.step_id)
  if park.task is Some(task) {
    @encode.ordered_key(writer, "task")
    @encode.begin_ordered_object(writer)
    @encode.ordered_key(writer, "committed_generation")
    @encode.decimal_number_value(writer, task.committed_generation.to_string())
    @encode.ordered_key(writer, "control_revision")
    @encode.decimal_number_value(writer, task.control_revision.to_string())
    @encode.ordered_key(writer, "next_step_id")
    optional_cid(task.next_step_id)
    @encode.ordered_key(writer, "start_revision")
    @encode.decimal_number_value(writer, task.start_revision.to_string())
    @encode.end_object(writer)
  }
  @encode.end_object(writer)
}

///|
fn decode_client_debug_park_cid(
  object : @decode.ObjectView,
  key : String,
) -> String?? {
  @decode.lookup(object, key).bind(value => {
    if @decode.is_null(value) {
      Some(None)
    } else {
      @decode.text(value).to_option().map(cid => Some(cid))
    }
  })
}

///|
fn decode_client_debug_task_park(
  cursor : @decode.Cursor,
) -> ClientDebugTaskPark? {
  guard @decode.closed_object(cursor, [
      "committed_generation", "control_revision", "next_step_id", "start_revision",
    ])
    is Ok(object) &&
    @decode.required(object, "committed_generation").bind(@decode.int32)
    is Ok(committed_generation) &&
    @decode.required(object, "control_revision").bind(@decode.int32)
    is Ok(control_revision) &&
    @decode.required(object, "start_revision").bind(@decode.int32)
    is Ok(start_revision) &&
    decode_client_debug_park_cid(object, "next_step_id") is Some(next_step_id) else {
    return None
  }
  Some({ start_revision, control_revision, committed_generation, next_step_id, })
}

///|
fn decode_client_debug_park(cursor : @decode.Cursor) -> ClientDebugPark? {
  guard @decode.closed_object(cursor, [
      "expires_at", "logical_map_cid", "paused_at", "step_id", "task",
    ])
    is Ok(object) &&
    @decode.required(object, "paused_at").bind(@decode.text) is Ok(paused_at) &&
    @decode.required(object, "expires_at").bind(@decode.text) is Ok(expires_at) &&
    decode_client_debug_park_cid(object, "step_id") is Some(step_id) &&
    decode_client_debug_park_cid(object, "logical_map_cid")
    is Some(logical_map_cid) else {
    return None
  }
  let task = match @decode.lookup(object, "task") {
    None => None
    Some(task) => {
      guard decode_client_debug_task_park(task) is Some(original) else {
        return None
      }
      Some(original)
    }
  }
  let park = { paused_at, expires_at, step_id, logical_map_cid, task, }
  if park.valid() {
    Some(park)
  } else {
    None
  }
}

///|
// Rebuild the existing boundary from the original parked Run. Entry
// inspection may show the first Step without changing the receipt preimage.
fn ClientDebugPark::boundary_wire(
  self : Self,
  run_namespace : String,
  authority_scope : String,
  definition_cid : String,
  revision : Int64,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  inspect~ : Bool = false,
  resume_available~ : Bool = false,
) -> String? {
  guard self.valid() &&
    (inspect || (self.logical_map_cid is Some(_) && self.step_id is Some(_))) else {
    return None
  }
  try {
    let writer = @encode.writer(max_bytes, max_nodes, max_depth)
    @encode.begin_ordered_object(writer)
    if self.task is Some(task) {
      @encode.ordered_key(writer, "committed_generation")
      @encode.decimal_number_value(
        writer,
        task.committed_generation.to_string(),
      )
      @encode.ordered_key(writer, "completed_step_id")
      @encode.string_value(writer, self.step_id.unwrap())
      @encode.ordered_key(writer, "control_revision")
      @encode.decimal_number_value(writer, task.control_revision.to_string())
    }
    @encode.ordered_key(writer, "expires_at")
    @encode.string_value(writer, self.expires_at)
    @encode.ordered_key(writer, "kind")
    @encode.string_value(
      writer,
      if self.task is Some(_) {
        "logical_step"
      } else {
        "entry"
      },
    )
    @encode.ordered_key(writer, "logical_map_cid")
    match self.logical_map_cid {
      Some(map) => @encode.string_value(writer, map)
      None => @encode.null_value(writer)
    }
    if self.task is Some(task) {
      @encode.ordered_key(writer, "next_step_id")
      match task.next_step_id {
        Some(next) => @encode.string_value(writer, next)
        None => @encode.null_value(writer)
      }
    } else if inspect && self.step_id is Some(step) {
      @encode.ordered_key(writer, "next_step_id")
      @encode.string_value(writer, step)
    }
    @encode.ordered_key(writer, "paused_at")
    @encode.string_value(writer, self.paused_at)
    if inspect && resume_available {
      @encode.ordered_key(writer, "resume_available")
      @encode.bool_value(writer, true)
    }
    @encode.ordered_key(writer, "revision")
    @encode.decimal_number_value(writer, revision.to_string())
    @encode.ordered_key(writer, "run_ref")
    @encode.begin_ordered_object(writer)
    @encode.ordered_key(writer, "authorityScopeCid")
    @encode.string_value(writer, authority_scope)
    @encode.ordered_key(writer, "namespaceId")
    @encode.string_value(writer, run_namespace)
    @encode.ordered_key(writer, "runDefinitionCid")
    @encode.string_value(writer, definition_cid)
    @encode.end_object(writer)
    if self.task is Some(task) {
      @encode.ordered_key(writer, "start_revision")
      @encode.decimal_number_value(writer, task.start_revision.to_string())
    }
    @encode.ordered_key(writer, "ttl_policy")
    @encode.string_value(writer, "original_debug_entry_deadline")
    @encode.end_object(writer)
    Some(@encode.finish(writer))
  } catch {
    _ => None
  }
}
