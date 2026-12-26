///|
pub fn client_inspect_limits_valid(
  bytes : Double,
  nodes : Double,
  depth : Double,
) -> Bool {
  @wire_policy.request_limits().accepts_description(
    { bytes, nodes, depth, },
    InteractiveRun,
  )
}

///|
pub fn client_static_plan_limits_valid(
  bytes : Double,
  nodes : Double,
  depth : Double,
) -> Bool {
  @wire_policy.request_limits().accepts_description(
    { bytes, nodes, depth, },
    StaticPlan,
  )
}

///|
/// Bound both nested RunRefs and the displayed Run ID by their UTF-16 widths.
/// The fixed area includes scalar framing, CIDs, timestamps and delivery.
pub fn client_inspect_park_bytes(
  namespace_units : Double,
  run_id_units : Double,
) -> Double {
  2.0 * (2112.0 + 6.0 * (namespace_units + run_id_units))
}

///|
pub fn client_inspect_park_wire(
  wire : String,
  paused_at : String,
  expires_at : String,
) -> Result[String, String] {
  let material = @json.parse(wire) catch {
    _ => return Err("InvalidClientInspectPark")
  }
  guard material is Object(fields) else {
    return Err("InvalidClientInspectPark")
  }
  let step = fields.contains("controlRevision")
  let output : Map[String, Json] = {
    "kind": Json::string(if step { "logical_step" } else { "entry" }),
    "paused_at": Json::string(paused_at),
    "expires_at": Json::string(expires_at),
  }
  for
    (source, target) in [
      ("runRef", "run_ref"),
      ("revision", "revision"),
      ("logicalMapCid", "logical_map_cid"),
      ("ttlPolicy", "ttl_policy"),
      ("resumeAvailable", "resume_available"),
    ] {
    if fields.get(source) is Some(value) {
      output[target] = value
    }
  }
  if step {
    for
      (source, target) in [
        ("startRevision", "start_revision"),
        ("controlRevision", "control_revision"),
        ("committedGeneration", "committed_generation"),
        ("completedStepId", "completed_step_id"),
      ] {
      if fields.get(source) is Some(value) {
        output[target] = value
      }
    }
    output["next_step_id"] = fields.get("nextStepId").unwrap_or(Json::null())
  } else if fields.get("nextStepId") is Some(value) {
    output["next_step_id"] = value
  }
  Ok(Json::object(output).stringify())
}
