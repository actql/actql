///|
#derive(Eq, Debug)
pub(all) enum ClientRetainedExplanationIssue {
  ForeignOriginal
  ForeignFacts
  InvalidReadLimits
  Contract(@publication.PublicationContractIssue)
  Evidence(@publication.RunEvidenceValueIssue)
  Encoding(@encode.EncodeFailure)
  ConstructionUnavailable
}

///|
pub(all) enum ClientRetainedExplanationFactsRefusal {
  EncodingRejected
  ReadLimit
}

///|
pub(all) enum ClientRetainedExplanationFacts {
  Missing
  Retained(String)
  Refused(ClientRetainedExplanationFactsRefusal)
}

///|
/// Compare the Plan fields borrowed from the two authorized reads. The caller
/// owns the snapshot and the Current check at egress.
pub fn same_retained_run_plan_original(
  definition : String,
  admission : String?,
  program : String,
  compiled_plan : String?,
  plan_view : String?,
  current_definition : String,
  current_admission : String?,
  current_program : String,
  current_compiled_plan : String?,
  current_plan_view : String?,
) -> Bool {
  current_definition == definition &&
  current_admission == admission &&
  current_program == program &&
  current_compiled_plan == compiled_plan &&
  current_plan_view == plan_view
}

///|
/// Compare the fields borrowed from the two authorized reads. Facts-only
/// callers omit Context and Template on both sides. The caller owns the
/// snapshot and the Current check at egress.
pub fn same_retained_run_explanation_original(
  definition : String,
  admission : String?,
  program : String,
  parameters : String,
  facts : String?,
  compiled_plan : String?,
  plan_view : String?,
  context : String?,
  template : String?,
  current_definition : String,
  current_admission : String?,
  current_program : String,
  current_parameters : String,
  current_facts : String?,
  current_compiled_plan : String?,
  current_plan_view : String?,
  current_context : String?,
  current_template : String?,
) -> Bool {
  same_retained_run_plan_original(
    definition, admission, program, compiled_plan, plan_view, current_definition,
    current_admission, current_program, current_compiled_plan, current_plan_view,
  ) &&
  current_parameters == parameters &&
  current_facts == facts &&
  current_context == context &&
  current_template == template
}

