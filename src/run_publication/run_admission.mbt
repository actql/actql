///|
/// Immutable authority admitted before one durable Run starts. The value keeps
/// the exact preparation, authorization, and Invocation Template together so
/// later publication cannot substitute their CIDs while issuing a Run
/// Definition.
struct RunPublicationAdmission {
  template : RunEvidenceValue
  prepared : RunEvidenceValue
  authorization : RunEvidenceValue
  compiled_plan : PublicationContract
  compiled_plan_cid : String
  authorization_context_cid : String
  expires_at : String
}

///|
#derive(Eq, Debug)
pub(all) enum RunPublicationAdmissionIssue {
  RunAdmissionWrongEvidence
  RunAdmissionWrongPlan
  RunAdmissionCheckedProgramMismatch
  RunAdmissionTemplateMismatch
  RunAdmissionPreparedMismatch
  RunAdmissionExecutionContextMismatch
  RunAdmissionHostPolicyMismatch
  RunAdmissionDecisionMismatch
  RunAdmissionInvalidLifetime
  RunAdmissionEncoding
  RunAdmissionContract(PublicationContractIssue)
}

///|
/// Bind the admitted publication evidence to an already checked Program.
/// The caller must derive these identities from that opaque checked
/// owner; this check does not turn arbitrary plan CIDs into compilation proof.
pub fn admit_checked_run_publication(
  template : RunEvidenceValue,
  prepared : RunEvidenceValue,
  authorization : RunEvidenceValue,
  compiled_plan : PublicationContract,
  program_definition_cid : String,
  parameter_values_cid : String,
  program_semantics_cid : String,
  check_environment_cid : String,
) -> Result[RunPublicationAdmission, RunPublicationAdmissionIssue] {
  if contract_string_from_value(template.value, "program_definition_cid") !=
    Some(program_definition_cid) ||
    contract_string_from_value(template.value, "parameter_values_cid") !=
    Some(parameter_values_cid) ||
    contract_string_from_value(template.value, "check_environment_cid") !=
    Some(check_environment_cid) ||
    contract_string(compiled_plan, "program_definition_cid") !=
    Some(program_definition_cid) ||
    contract_string(compiled_plan, "program_semantics_cid") !=
    Some(program_semantics_cid) {
    return Err(RunAdmissionCheckedProgramMismatch)
  }
  admit_run_publication(template, prepared, authorization, compiled_plan)
}

///|
#derive(Eq, Debug)
pub(all) enum RunProgramBindingIssue {
  RunProgramWrongDefinition
  RunProgramForeignPlan
  RunProgramForeignTemplate
  RunProgramForeignRun
  RunProgramInvalidLifetime
}

///|
#derive(Eq, Debug)
pub(all) enum EffectPreviewRunBindingIssue {
  PreviewRunWrongInvocation
  PreviewRunForeignTemplate
  PreviewRunForeignRun
  PreviewRunForeignPlan
  PreviewRunForeignInvocation
}

///|
/// Admit the exact authority that permits a Run to start. A syntactically
/// valid deny decision or an unapproved review never becomes execution
/// authority.
pub fn admit_run_publication(
  template : RunEvidenceValue,
  prepared : RunEvidenceValue,
  authorization : RunEvidenceValue,
  compiled_plan : PublicationContract,
) -> Result[RunPublicationAdmission, RunPublicationAdmissionIssue] {
  if template.name != "bound_invocation_template" ||
    prepared.name != "prepared_invocation" ||
    authorization.name != "run_authorization" {
    return Err(RunAdmissionWrongEvidence)
  }
  if compiled_plan.name != "compiled_plan" {
    return Err(RunAdmissionWrongPlan)
  }
  if contract_string_from_value(prepared.value, "invocation_template_cid") !=
    Some(template.identity) {
    return Err(RunAdmissionTemplateMismatch)
  }
  if contract_string_from_value(authorization.value, "prepared_invocation_cid") !=
    Some(prepared.identity) {
    return Err(RunAdmissionPreparedMismatch)
  }
  guard contract_string_from_value(prepared.value, "compiled_plan_cid")
    is Some(compiled_plan_cid) &&
    contract_string_from_value(prepared.value, "execution_context_cid")
    is Some(execution_context_cid) &&
    contract_string_from_value(prepared.value, "host_policy_cid")
    is Some(host_policy_cid) &&
    contract_string_from_value(prepared.value, "expires_at") is Some(expires_at) else {
    return Err(RunAdmissionWrongEvidence)
  }
  if compiled_plan.identity != compiled_plan_cid {
    return Err(RunAdmissionPreparedMismatch)
  }
  guard contract_string_from_value(template.value, "program_definition_cid")
    is Some(program_definition_cid) else {
    return Err(RunAdmissionWrongEvidence)
  }
  if contract_string(compiled_plan, "program_definition_cid") !=
    Some(program_definition_cid) {
    return Err(RunAdmissionWrongPlan)
  }
  if contract_string_from_value(authorization.value, "execution_context_cid") !=
    Some(execution_context_cid) {
    return Err(RunAdmissionExecutionContextMismatch)
  }
  if contract_string_from_value(authorization.value, "host_policy_cid") !=
    Some(host_policy_cid) {
    return Err(RunAdmissionHostPolicyMismatch)
  }
  let prepared_decision = contract_string_from_value(
    prepared.value,
    "policy_decision",
  )
  let authorized_decision = contract_string_from_value(
    authorization.value,
    "decision",
  )
  match (prepared_decision, authorized_decision) {
    (Some("allow"), Some("allowed")) => ()
    _ => return Err(RunAdmissionDecisionMismatch)
  }
  Ok({
    template,
    prepared,
    authorization,
    compiled_plan,
    compiled_plan_cid,
    authorization_context_cid: execution_context_cid,
    expires_at,
  })
}

