///|
pub(all) struct ClientStoredRunPlanWires {
  fields : Int32
  compiled : String?
  view : String?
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
  read_bound_run_plan_view(plan, wire, definition, program_cid, limits)
}

///|
fn read_bound_run_plan_view(
  plan : @publication.PublicationContract,
  wire : String,
  definition : @publication.PublicationContract,
  program_cid : String,
  limits : (Int32, Int32, Int32),
) -> Result[@canonical.CanonicalValue, ClientStoredRunPlanIssue] {
  let (bytes, nodes, depth) = limits
  // The outer view previously had a byte ceiling. Node and depth ceilings
  // apply to the Compiled Plan and Logical Map, independently of the shell.
  guard client_run_observation_plan_payload(wire, bytes, bytes, bytes)
    is Ok((view, _)) &&
    @publication.valid_interactive_run_control_data(
      "plan_view", view, bytes, bytes, bytes,
    ) &&
    @canonical.object_field(view, "compiled_plan_cid")
    is Some(@canonical.String(view_plan_cid)) else {
    return Err(ForeignPlan)
  }
  match
    @publication.check_saved_run_plan_binding(
      plan,
      definition,
      view_plan_cid,
      program_cid,
      () => @canonical.object_field(view, "logical_map"),
      bytes,
      nodes,
      depth,
    ) {
    Ok(true) => Ok(view)
    Ok(false) => Err(ForeignPlan)
    Err(InvalidSavedLogicalMap) => Err(InvalidLogicalMap)
    Err(ForeignSavedLogicalMap) => Err(ForeignLogicalMap)
  }
}

///|
/// Apply the public read limits to the plan already admitted in this Run's
/// retained observation. Its immutable contract usage needs no second decode.
pub fn client_check_retained_run_plan_limits(
  original : ClientRunObservationPlan,
  definition : @publication.PublicationContract,
  program_cid : String,
  limits : (Int32, Int32, Int32),
) -> Result[Unit, ClientStoredRunPlanIssue] {
  let (bytes, nodes, depth) = limits
  guard @publication.publication_contract_check_limits(
      original.plan,
      bytes,
      nodes,
      depth,
    )
    is Ok(_) &&
    @scalar.utf8_length_within(original.view, bytes) is Some(_) else {
    return Err(InvalidOriginal)
  }
  read_bound_run_plan_view(
    original.plan,
    original.view,
    definition,
    program_cid,
    limits,
  ).map(_ => ())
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
