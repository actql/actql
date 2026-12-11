///|
pub(all) struct ClientStoredRunPlanWires {
  fields : Int32
  compiled : String?
  view : String?
}

///|
pub(all) struct ClientSavedRunPlan {
  definition : @publication.PublicationContract
  program_cid : String
  plan : ClientStoredRunPlanWires?
}

///|
pub(all) enum ClientStoredRunPlanIssue {
  InvalidOriginal
  InvalidCompiledPlan
  ForeignPlan
  InvalidLogicalMap
  ForeignLogicalMap
}

///|
fn read_saved_run_plan_view(
  original : ClientStoredRunPlanWires,
  definition : @publication.PublicationContract,
  program_cid : String,
  limits : (Int32, Int32, Int32),
) -> Result[@canonical.CanonicalValue, ClientStoredRunPlanIssue] {
  let (bytes, nodes, depth) = limits
  guard original.fields == 2 &&
    original.compiled is Some(compiled) &&
    original.view is Some(wire) &&
    @scalar.utf8_length_within(compiled, bytes) is Some(_) &&
    @scalar.utf8_length_within(wire, bytes) is Some(_) &&
    bytes > 0 &&
    nodes > 0 &&
    depth > 0 else {
    return Err(InvalidOriginal)
  }
  let plan = match
    @publication.admit_publication_contract(
      "compiled_plan", compiled, bytes, nodes, depth,
    ) {
    Ok(plan) => plan
    Err(_) => return Err(InvalidCompiledPlan)
  }
  // The outer view previously had a byte ceiling. Node and depth ceilings
  // apply to the Compiled Plan and Logical Map, independently of the shell.
  guard client_run_observation_plan_payload(wire, bytes, bytes, bytes)
    is Ok((view, _)) &&
    @publication.valid_interactive_run_control_data(
      "plan_view", view, bytes, bytes, bytes,
    ) &&
    @canonical.object_field(view, "compiled_plan_cid")
    is Some(@canonical.String(view_plan_cid)) &&
    view_plan_cid == @publication.publication_contract_identity(plan) &&
    @publication.saved_compiled_plan_matches_definition(
      plan,
      definition,
      Some(program_cid),
    ) &&
    @canonical.object_field(view, "logical_map") is Some(map) else {
    return Err(ForeignPlan)
  }
  let map = match
    @publication.admit_interactive_run_evidence_value(
      "logical_map", map, bytes, nodes, depth,
    ) {
    Ok(map) => map
    Err(_) => return Err(InvalidLogicalMap)
  }
  @publication.check_interactive_logical_map_binding(
    map, plan, bytes, nodes, depth,
  )
  .map(_ => view)
  .map_err(_ => ForeignLogicalMap)
}

///|
/// Sampling consumes the same checked original without the Run Plan envelope.
pub fn client_read_stored_run_plan_wire(
  original : ClientStoredRunPlanWires,
  definition : @publication.PublicationContract,
  program_cid : String,
  limits : (Int32, Int32, Int32),
) -> Result[String, ClientStoredRunPlanIssue] {
  read_saved_run_plan_view(original, definition, program_cid, limits).map(_ => {
    original.view.unwrap()
  })
}

///|
pub(all) enum ClientRunPlanReadIssue[Cause] {
  RunObservationAccessDenied
  ClientOperationUnavailable
  InvalidClientHostRunPlanView
  StoredPlan(ClientStoredRunPlanIssue)
  RunPlanHostFailure(Cause)
}

///|
pub(all) struct ClientRunPlanReadPorts[Cause] {
  authorize : async () -> Result[Bool, Cause]
  require_live : () -> Result[Unit, Cause]
  read_journal : () -> Result[ClientSavedRunPlan?, Cause]
}

///|
async fn[Cause] authorize_saved_run_plan(
  ports : ClientRunPlanReadPorts[Cause],
) -> Result[Unit, ClientRunPlanReadIssue[Cause]] {
  match (ports.authorize)() {
    Ok(true) =>
      (ports.require_live)().map_err(cause => RunPlanHostFailure(cause))
    Ok(false) => Err(RunObservationAccessDenied)
    Err(cause) => Err(RunPlanHostFailure(cause))
  }
}

///|
fn run_plan_envelope(
  view : @canonical.CanonicalValue,
  namespace_id : String,
  authority_scope_cid : String,
  run_definition_cid : String,
  bytes : Int32,
) -> String? {
  let shell = @canonical.from_json(
    {
      "version": "actql-run-plan-view/0.1",
      "run_ref": {
        "namespaceId": Json::string(namespace_id),
        "authorityScopeCid": Json::string(authority_scope_cid),
        "runDefinitionCid": Json::string(run_definition_cid),
      },
      "plan_view": Json::null(),
    },
    bytes,
    bytes,
    bytes,
    data_keys=true,
  ) catch {
    _ => return None
  }
  guard @canonical.object_set_field(shell, "plan_view", view) is Some(reply) &&
    @publication.valid_interactive_run_control_data(
      "run_plan_view", reply, bytes, bytes, bytes,
    ) else {
    return None
  }
  Some(@canonical.stringify_value(reply, bytes, bytes, bytes)) catch {
    _ => None
  }
}

///|
/// Read and construct the same Run's public Plan view. Recheck the original
/// after the second authorization, with no replacement compilation or Map.
pub async fn[Cause] client_read_saved_run_plan(
  namespace_id : String,
  authority_scope_cid : String,
  run_definition_cid : String,
  limits : (Int32, Int32, Int32),
  ports : ClientRunPlanReadPorts[Cause],
) -> Result[String, ClientRunPlanReadIssue[Cause]] {
  if authorize_saved_run_plan(ports) is Err(issue) {
    return Err(issue)
  }
  let original = match (ports.read_journal)() {
    Ok(Some(original)) => original
    Ok(None) => return Err(RunObservationAccessDenied)
    Err(cause) => return Err(RunPlanHostFailure(cause))
  }
  guard original.plan is Some(saved) else {
    return Err(ClientOperationUnavailable)
  }
  let view = match
    read_saved_run_plan_view(
      saved,
      original.definition,
      original.program_cid,
      limits,
    ) {
    Ok(view) => view
    Err(issue) => return Err(StoredPlan(issue))
  }
  guard run_plan_envelope(
      view,
      namespace_id,
      authority_scope_cid,
      run_definition_cid,
      limits.0,
    )
    is Some(reply) else {
    return Err(InvalidClientHostRunPlanView)
  }
  if authorize_saved_run_plan(ports) is Err(issue) {
    return Err(issue)
  }
  match (ports.read_journal)() {
    Ok(Some({ plan: Some(current), .. })) if current.compiled == saved.compiled &&
      current.view == saved.view => Ok(reply)
    Ok(_) => Err(InvalidClientHostRunPlanView)
    Err(cause) => Err(RunPlanHostFailure(cause))
  }
}