///|
pub fn run_publication_prepared(
  admission : RunPublicationAdmission,
) -> RunEvidenceValue {
  admission.prepared
}

///|
pub fn run_publication_authorization(
  admission : RunPublicationAdmission,
) -> RunEvidenceValue {
  admission.authorization
}

///|
pub fn run_publication_execution_context(
  admission : RunPublicationAdmission,
) -> String {
  admission.authorization_context_cid
}

///|
pub fn run_publication_host_policy(
  admission : RunPublicationAdmission,
) -> String {
  contract_string_from_value(admission.prepared.value, "host_policy_cid").unwrap()
}

///|
pub fn run_publication_compiled_plan_cid(
  admission : RunPublicationAdmission,
) -> String {
  admission.compiled_plan_cid
}

///|
/// The exact Invocation Template retained by this admitted Run. A physical
/// executor uses this identity to reject a different valid compilation before
/// opening its task owner; the CID alone grants no execution authority.
pub fn run_publication_template_cid(
  admission : RunPublicationAdmission,
) -> String {
  admission.template.identity
}

///|
/// Bind an admitted Run to the exact checked Program identities supplied by
/// its owner. This closes the Plan, Template, and Run references; it does not
/// prove that execution or Effect application has occurred.
pub fn check_run_publication_program_binding(
  admission : RunPublicationAdmission,
  run_definition : PublicationContract,
  program_definition_cid : String,
  program_semantics_cid : String,
  check_environment_cid : String,
) -> Result[Unit, RunProgramBindingIssue] {
  if run_definition.name != "run_definition" {
    return Err(RunProgramWrongDefinition)
  }
  if contract_string(admission.compiled_plan, "program_definition_cid") !=
    Some(program_definition_cid) ||
    contract_string(admission.compiled_plan, "program_semantics_cid") !=
    Some(program_semantics_cid) {
    return Err(RunProgramForeignPlan)
  }
  if contract_string_from_value(
      admission.template.value,
      "program_definition_cid",
    ) !=
    Some(program_definition_cid) ||
    contract_string_from_value(
      admission.template.value,
      "check_environment_cid",
    ) !=
    Some(check_environment_cid) {
    return Err(RunProgramForeignTemplate)
  }
  if contract_string(run_definition, "compiled_plan_cid") !=
    Some(admission.compiled_plan_cid) ||
    contract_string(run_definition, "invocation_template_cid") !=
    Some(admission.template.identity) ||
    contract_string(run_definition, "authorization_context_cid") !=
    Some(admission.authorization_context_cid) ||
    publication_contract_effect_target_selections_cid(run_definition) !=
    publication_contract_effect_target_selections_cid(admission.compiled_plan) {
    return Err(RunProgramForeignRun)
  }
  guard contract_string(run_definition, "created_at") is Some(created_at) &&
    contract_string(run_definition, "valid_until") is Some(valid_until) else {
    return Err(RunProgramInvalidLifetime)
  }
  if created_at >= valid_until || valid_until > admission.expires_at {
    return Err(RunProgramInvalidLifetime)
  }
  Ok(())
}

///|
/// The original namespace in an admitted definition, never a current config
/// default or a grant to attach, publish, read or dispatch that Run.
pub fn run_definition_namespace(definition : PublicationContract) -> String? {
  if definition.name != "run_definition" {
    return None
  }
  contract_string(definition, "scope_id")
}