///|
// Bounded projection of retained original DATA only. The actual read Owner
// must back parse/validation/map binding/writer overlap BEFORE calling this;
// this function grants neither capacity nor Account/current/egress authority.
// It cannot compile, acquire, execute, or repair absent historical metadata.
pub fn retained_client_run_explanation_view(
  definition : @publication.PublicationContract,
  plan : @publication.PublicationContract?,
  program_cid : String,
  parameters_cid : String,
  plan_view_wire : String?,
  original_facts : ClientRetainedExplanationFacts,
  namespace_id : String,
  authority_scope_cid : String,
  definition_cid : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  before_binding~ : ((
    @publication.RunEvidenceValue,
    @publication.PublicationContract,
  ) -> Bool)? = None,
  execution_decisions~ : Array[ClientRunExecutionDecision] = [],
) -> Result[String, ClientRetainedExplanationIssue] {
  if max_bytes < 1 || max_nodes < 1 || max_depth < 1 {
    return Err(InvalidReadLimits)
  }
  guard @publication.publication_contract_run_definition_scope(definition) ==
    Some(namespace_id) &&
    @publication.publication_contract_identity(definition) == definition_cid else {
    return Err(ForeignOriginal)
  }
  let original_plan = match (plan, plan_view_wire) {
    (None, None) => None
    (Some(plan), Some(wire)) => {
      guard @publication.publication_contract_check_limits(
          plan, max_bytes, max_nodes, max_depth,
        )
        is Ok(_) else {
        return Err(InvalidReadLimits)
      }
      match
        read_retained_explanation_plan(
          definition, plan, program_cid, wire, max_bytes, max_nodes, max_depth, before_binding,
        ) {
        Err(issue) => return Err(issue)
        Ok(value) => Some(value)
      }
    }
    _ => return Err(ForeignOriginal)
  }
  let (facts, refusal) = match (original_facts, original_plan) {
    (Missing, _) => (None, None)
    (Refused(code), _) => (None, Some(code))
    (Retained(wire), Some((_, plan_cid, map_cid))) =>
      match
        read_retained_explanation_facts(
          wire, plan_cid, map_cid, program_cid, parameters_cid, max_bytes, max_nodes,
          max_depth,
        ) {
        Ok(value) => (Some(value), None)
        Err(Contract(InvalidLimits)) => (None, Some(ReadLimit))
        Err(_) => (None, Some(EncodingRejected))
      }
    (Retained(_), None) => return Err(ForeignOriginal)
  }
  if !execution_decisions.is_empty() {
    guard retained_explanation_decisions_match(
      original_plan.map(value => value.0),
      definition_cid,
      execution_decisions,
    ) else {
      return Err(ForeignOriginal)
    }
  }
  let wire = try {
    let w = @encode.writer(max_bytes, max_nodes, max_depth)
    @encode.begin_object(w)
    if !execution_decisions.is_empty() {
      @encode.key(w, "execution_attempts")
      emit_client_run_execution_attempts(w, execution_decisions)
    }
    @encode.key(w, "explanation")
    @encode.begin_object(w)
    match (facts, refusal) {
      (Some(value), _) => {
        @encode.key(w, "facts")
        @canonical.emit_value(value, w)
        @encode.key(w, "state")
        @encode.string_value(w, "projected")
      }
      (None, Some(code)) => {
        @encode.key(w, "code")
        @encode.string_value(
          w,
          match code {
            EncodingRejected => "RunExplanationEncodingRejected"
            ReadLimit => "RunExplanationReadLimit"
          },
        )
        @encode.key(w, "state")
        @encode.string_value(w, "refused")
      }
      (None, None) => {
        @encode.key(w, "reason")
        @encode.string_value(w, "not_retained")
        @encode.key(w, "state")
        @encode.string_value(w, "not_projected")
      }
    }
    @encode.end_object(w)
    if original_plan is Some((view, _, _)) {
      @encode.key(w, "plan_view")
      @canonical.emit_value(view, w)
    }
    @encode.key(w, "run_ref")
    @encode.begin_object(w)
    @encode.key(w, "authorityScopeCid")
    @encode.string_value(w, authority_scope_cid)
    @encode.key(w, "namespaceId")
    @encode.string_value(w, namespace_id)
    @encode.key(w, "runDefinitionCid")
    @encode.string_value(w, definition_cid)
    @encode.end_object(w)
    @encode.key(w, "version")
    @encode.string_value(w, "actql-run-explanation-view/0.1")
    @encode.end_object(w)
    @encode.finish(w)
  } catch {
    issue => return Err(Encoding(issue))
  }
  // Full closed envelope validation, including every original reference and
  // the structural-only profile. A failed encoding/limit is never absence.
  @publication.parse_interactive_run_control_shape(
    "run_explanation_view", wire, max_bytes, max_nodes, max_depth,
  )
  .map(_ => wire)
  .map_err(issue => Contract(issue))
}

///|
fn retained_explanation_decisions_match(
  plan : @canonical.CanonicalValue?,
  definition_cid : String,
  decisions : Array[ClientRunExecutionDecision],
) -> Bool {
  let step_ids : Set[String] = Set([])
  if plan is Some(original) {
    guard @canonical.object_field(original, "logical_map") is Some(map) &&
      @canonical.object_field(map, "steps") is Some(Array(steps)) else {
      return false
    }
    for index in 0..<@canonical.array_count(steps) {
      let step = @canonical.array_at(steps, index).unwrap()
      guard retained_explanation_text(step, "step_id") is Some(id) else {
        return false
      }
      step_ids.insert(id)
    }
  }
  let attempts : Set[(Int32, Int32)] = Set([])
  for decision in decisions {
    let point = (decision.task, decision.attempt)
    guard decision.definition_cid == definition_cid &&
      !attempts.contains(point) &&
      @canonical.object_field(decision.value, "logical_step_ids")
      is Some(Array(logical_steps)) else {
      return false
    }
    attempts.insert(point)
    let pushdown = @canonical.object_field(decision.value, "source_pushdown")
    let mut attempt_step_ids : Set[String]? = None
    if pushdown is Some(_) {
      attempt_step_ids = Some(Set([]))
    }
    for index in 0..<@canonical.array_count(logical_steps) {
      guard @canonical.array_at(logical_steps, index) is Some(String(id)) &&
        (plan is None || step_ids.contains(id)) else {
        return false
      }
      if attempt_step_ids is Some(ids) {
        ids.insert(id)
      }
    }
    if pushdown is Some(items) &&
      attempt_step_ids is Some(ids) &&
      !explanation_pushdown_steps_match(items, id => ids.contains(id)) {
      return false
    }
  }
  true
}

