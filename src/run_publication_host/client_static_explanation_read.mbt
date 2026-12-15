///|
pub(all) enum ClientStaticExplanationIssue[Cause] {
  StaticExplanationReadLimit
  StaticExplanationOriginalUnavailable
  StaticExplanationAccessDenied
  StaticExplanationEncodingRejected
  StaticExplanationHostFailure(Cause)
}

///|
pub(all) struct ClientStaticExplanationFacets {
  plan : String?
  facts : String?
  context : String?
  source_pushdown : String?
}

///|
pub(all) struct ClientStaticExplanationOriginal[Cause] {
  has_current : Bool
  read_facets : () -> Result[ClientStaticExplanationFacets, Cause]
  current : () -> Result[Bool, Cause]
}

///|
pub(all) struct ClientStaticExplanationPorts[Value, Cause] {
  authorize : async () -> Result[Bool, Cause]
  require_live : () -> Result[Unit, Cause]
  authorize_egress : () -> Result[Bool, Cause]
  authorize_debug : () -> Result[Bool, Cause]
  with_original : async (
    async (ClientStaticExplanationOriginal[Cause]) -> Result[
      Value,
      ClientStaticExplanationIssue[Cause],
    ],
  ) -> Result[Value, Cause]
  deliver : async (String) -> Result[Value, Cause]
}

///|
fn static_explanation_text(
  value : @canonical.CanonicalValue,
  field : String,
) -> String? {
  match @canonical.object_field(value, field) {
    Some(@canonical.String(text)) => Some(text)
    _ => None
  }
}

///|
fn static_explanation_matches(
  plan : @canonical.CanonicalValue,
  facts : @canonical.CanonicalValue,
  binding : @canonical.CanonicalValue,
) -> Bool {
  let effectful = static_explanation_text(plan, "version") ==
    Some("actql-effectful-static-plan-view/0.1")
  let selected = if effectful {
    guard @canonical.object_field(plan, "computation") is Some(computation) &&
      @canonical.object_field(computation, "plan_view") is Some(view) else {
      return false
    }
    view
  } else {
    plan
  }
  guard @canonical.object_field(selected, "logical_map") is Some(map) &&
    static_explanation_text(map, "program_definition_cid") is Some(program) &&
    static_explanation_text(selected, "compiled_plan_cid") is Some(compiled) &&
    static_explanation_text(map, "self_cid") is Some(logical) else {
    return false
  }
  static_explanation_text(map, "compiled_plan_cid") == Some(compiled) &&
  static_explanation_text(facts, "program_definition_cid") == Some(program) &&
  static_explanation_text(binding, "program_definition_cid") == Some(program) &&
  static_explanation_text(facts, "compiled_plan_cid") == Some(compiled) &&
  static_explanation_text(binding, "compiled_plan_cid") == Some(compiled) &&
  static_explanation_text(facts, "logical_map_cid") == Some(logical) &&
  static_explanation_text(binding, "logical_map_cid") == Some(logical) &&
  static_explanation_text(facts, "parameter_values_cid") ==
  static_explanation_text(binding, "parameter_values_cid") &&
  (
    !effectful ||
    (
      static_explanation_text(plan, "program_definition_cid") == Some(program) &&
      static_explanation_text(facts, "parameter_values_cid") ==
      static_explanation_text(plan, "parameter_values_cid") &&
      static_explanation_text(binding, "check_environment_cid") ==
      static_explanation_text(plan, "check_environment_cid")
    )
  )
}

///|
fn static_explanation_remaining(
  node : @source.Node,
  remaining : Int32,
  depth : Int32,
) -> Int32 {
  if remaining < 1 || depth < 1 {
    return -1
  }
  let mut left = remaining - 1
  match node.value {
    Array(items) =>
      for item in items {
        left = static_explanation_remaining(item, left, depth - 1)
        if left < 0 {
          return -1
        }
      }
    Object(fields) => {
      left -= fields.length()
      if left < 0 {
        return -1
      }
      for field in fields {
        left = static_explanation_remaining(field.value, left, depth - 1)
        if left < 0 {
          return -1
        }
      }
    }
    _ => ()
  }
  left
}