///|
pub fn run_definition_compiled_plan_cid(
  definition : PublicationContract,
) -> String? {
  guard definition.name == "run_definition" else { return None }
  contract_string(definition, "compiled_plan_cid")
}

///|
/// The original admitted Run lifetime, not a renewal or a current-time check.
pub fn run_definition_lifetime(
  definition : PublicationContract,
) -> (String, String)? {
  if definition.name != "run_definition" {
    return None
  }
  guard contract_string(definition, "created_at") is Some(created) &&
    contract_string(definition, "valid_until") is Some(until) else {
    return None
  }
  Some((created, until))
}

///|
/// The saved admission and Run Definition have separate deadlines. A Host
/// supplies its current clock immediately before claiming physical execution;
/// structural admission alone cannot establish that either record is live.
pub fn run_publication_start_current(
  admission : RunPublicationAdmission,
  run_definition : PublicationContract,
  at : String,
) -> Bool {
  if run_definition.name != "run_definition" || !valid_timestamp(at) {
    return false
  }
  guard contract_string(run_definition, "created_at") is Some(created_at) &&
    contract_string(run_definition, "valid_until") is Some(valid_until) &&
    contract_string(run_definition, "compiled_plan_cid") is Some(plan_cid) &&
    contract_string(run_definition, "invocation_template_cid")
    is Some(template_cid) &&
    contract_string(run_definition, "authorization_context_cid")
    is Some(context_cid) else {
    return false
  }
  created_at <= at &&
  at < valid_until &&
  at < admission.expires_at &&
  valid_until <= admission.expires_at &&
  plan_cid == admission.compiled_plan_cid &&
  template_cid == admission.template.identity &&
  context_cid == admission.authorization_context_cid &&
  publication_contract_effect_target_selections_cid(run_definition) ==
  publication_contract_effect_target_selections_cid(admission.compiled_plan)
}

///|
/// Bind one private Preview to the exact Run and concrete Invocation identity.
/// ObservationSet closure, static Program closure, and current apply authority
/// are independently required by their own owners.
pub fn check_effect_preview_run_binding(
  admission : RunPublicationAdmission,
  run_definition : PublicationContract,
  invocation : PublicationContract,
  preview : EffectPreviewIdentity,
) -> Result[Unit, EffectPreviewRunBindingIssue] {
  match
    check_run_publication_program_binding(
      admission,
      run_definition,
      preview.program_definition_cid,
      preview.program_semantics_cid,
      preview.check_environment_cid,
    ) {
    Ok(_) => ()
    Err(RunProgramForeignPlan) => return Err(PreviewRunForeignPlan)
    Err(RunProgramForeignTemplate) => return Err(PreviewRunForeignTemplate)
    Err(_) => return Err(PreviewRunForeignRun)
  }
  if invocation.name != "run_invocation" {
    return Err(PreviewRunWrongInvocation)
  }
  if contract_string(invocation, "invocation_template_cid") !=
    Some(admission.template.identity) {
    return Err(PreviewRunForeignTemplate)
  }
  if preview.run_identity_cid != run_definition.identity {
    return Err(PreviewRunForeignRun)
  }
  if preview.compiled_plan_cid != admission.compiled_plan_cid {
    return Err(PreviewRunForeignPlan)
  }
  if preview.invocation_cid != invocation.identity {
    return Err(PreviewRunForeignInvocation)
  }
  Ok(())
}

///|
/// Issue the immutable Run Definition from previously admitted authority. The
/// initial input set is fixed here and cannot later be replaced by captured
/// observations.
pub fn issue_run_definition(
  admission : RunPublicationAdmission,
  scope_id : String,
  run_id : String,
  input_artifact_set_cid : String,
  created_at : String,
  valid_until : String,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  body_work~ : ((Int32) -> Bool)? = None,
) -> Result[PublicationContract, RunPublicationAdmissionIssue] {
  if created_at >= valid_until || valid_until > admission.expires_at {
    return Err(RunAdmissionInvalidLifetime)
  }
  let writer = try {
    match body_work {
      Some(work) =>
        @encode.work_writer(max_wire_bytes, max_nodes, max_depth, work)
      None => @encode.writer(max_wire_bytes, max_nodes, max_depth)
    }
  } catch {
    _ => return Err(RunAdmissionEncoding)
  }
  emit_run_definition_body(
    admission.template,
    admission.compiled_plan,
    admission.authorization_context_cid,
    scope_id,
    run_id,
    input_artifact_set_cid,
    created_at,
    valid_until,
    writer,
  ) catch {
    _ => {
      @encode.cancel_writer(writer)
      return Err(RunAdmissionEncoding)
    }
  }
  let body = @encode.finish(writer) catch {
    _ => return Err(RunAdmissionEncoding)
  }
  match
    seal_publication_contract(
      "run_definition", body, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => Ok(value)
    Err(issue) => Err(RunAdmissionContract(issue))
  }
}

