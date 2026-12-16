///|
/// The already checked preparation and the original installation's coordinates.
/// The entrypoint supplies these from its own selected installation.
pub(all) struct NativeLocalValuesRunSelection {
  reference : NativeClientSubmissionReference
  attempt : String
  preparation : NativeClientSubmittedPreparation
  request : @host.ClientRequestIdentity
  namespace_id : String
  result_policy_cid : String
  result_policy_wire : String
  result_payload_bytes : Int64
  installation_name : String
  sdk_policy : NativeLocalRunPolicyBinding?
}

///|
pub(all) struct NativeLocalValuesRunDefinition {
  compiled : @host.ClientCompiledRun
  definition : @publication.PublicationContract
  retention : @publication.PublicationContract
}

///|
pub(all) enum NativeLocalValuesRunIssue {
  PolicyPreparation(NativeLocalAdoptionIssue)
  RetentionUnavailable
  CompiledRunUnavailable
  ResultPolicyUnavailable
  DefinitionUnavailable
  Acceptance(NativeLocalAdoptionIssue)
  Authority
  RetainPolicy(NativeLocalAdoptionIssue)
  CancellationInstallation
  CancellationBinding(NativeLocalAdoptionIssue)
  Publisher(NativeLocalPublisherBindingIssue)
  Publication(NativeLocalValuesExecutionPublicationIssue)
}

///|
/// Installation-specific ownership and presentation. Entry points keep their
/// physical acquisitions, return the original handles and project results.
pub(all) struct NativeLocalValuesRunPorts[Output, Failure] {
  clock : () -> Double
  issue_time : String
  publication_time : () -> String
  compile : (@publication.PublicationContract) -> Result[@host.ClientRunCompilation, Failure]
  adopt : (NativeLocalValuesRunDefinition) -> Result[Unit, Failure]
  observe : () -> Result[Output, Failure]
  selection_current : (() -> Bool)?
  open_store : () -> Result[(NativeLocalStoreOperation, @publication_store.Store), Failure]
  before_publisher : (() -> Result[Unit, Failure])?
  open_work : (
    NativeLocalValuesRunDefinition,
    NativeLocalStoreOperation,
    @publication_store.Store,
  ) -> Result[NativeClientValuesWork, Failure]
  authoring : () -> Result[@publication.RunEvidenceValue, Failure]
  retain : (NativeLocalValuesPublicationStage) -> Unit
  finish : (NativeClientSubmittedIntentRecord, NativeClientSavedRunState) -> Result[Output, Failure]
  refuse : (NativeLocalValuesRunIssue) -> Failure
}

///|
/// The installed ordinary Values run follows one order on both targets.
/// Only the original accepted request can be observed on a repeated attempt.
pub fn[Output, Failure] NativeLocalJournalCapture::run_original_local_values(
  self : Self,
  host : NativeLocalHostConnection,
  policy : NativeLocalRunPolicyBinding,
  prepared : @host.PreparedClientProgram,
  selection : NativeLocalValuesRunSelection,
  ports : NativeLocalValuesRunPorts[Output, Failure],
) -> Result[Output, Failure] {
  let (principal, connection) = policy.subjects()
  let scope = @host.client_request_authority_scope_cid(selection.request)
  let (retention, issued_at, until) = match
    self.prepare_local_compiled_run_in_original_read(
      policy,
      selection.reference,
      selection.preparation,
      selection.request,
      ports.issue_time,
      (ports.clock)(),
    ) {
    Ok(ObserveAcceptedRun) => return (ports.observe)()
    Ok(PrepareCompiledRun(retention, issued_at, until)) => (retention, issued_at, until)
    Ok(RetentionUnavailable) => return Err((ports.refuse)(RetentionUnavailable))
    Err(issue) => return Err((ports.refuse)(PolicyPreparation(issue)))
  }
  let compilation = match (ports.compile)(retention) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let configuration = match self.configuration_in_original_read() {
    Ok(value) => value
    Err(issue) => return Err((ports.refuse)(PolicyPreparation(issue)))
  }
  if compilation is @host.Effects(_) {
    return Err((ports.refuse)(CompiledRunUnavailable))
  }
  guard @host.issue_client_local_compiled_run(
      prepared, compilation, scope, configuration.configuration_cid(), until,
    ) is Ok(compiled) else {
      return Err((ports.refuse)(CompiledRunUnavailable))
  }
  guard @host.with_client_source_free_result_policy(
      compiled, selection.result_policy_cid, selection.result_policy_wire,
      65536, 8192, 64,
    ) is Ok(compiled) &&
    @host.client_compiled_run_serialization(compiled) is None else {
    return Err((ports.refuse)(ResultPolicyUnavailable))
  }
  guard @host.issue_client_compiled_run_definition(
      compiled,
      selection.namespace_id,
      native_client_submission_request_id(selection.reference),
      issued_at,
      until,
    ) is Ok(definition) else {
    return Err((ports.refuse)(DefinitionUnavailable))
  }
  let run : NativeLocalValuesRunDefinition = { compiled, definition, retention, }
  if (ports.adopt)(run) is Err(issue) {
    return Err(issue)
  }
  let accepted = match
    self.accept_local_compiled_run_in_original_read(
      policy, selection.reference, selection.preparation, selection.request,
      compiled, definition, retention, issued_at, ports.clock,
    ) {
    Ok(ObserveWinningRun) => return (ports.observe)()
    Ok(AcceptedCompiledRun(value)) => value
    Err(issue) => return Err((ports.refuse)(Acceptance(issue)))
  }
  guard native_client_submitted_run_admission(accepted) is Some(_) else {
    return Err((ports.refuse)(Acceptance(Journal(CustodyLost))))
  }
  if ports.selection_current is Some(current) && !current() {
    return Err((ports.refuse)(Authority))
  }
  match self.retain_admitted_values_policy_in_original_read(
    principal, connection, scope, selection.request, prepared, compiled, definition,
  ) {
    None => return Err((ports.refuse)(Authority))
    Some(Err(issue)) => return Err((ports.refuse)(RetainPolicy(issue)))
    Some(Ok(_)) => ()
  }
  let (operation, store) = match (ports.open_store)() {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard install_native_client_cancellation_publication(
      store, selection.namespace_id, 65536, 8192, 64,
    ) is Ok(cancellation) else {
    return Err((ports.refuse)(CancellationInstallation))
  }
  if self.bind_installed_publication_in_original_read(
    principal, connection, selection.request, cancellation,
  ) is Err(issue) {
    return Err((ports.refuse)(CancellationBinding(issue)))
  }
  if ports.before_publisher is Some(check) && check() is Err(issue) {
    return Err(issue)
  }
  let publisher = match host.bind_original_run_publisher(
    operation, principal, connection, selection.request, definition,
    selection.installation_name, store, sdk_policy=selection.sdk_policy,
  ) {
    Ok(value) => value
    Err(issue) => return Err((ports.refuse)(Publisher(issue)))
  }
  (ports.retain)(BoundPublisher(publisher))
  self.publish_original_local_values(
    operation,
    publisher,
    selection.reference,
    compiled,
    retention,
    selection.result_policy_cid,
    selection.result_payload_bytes,
    selection.attempt,
    ports.authoring,
    ports.publication_time,
    () => (ports.open_work)(run, operation, store),
    ports.retain,
    issue => (ports.refuse)(Publication(issue)),
  ).bind(saved => (ports.finish)(accepted, saved))
}