///|
fn[Cause] project_static_explanation(
  facets : ClientStaticExplanationFacets,
  limits : (Int32, Int32, Int32),
) -> Result[(String, Bool), ClientStaticExplanationIssue[Cause]] {
  let (bytes, nodes, depth) = limits
  let context_key = "{\"context\":"
  let facts_key = ",\"facts\":"
  let plan_key = ",\"plan\":"
  let pushdown_key = ",\"source_pushdown\":"
  let version = ",\"version\":\"actql-static-explanation/0.1\"}"
  guard facets.plan is Some(plan) &&
    facets.facts is Some(facts) &&
    facets.context is Some(context) else {
    return Err(StaticExplanationEncodingRejected)
  }
  let mut remaining = bytes -
    context_key.length() -
    facts_key.length() -
    plan_key.length() -
    version.length()
  for facet in [plan, facts, context] {
    guard @scalar.utf8_length_within(facet, remaining) is Some(size) else {
      return Err(StaticExplanationReadLimit)
    }
    remaining -= size
  }
  let pushdown = match facets.source_pushdown {
    None => ""
    Some(wire) => {
      guard @scalar.utf8_length_within(wire, remaining - pushdown_key.length())
        is Some(_) else {
        return Err(StaticExplanationReadLimit)
      }
      pushdown_key + wire
    }
  }
  let wire = context_key +
    context +
    facts_key +
    facts +
    plan_key +
    plan +
    pushdown +
    version
  let source = match
    @source.parse_json_bytes_preserving(@utf8.encode(wire), {
      max_input_bytes: bytes,
      max_nodes: nodes,
      max_depth: depth,
    }) {
    Ok(value) => value
    Err({ issue: InputLimit | NodeLimit | DepthLimit, .. }) =>
      return Err(StaticExplanationReadLimit)
    Err(_) => return Err(StaticExplanationEncodingRejected)
  }
  if static_explanation_remaining(source, nodes, depth) < 0 {
    return Err(StaticExplanationReadLimit)
  }
  let view = @canonical.from_source(source, nodes, depth, bytes, data_keys=true) catch {
    _ => return Err(StaticExplanationEncodingRejected)
  }
  guard @publication.valid_interactive_run_control_data(
      "static_explanation_view", view, bytes, nodes, depth,
    ) &&
    @canonical.object_field(view, "plan") is Some(selected) &&
    @canonical.object_field(view, "facts") is Some(original_facts) &&
    @canonical.object_field(view, "context") is Some(original_context) &&
    @canonical.object_field(original_context, "binding") is Some(binding) &&
    static_explanation_matches(selected, original_facts, binding) &&
    static_explanation_pushdown_matches(view, original_facts) else {
    return Err(StaticExplanationEncodingRejected)
  }
  let debug = static_explanation_text(selected, "version") ==
    Some("actql-plan-view/0.1") &&
    @canonical.object_field(selected, "capabilities") is Some(capabilities) &&
    @canonical.object_field(capabilities, "debug_entry")
    is Some(@canonical.Bool(true))
  Ok((wire, debug))
}

///|
fn static_explanation_pushdown_matches(
  view : @canonical.CanonicalValue,
  facts : @canonical.CanonicalValue,
) -> Bool {
  guard @canonical.object_field(view, "source_pushdown") is Some(pushdown) else {
    return true
  }
  guard @canonical.object_field(facts, "steps") is Some(Array(steps)) else {
    return false
  }
  let original_steps : Set[String] = Set([])
  for index in 0..<@canonical.array_count(steps) {
    let step = @canonical.array_at(steps, index).unwrap()
    guard static_explanation_text(step, "step_id") is Some(id) else {
      return false
    }
    original_steps.insert(id)
  }
  explanation_pushdown_steps_match(pushdown, id => original_steps.contains(id))
}

///|
fn[Cause] static_explanation_allowed(
  decision : Result[Bool, Cause],
) -> Result[Unit, ClientStaticExplanationIssue[Cause]] {
  match decision {
    Ok(true) => Ok(())
    Ok(false) => Err(StaticExplanationAccessDenied)
    Err(cause) => Err(StaticExplanationHostFailure(cause))
  }
}

///|
fn[Cause] require_static_explanation_current(
  original : ClientStaticExplanationOriginal[Cause],
) -> Result[Unit, ClientStaticExplanationIssue[Cause]] {
  match (original.current)() {
    Ok(true) => Ok(())
    Ok(false) => Err(StaticExplanationOriginalUnavailable)
    Err(cause) => Err(StaticExplanationHostFailure(cause))
  }
}