///|
fn emit_run_definition_body(
  template : RunEvidenceValue,
  plan : PublicationContract,
  authorization_context_cid : String,
  scope_id : String,
  run_id : String,
  input_artifact_set_cid : String,
  created_at : String,
  valid_until : String,
  writer : @encode.Writer,
) -> Unit raise @encode.EncodeFailure {
  @encode.begin_object(writer)
  @encode.key(writer, "authorization_context_cid")
  @encode.string_value(writer, authorization_context_cid)
  @encode.key(writer, "compiled_plan_cid")
  @encode.string_value(writer, plan.identity)
  @encode.key(writer, "created_at")
  @encode.string_value(writer, created_at)
  if publication_contract_effect_target_selections_cid(plan)
    is Some(selection_cid) {
    @encode.key(writer, "effect_target_selections_cid")
    @encode.string_value(writer, selection_cid)
  }
  @encode.key(writer, "input_artifact_set_cid")
  @encode.string_value(writer, input_artifact_set_cid)
  @encode.key(writer, "invocation_template_cid")
  @encode.string_value(writer, template.identity)
  @encode.key(writer, "run_id")
  @encode.string_value(writer, run_id)
  @encode.key(writer, "scope_id")
  @encode.string_value(writer, scope_id)
  @encode.key(writer, "valid_until")
  @encode.string_value(writer, valid_until)
  @encode.key(writer, "version")
  @encode.string_value(writer, "actql-run-definition/0.1")
  @encode.end_object(writer)
}

