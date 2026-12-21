///|
priv struct NativeLocalCalendarPolicy {
  table : @calendar.Limits
  max_selection_work : Int32
}

///|
fn native_local_calendar_policy(
  body : Bytes,
  fund : (Int64, Int64) -> Bool,
) -> Result[NativeLocalCalendarPolicy, NativeLocalAdoptionIssue] {
  let text_bytes = body.length().to_int64() * 2L
  if !fund(text_bytes, text_bytes) {
    return Err(ConfigurationLimit)
  }
  let text = @utf8.decode(body) catch { _ => return Err(Encoding) }
  try {
    let cursor = native_local_operator_settings_cursor(
      Some(fund),
      text,
      max_input_bytes=65536,
      max_nodes=8192,
    )
    guard @decode.open_object(cursor) is Ok(host) &&
      @decode.lookup(host, "version").bind(value => {
        @decode.text(value).to_option()
      }) ==
      Some("actql-host/0.1") &&
      @decode.lookup(host, "calendar") is Some(policy) &&
      @decode.closed_object(policy, [
        "max_bytes", "max_nodes", "max_depth", "max_zones", "max_transitions", "max_selection_work",
      ])
      is Ok(fields) else {
      return Err(InvalidInput)
    }
    let limit = (name : String) => {
      @decode.lookup(fields, name)
      .bind(value => @decode.safe_integer(value).to_option())
      .bind(value => {
        if value < 0L || value > 2147483647L {
          None
        } else {
          Some(value.to_int())
        }
      })
    }
    guard limit("max_bytes") is Some(max_bytes) &&
      max_bytes > 0 &&
      limit("max_nodes") is Some(max_nodes) &&
      max_nodes > 0 &&
      limit("max_depth") is Some(max_depth) &&
      max_depth > 0 &&
      limit("max_zones") is Some(max_zones) &&
      max_zones > 0 &&
      limit("max_transitions") is Some(max_transitions) &&
      limit("max_selection_work") is Some(max_selection_work) &&
      max_selection_work > 0 else {
      return Err(InvalidInput)
    }
    Ok({
      table: { max_bytes, max_nodes, max_depth, max_zones, max_transitions, },
      max_selection_work,
    })
  } catch {
    NativeLocalOperatorSettingsIssue(_) => Err(InvalidInput)
  }
}

///|
/// Read the Project's selected semantic table through its original Root. The
/// adopted Host supplies its own limits and the Check Environment binds the
/// exact table identity and release before any Run can use it.
pub fn admit_native_local_calendar_environment(
  wire : @environment.WireEnvironment,
  root : @filesystem.Root,
  table : String,
  host : Bytes,
  fund : (Int64, Int64) -> Bool,
  graph~ : Bool = false,
) -> Result[@checked.CheckEnvironment, NativeLocalAdoptionIssue] {
  let policy = match native_local_calendar_policy(host, fund) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard @host.admit_local_relation_check_environment_from_wire(
      wire,
      graph~,
      tea=true,
      calendar=true,
    )
    is Some(environment) &&
    @decode.object_length(@environment.host_policy(wire)) is Some(policy_fields) else {
    return Err(InvalidInput)
  }
  let limits = policy.table
  let artifact = match
    local_adoption_read(
      root,
      table,
      limits.max_bytes.to_int64(),
      prepare=Some(bytes => fund(bytes, 2L * bytes + Int64::min(bytes, 65536L))),
    ) {
    Ok((value, _)) => value
    Err(issue) => return Err(issue)
  }
  guard @local.installed_calendar_artifact_construction_capacity(
      artifact.length(),
      limits.max_nodes,
      limits.max_depth,
      limits.max_zones,
      limits.max_transitions,
      policy_fields,
    )
    is Some(capacity) &&
    fund(
      @execution.execution_capacity_retained_bytes(capacity),
      @execution.execution_capacity_execution_bytes(capacity),
    ) else {
    return Err(ConfigurationLimit)
  }
  @checked.checking_environment_with_calendar_artifact(
    environment,
    artifact,
    limits,
    max_selection_work=policy.max_selection_work,
  ).map_err(_ => SourceChanged)
}
