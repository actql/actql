///|
pub type ClientNodeModelWaitingStorage = (
  (String, String, Double, Double, Bytes) -> Bool,
  (String, String, Bool, Double, Double, Bytes) -> Bool,
) -> Bool

///|
pub type ClientNodeModelWaitingObserve = (
  ClientNodeSubmissionPhysicalRead,
  () -> Bool,
) -> Result[(String, String, String, String), Int32]

///|
/// The caller loans one original Write to stage. Observation borrows a new
/// Read with its own currentness check.
#export_name("clientPrepareNodeModelWaitingCheckpoint")
pub fn client_prepare_node_model_waiting_checkpoint(
  compiled : @publication_host.ClientCompiledRun,
  request : @publication_host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  scope : @publication.BoundModelInvocationScope,
  review : @publication.RunEvidenceValue,
  body : String,
  authorization_context_cid : String,
  environment_binding_cid : String,
  at : String,
  physical_read : ClientNodeSubmissionPhysicalRead,
  current : () -> Bool,
  fund_artifact : (Int32, Int32, Int32) -> Bool,
  fund_run : ClientNodeJournalDecodeFunding,
  fund_checkpoint : () -> Bool,
  fund_encode : (Int32, Int32, Int32) -> Bool,
) -> Result[
  (ClientNodeModelWaitingStorage, ClientNodeModelWaitingObserve),
  @publication_host.ClientModelWaitingCheckpointIssue,
] {
  if !current() {
    return Err(@publication_host.NotCurrent)
  }
  guard client_node_submission_read_point(
      physical_read,
      "client_runs",
      @publication_host.client_request_scope_cid(request),
      @publication_host.CLIENT_RUN_JOURNAL_BODY_BYTES.to_int64(),
    )
    is Ok(Some(before)) else {
    return Err(@publication_host.ForeignOriginal)
  }
  let plan = match
    @publication_host.prepare_client_model_waiting_checkpoint_body(
      request,
      compiled,
      definition,
      before,
      body,
      scope,
      review,
      authorization_context_cid,
      environment_binding_cid,
      at,
      current,
      fund_artifact,
      stage => client_fund_node_run_journal_decode(stage, fund_run),
      fund_checkpoint,
      (bytes, nodes, depth) => {
        if fund_encode(bytes, nodes, depth) {
          Ok(())
        } else {
          Err(@publication_host.CapacityExceeded)
        }
      },
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let visit : ClientNodeModelWaitingStorage = (guard_run, mutate) => {
    let (before, writes) = @publication_host.client_model_waiting_checkpoint_storage(
      plan,
    )
    current() &&
    client_visit_node_submission_exact_rows([before], guard_run) &&
    writes.all(write => {
      client_visit_node_submission_mutation(
        write.target.namespace_name,
        write.target.key,
        write.expected_revision,
        write.body,
        mutate,
      )
    }) &&
    current()
  }
  let observe : ClientNodeModelWaitingObserve = (read, read_current) => {
    if !read_current() {
      return Err(1)
    }
    let checked = @publication_host.confirm_client_model_waiting_checkpoint_write(
      plan,
      (namespace_name, key, bound) => {
        client_node_submission_read_point(read, namespace_name, key, bound)
      },
      2,
    )
    if !read_current() {
      return Err(1)
    }
    checked.map(@publication_host.client_model_waiting_checkpoint_projection)
  }
  Ok((visit, observe))
}
