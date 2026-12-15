///|
// A reference and adoption do not supply Source authority. This closure is
// also used after journal/physical boundaries by the existing Work owner.
fn native_local_run_submission_authorized(
  host : NativeLocalHostConnection,
  crypto : @crypto.Library,
  principal : String,
  connection : String,
  scope : String,
) -> Bool {
  host.authority_scope_cid(principal, connection, crypto) is Ok(current) &&
  current == scope &&
  host.authorize({
    principal,
    connection,
    resource: "run",
    operation: "submit",
  })
  is Ok(@authorization.Allow(_))
}

///|
fn native_local_source_authorized(
  host : NativeLocalHostConnection,
  crypto : @crypto.Library,
  principal : String,
  connection : String,
  scope : String,
  source_ref : String,
) -> Bool {
  native_local_run_submission_authorized(
    host, crypto, principal, connection, scope,
  ) &&
  host.authorize({
    principal,
    connection,
    resource: source_ref,
    operation: "read",
  })
  is Ok(@authorization.Allow(_))
}

///|
fn prepare_native_local_source_requirements(
  prepared : @host.PreparedClientProgram,
  configuration : @resident.ResidentSourceComputeConfiguration,
  sources : Array[@resident.ResidentSourceConfiguration],
  authorize_source : (String) -> Bool,
) -> Result[
  (Array[@planning.QueryRequirement], Array[String]),
  NativeClientSourceWorkIssue,
] {
  let occurrences = match
    @host.select_client_direct_acquisition_occurrences(prepared, 1000000) {
    Ok(value) => value
    Err(_) => return Err(Work(@resident.UnsupportedGraph))
  }
  let requirements = []
  let selected_sources = []
  let count = @host.client_direct_acquisition_occurrence_count(occurrences)
  guard count > 0 else { return Err(Work(@resident.UnsupportedGraph)) }
  for slot in 0..<count {
    guard @host.client_direct_acquisition_occurrence_subject(occurrences, slot)
      is Some(subject) &&
      @planning.selected_source_evidence_facts(subject.source) is Some(facts) else {
      return Err(Work(@resident.Source(@resident.ForeignInput)))
    }
    guard authorize_source(facts.source_ref) else {
      return Err(AuthorizationDenied)
    }
    let mut selection = None
    for source in sources {
      if source.source_ref == facts.source_ref &&
        source.source_contract_cid == facts.source_contract_cid {
        if selection is Some(_) {
          return Err(Work(@resident.Source(@resident.ForeignInput)))
        }
        selection = Some(source)
      }
    }
    guard selection is Some(source) else {
      return Err(Work(@resident.Source(@resident.ForeignInput)))
    }
    let requirement = match
      @local.prepare_local_query_occurrence_requirement(
        prepared,
        occurrences,
        slot,
        configuration.installed_contracts,
        configuration.values_body,
        Some(source.fragment_contract_body),
        None,
      ) {
      Ok(value) => value
      Err(issue) => return Err(Work(@resident.Source(@resident.Query(issue))))
    }
    guard @planning.query_requirement_source(requirement) ==
      (source.source_ref, source.source_contract_cid) else {
      return Err(Work(@resident.Source(@resident.ForeignInput)))
    }
    requirements.push(requirement)
    selected_sources.push(source.source_ref)
  }
  Ok((requirements, selected_sources))
}

///|
/// Direct Local Host assembly, without a Site, DispatchRequest, new scheduler
/// or caller-supplied authorization callback. The CLI supplies the typed
/// configuration projected from its exact adopted installation original.
/// The common query requirement must match that configured Source before a
/// durable start claim or physical I/O. Acquisition, tasks, cancellation and
/// cleanup remain with the same original Source/Compute Work owner.
pub fn NativeLocalHostConnection::open_source_work(
  self : NativeLocalHostConnection,
  crypto : @crypto.Library,
  principal : String,
  connection : String,
  request : @host.ClientRequestIdentity,
  prepared : @host.PreparedClientProgram,
  compiled : @host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  configuration : @resident.ResidentSourceComputeConfiguration,
  occurrence : String,
  current_time : () -> String,
  observe? : (@resident.ResidentSourceComputeEvent) -> Bool,
  sources~ : Array[@resident.ResidentSourceConfiguration]? = None,
) -> Result[NativeClientSourceWork, NativeClientSourceWorkIssue] {
  let installed_sources = sources.unwrap_or([configuration.source])
  let scope = @host.client_request_authority_scope_cid(request)
  let authorize_source = source_ref => {
    native_local_source_authorized(
      self, crypto, principal, connection, scope, source_ref,
    )
  }
  if !native_local_run_submission_authorized(
      self, crypto, principal, connection, scope,
    ) {
    return Err(AuthorizationDenied)
  }
  let (requirements, selected_sources) = match
    prepare_native_local_source_requirements(
      prepared, configuration, installed_sources, authorize_source,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let inputs = match
    @resident.prepare_resident_source_inputs(
      prepared,
      configuration,
      installed_sources,
      requirements~,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Work(issue))
  }
  let current_authorization = () => selected_sources.all(authorize_source)
  open_native_client_local_source_work(
    self.journal,
    request,
    prepared,
    compiled,
    definition,
    configuration,
    occurrence,
    current_time,
    current_authorization,
    inputs~,
    authorize_source~,
    observe?,
  )
}