///|
async fn[Value, Cause] require_static_explanation_connection(
  ports : ClientStaticExplanationPorts[Value, Cause],
  active : Ref[Bool],
) -> Result[Unit, ClientStaticExplanationIssue[Cause]] {
  guard active.val else { return Err(StaticExplanationOriginalUnavailable) }
  if (ports.require_live)() is Err(cause) {
    return Err(StaticExplanationHostFailure(cause))
  }
  let decision = (ports.authorize)()
  guard active.val else { return Err(StaticExplanationOriginalUnavailable) }
  if static_explanation_allowed(decision) is Err(issue) {
    return Err(issue)
  }
  (ports.require_live)().map_err(cause => StaticExplanationHostFailure(cause))
}

///|
fn[Value, Cause] require_static_explanation_egress(
  ports : ClientStaticExplanationPorts[Value, Cause],
) -> Result[Unit, ClientStaticExplanationIssue[Cause]] {
  if (ports.require_live)() is Err(cause) {
    return Err(StaticExplanationHostFailure(cause))
  }
  if static_explanation_allowed((ports.authorize_egress)()) is Err(issue) {
    return Err(issue)
  }
  (ports.require_live)().map_err(cause => StaticExplanationHostFailure(cause))
}

///|
fn static_explanation_limit(value : Double, maximum : Int32) -> Int32? {
  if value >= 1.0 &&
    value <= maximum.to_double() &&
    value == value.to_int().to_double() {
    Some(value.to_int())
  } else {
    None
  }
}

///|
/// Deliver once while the original preparation is held, with fresh connection
/// and synchronous custody checks before reading and before entering the sink.
pub async fn[Value, Cause] client_read_static_explanation(
  max_bytes : Double,
  max_nodes : Double,
  max_depth : Double,
  ports : ClientStaticExplanationPorts[Value, Cause],
) -> Result[Value, ClientStaticExplanationIssue[Cause]] {
  guard static_explanation_limit(max_bytes, 1048576) is Some(bytes) &&
    static_explanation_limit(max_nodes, 10000) is Some(nodes) &&
    static_explanation_limit(max_depth, 64) is Some(depth) else {
    return Err(StaticExplanationReadLimit)
  }
  let active = Ref(true)
  let entered = Ref(false)
  let completed = Ref(false)
  defer {
    active.val = false
  }
  if require_static_explanation_connection(ports, active) is Err(issue) {
    return Err(issue)
  }
  if require_static_explanation_egress(ports) is Err(issue) {
    return Err(issue)
  }
  let result = (ports.with_original)(async fn(original) {
    guard active.val && !entered.val && original.has_current else {
      return Err(StaticExplanationOriginalUnavailable)
    }
    entered.val = true
    if require_static_explanation_connection(ports, active) is Err(issue) {
      return Err(issue)
    }
    if require_static_explanation_current(original) is Err(issue) {
      return Err(issue)
    }
    if require_static_explanation_egress(ports) is Err(issue) {
      return Err(issue)
    }
    let facets = match (original.read_facets)() {
      Ok(value) => value
      Err(cause) => return Err(StaticExplanationHostFailure(cause))
    }
    let (wire, debug) = match
      project_static_explanation(facets, (bytes, nodes, depth)) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    if require_static_explanation_connection(ports, active) is Err(issue) {
      return Err(issue)
    }
    if require_static_explanation_current(original) is Err(issue) {
      return Err(issue)
    }
    if require_static_explanation_egress(ports) is Err(issue) {
      return Err(issue)
    }
    if debug &&
      static_explanation_allowed((ports.authorize_debug)()) is Err(issue) {
      return Err(issue)
    }
    match (ports.deliver)(wire) {
      Err(cause) => Err(StaticExplanationHostFailure(cause))
      Ok(value) => {
        guard active.val else {
          return Err(StaticExplanationOriginalUnavailable)
        }
        completed.val = true
        Ok(value)
      }
    }
  })
  match result {
    Err(cause) => Err(StaticExplanationHostFailure(cause))
    Ok(value) if completed.val => Ok(value)
    Ok(_) => Err(StaticExplanationOriginalUnavailable)
  }
}