///|
/// Measure the exact initial Definition body from the same admitted inputs and
/// emitter, without building its text or issuing a Definition. The body parser
/// and sealed identity/text need their own construction backing.
pub fn measure_run_definition_body(
  admission : RunPublicationAdmission,
  scope_id : String,
  run_id : String,
  input_artifact_set_cid : String,
  created_at : String,
  valid_until : String,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[@encode.EncodingConstructionGeometry, RunPublicationAdmissionIssue] {
  if created_at >= valid_until || valid_until > admission.expires_at {
    return Err(RunAdmissionInvalidLifetime)
  }
  measure_run_definition_body_inputs(
    admission.template,
    admission.compiled_plan,
    admission.authorization_context_cid,
    scope_id,
    run_id,
    input_artifact_set_cid,
    created_at,
    valid_until,
    max_wire_bytes,
    max_nodes,
    max_depth,
  )
}

///|
/// Measure a fresh source-free Definition before the allow evidence exists.
/// Requires the actual selected template, Plan and admitted Host context
/// values. Measurement cannot grant authority or issue a Definition.
pub fn measure_fresh_source_free_run_definition_body(
  template : RunEvidenceValue,
  plan : PublicationContract,
  authorization_context_cid : String,
  host_policy_cid : String,
  scope_id : String,
  run_id : String,
  created_at : String,
  valid_until : String,
  body_work~ : ((Int32) -> Bool)? = None,
) -> Result[@encode.EncodingConstructionGeometry, RunPublicationAdmissionIssue] {
  if template.name != "bound_invocation_template" ||
    plan.name != "compiled_plan" ||
    publication_contract_effect_target_selections_cid(plan) is Some(_) ||
    !valid_contract_cid(authorization_context_cid) ||
    !valid_contract_cid(host_policy_cid) {
    return Err(RunAdmissionWrongEvidence)
  }
  if !valid_timestamp(created_at) ||
    !valid_timestamp(valid_until) ||
    created_at >= valid_until {
    return Err(RunAdmissionInvalidLifetime)
  }
  // The policy fixes the empty input-set CID. Borrow an admitted CID of the
  // same ASCII width for geometry, without constructing the actual hash.
  measure_run_definition_body_inputs(
    template,
    plan,
    authorization_context_cid,
    scope_id,
    run_id,
    plan.identity,
    created_at,
    valid_until,
    100000,
    10000,
    100,
    body_work~,
  )
}

///|
fn measure_run_definition_body_inputs(
  template : RunEvidenceValue,
  plan : PublicationContract,
  authorization_context_cid : String,
  scope_id : String,
  run_id : String,
  input_artifact_set_cid : String,
  created_at : String,
  valid_until : String,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  body_work~ : ((Int32) -> Bool)? = None,
) -> Result[@encode.EncodingConstructionGeometry, RunPublicationAdmissionIssue] {
  let writer = try {
    match body_work {
      Some(work) =>
        @encode.work_construction_measuring_writer(
          max_wire_bytes, max_nodes, max_depth, work,
        )
      None =>
        @encode.construction_measuring_writer(
          max_wire_bytes, max_nodes, max_depth,
        )
    }
  } catch {
    _ => return Err(RunAdmissionEncoding)
  }
  try {
    emit_run_definition_body(
      template, plan, authorization_context_cid, scope_id, run_id, input_artifact_set_cid,
      created_at, valid_until, writer,
    )
    Ok(@encode.finish_construction_measurement(writer))
  } catch {
    _ => {
      @encode.cancel_writer(writer)
      Err(RunAdmissionEncoding)
    }
  }
}

///|
/// The initial captured Artifact set is empty at Run start. Later Values,
/// acquisitions and intermediate Artifacts are outside this preimage.
pub fn empty_initial_input_artifact_set_cid() -> String {
  "sha256:" +
  @sha.hex(
    @utf8.encode(
      "{\"captured_artifact_cids\":[],\"version\":\"actql-initial-input-artifact-set/0.1\"}",
    ),
  )
}

///|
pub fn run_definition_has_empty_initial_input_artifact_set(
  definition : PublicationContract,
) -> Bool {
  contract_string(definition, "input_artifact_set_cid") ==
  Some(empty_initial_input_artifact_set_cid())
}

///|
#derive(Eq, Debug)
pub(all) enum RunLocalResultEvidenceIssue {
  ForeignRun
  ForeignInvocation
  ForeignObservation
  ForeignRetention
  MissingScope
}

///|
/// Resolve local Result evidence references from the admitted Run, its exact
/// observation, and the selected retention policy. The returned authority is
/// the Run execution context, not a current Effect mutation grant.
pub fn resolve_run_local_result_evidence_refs(
  admission : RunPublicationAdmission,
  run_definition : PublicationContract,
  invocation : PublicationContract,
  observation : RunEvidenceValue,
  retention : PublicationContract,
) -> Result[(String, String, String), RunLocalResultEvidenceIssue] {
  let refs = match
    resolve_run_local_result_context(
      admission, run_definition, invocation, observation,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if retention.name != "result_retention_policy" ||
    contract_string(retention, "effective_data_policy_cid") != Some(refs.1) {
    return Err(ForeignRetention)
  }
  Ok(refs)
}

///|
/// Project this already admitted Run/Invocation/observation tuple once, before
/// selecting Result retention for its original effective policy. No policy
/// is defaulted, recomputed or granted by these immutable reference checks.
pub fn resolve_run_local_result_context(
  admission : RunPublicationAdmission,
  run_definition : PublicationContract,
  invocation : PublicationContract,
  observation : RunEvidenceValue,
) -> Result[(String, String, String), RunLocalResultEvidenceIssue] {
  if run_definition.name != "run_definition" ||
    contract_string(run_definition, "compiled_plan_cid") !=
    Some(admission.compiled_plan_cid) ||
    contract_string(run_definition, "invocation_template_cid") !=
    Some(admission.template.identity) ||
    contract_string(run_definition, "authorization_context_cid") !=
    Some(admission.authorization_context_cid) ||
    publication_contract_effect_target_selections_cid(run_definition) !=
    publication_contract_effect_target_selections_cid(admission.compiled_plan) {
    return Err(ForeignRun)
  }
  if invocation.name != "run_invocation" ||
    contract_string(invocation, "invocation_template_cid") !=
    Some(admission.template.identity) ||
    contract_string(invocation, "observation_set_cid") !=
    Some(observation.identity) {
    return Err(ForeignInvocation)
  }
  if observation.name != "observation_set" ||
    contract_string_from_value(observation.value, "invocation_template_cid") !=
    Some(admission.template.identity) {
    return Err(ForeignObservation)
  }
  guard contract_string_from_value(
      admission.template.value,
      "invocation_bindings_cid",
    )
    is Some(scope_cid) else {
    return Err(MissingScope)
  }
  guard contract_string_from_value(observation.value, "data_policy_cid")
    is Some(policy_cid) else {
    return Err(ForeignObservation)
  }
  Ok((scope_cid, policy_cid, admission.authorization_context_cid))
}