///|
/// Pushdown augments the explanation without replacing the checked Step map.
fn explanation_pushdown_steps_match(
  value : @canonical.CanonicalValue,
  original_step : (String) -> Bool,
) -> Bool {
  guard value is Array(items) else { return false }
  let seen : Set[String] = Set([])
  for index in 0..<@canonical.array_count(items) {
    let item = @canonical.array_at(items, index).unwrap()
    guard @canonical.object_field(item, "step_id") is Some(String(id)) &&
      original_step(id) &&
      !seen.contains(id) else {
      return false
    }
    seen.insert(id)
  }
  true
}

///|
// Retained originals are canonical. An alternate encoding that would grow
// during canonicalization cannot allocate beyond the retained wire's quote
// before it is rejected. The requested response caps still apply.
fn parse_retained_explanation_shape(
  name : String,
  wire : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[@canonical.CanonicalValue, @publication.PublicationWireReadIssue] {
  let bytes = match @scalar.admit_utf8_length(wire, max_bytes) {
    Ok(0) | Err(MalformedUtf16(_)) => return Err(Contract(InvalidWire))
    Err(InvalidLimit) => return Err(Contract(InvalidLimits))
    Err(LimitExceeded) => return Err(LimitExceeded)
    Ok(bytes) => bytes
  }
  @publication.read_interactive_run_control_shape(
    name,
    wire,
    bytes,
    Int32::min(max_nodes, bytes),
    max_depth,
  )
}

///|
fn read_retained_explanation_plan(
  definition : @publication.PublicationContract,
  plan : @publication.PublicationContract,
  program_cid : String,
  view_wire : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  before_binding : ((
    @publication.RunEvidenceValue,
    @publication.PublicationContract,
  ) -> Bool)?,
) -> Result[
  (@canonical.CanonicalValue, String, String),
  ClientRetainedExplanationIssue,
] {
  guard @publication.saved_compiled_plan_matches_definition(
    plan,
    definition,
    Some(program_cid),
  ) else {
    return Err(ForeignOriginal)
  }
  let view = match
    parse_retained_explanation_shape(
      "plan_view", view_wire, max_bytes, max_nodes, max_depth,
    ) {
    Err(issue) => return Err(Contract(issue.contract_issue()))
    Ok(value) => value
  }
  let plan_cid = @publication.publication_contract_identity(plan)
  guard retained_explanation_text(view, "compiled_plan_cid") == Some(plan_cid) &&
    @canonical.object_field(view, "logical_map") is Some(map) else {
    return Err(ForeignOriginal)
  }
  let map = match
    @publication.admit_interactive_run_evidence_value(
      "logical_map", map, max_bytes, max_nodes, max_depth,
    ) {
    Err(issue) => return Err(Evidence(issue))
    Ok(value) => value
  }
  // The installed read's SAME owner reserves the measured binding work
  // here, after its separately paid codec read but before key constructors.
  // A sizing refusal remains a refusal, never missing historical facts.
  if before_binding is Some(reserve) && !reserve(map, plan) {
    return Err(ConstructionUnavailable)
  }
  match
    @publication.check_interactive_logical_map_binding(
      map, plan, max_bytes, max_nodes, max_depth,
    ) {
    Err(_) => return Err(ForeignOriginal)
    Ok(_) => ()
  }
  Ok((view, plan_cid, @publication.run_evidence_value_identity(map)))
}

///|
fn read_retained_explanation_facts(
  facts_wire : String,
  plan_cid : String,
  map_cid : String,
  program_cid : String,
  parameters_cid : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[@canonical.CanonicalValue, ClientRetainedExplanationIssue] {
  let facts = match
    parse_retained_explanation_shape(
      "explanation_facts", facts_wire, max_bytes, max_nodes, max_depth,
    ) {
    Err(LimitExceeded) => return Err(Contract(InvalidLimits))
    Err(Contract(InvalidField("self_cid"))) => return Err(ForeignFacts)
    Err(Contract(issue)) => return Err(Contract(issue))
    Ok(value) => value
  }
  for
    (field, original) in [
      ("compiled_plan_cid", plan_cid),
      ("program_definition_cid", program_cid),
      ("parameter_values_cid", parameters_cid),
      ("logical_map_cid", map_cid),
    ] {
    if retained_explanation_text(facts, field) != Some(original) {
      return Err(ForeignFacts)
    }
  }
  Ok(facts)
}

///|
/// The parsed and cross-checked members for the additive cold projection.
/// The existing read owner holds construction and disclosure custody.
pub struct ClientRetainedExplanationContext {
  plan : @canonical.CanonicalValue
  facts : @canonical.CanonicalValue
  context : @canonical.CanonicalValue
}

///|
/// Validate the original Context on the same selected Run and logical map.
/// The original Journal verifies the exact retained bytes before this read.
/// A missing companion is historical absence; partial or foreign input refuses.
pub fn retained_client_run_explanation_context(
  definition : @publication.PublicationContract,
  plan : @publication.PublicationContract?,
  program_cid : String,
  parameters_cid : String,
  plan_view_wire : String?,
  facts_wire : String?,
  context_wire : String?,
  invocation_template_wire : String?,
  namespace_id : String,
  definition_cid : String,
  stored_bytes : Int32,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  before_binding : (
    @publication.RunEvidenceValue,
    @publication.PublicationContract,
  ) -> Bool,
) -> Result[ClientRetainedExplanationContext?, ClientRetainedExplanationIssue] {
  if stored_bytes < 1 || max_bytes < 1 || max_nodes < 1 || max_depth < 1 {
    return Err(InvalidReadLimits)
  }
  guard @publication.publication_contract_run_definition_scope(definition) ==
    Some(namespace_id) &&
    @publication.publication_contract_identity(definition) == definition_cid else {
    return Err(ForeignOriginal)
  }
  if context_wire is None && invocation_template_wire is None {
    return Ok(None)
  }
  guard context_wire is Some(context_wire) &&
    invocation_template_wire is Some(template_wire) &&
    facts_wire is Some(facts_wire) else {
    return Err(ForeignOriginal)
  }
  let context = match
    parse_retained_explanation_shape(
      "explanation_context", context_wire, max_bytes, max_nodes, max_depth,
    ) {
    Err(issue) => return Err(Contract(issue.contract_issue()))
    Ok(value) => value
  }
  let template = match
    @publication.admit_run_evidence_value(
      "bound_invocation_template", template_wire, stored_bytes, stored_bytes, 64,
    ) {
    Err(issue) => return Err(Evidence(issue))
    Ok(value) => value
  }
  guard @publication.run_evidence_value_json(template) == template_wire &&
    @publication.saved_run_template_environment(
      template, definition, program_cid, parameters_cid,
    )
    is Some(environment) &&
    @canonical.object_field(context, "binding") is Some(binding) &&
    retained_explanation_text(binding, "check_environment_cid") ==
    Some(environment) else {
    return Err(ForeignOriginal)
  }
  guard plan is Some(plan) && plan_view_wire is Some(view_wire) else {
    return Err(ForeignOriginal)
  }
  let (view, plan_cid, map_cid) = match
    read_retained_explanation_plan(
      definition,
      plan,
      program_cid,
      view_wire,
      max_bytes,
      max_nodes,
      max_depth,
      Some(before_binding),
    ) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  let facts = match
    read_retained_explanation_facts(
      facts_wire, plan_cid, map_cid, program_cid, parameters_cid, max_bytes, max_nodes,
      max_depth,
    ) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  for
    field in [
      "compiled_plan_cid", "logical_map_cid", "program_definition_cid", "parameter_values_cid",
    ] {
    if retained_explanation_text(binding, field) !=
      retained_explanation_text(facts, field) {
      return Err(ForeignOriginal)
    }
  }
  Ok(Some({ plan: view, facts, context, }))
}

///|
fn retained_explanation_text(
  value : @canonical.CanonicalValue,
  field : String,
) -> String? {
  match @canonical.object_field(value, field) {
    Some(@canonical.String(text)) => Some(text)
    _ => None
  }
}
