///|
// Private installed adapter ports. These observations neither enable an async
// profile nor grant transport authority; the original Model owner does both.
#export_name("clientProgramBindInferModelEntryPersistence")
pub fn client_program_bind_infer_model_entry_persistence(
  active : @infer_host.Execution,
  prepared : @model.ModelPreparedCallSet,
  admission : @publication_host.ClientInferDispatchAdmission,
  begin : (@model.ModelCallEntry) -> @model.ModelCallEntryPersistence?,
) -> Result[Unit, @infer_host.InvocationBindingIssue] {
  @infer_host.bind_model_entry_persistence(active, prepared, admission, begin)
}

///|
#export_name("clientProgramCreateInferCallEntryPersistence")
pub fn client_program_create_infer_call_entry_persistence(
  entry : @model.ModelCallEntry,
  prepared : @model.ModelPreparedCallSet,
  poll : () -> @model.ModelEntryPersistenceObservation,
) -> @model.ModelCallEntryPersistence? {
  @model.model_call_entry_persistence(entry, prepared, poll)
}

///|
#export_name("clientProgramInferCallEntryPersistencePending")
pub fn client_program_infer_call_entry_persistence_pending() -> @model.ModelEntryPersistenceObservation {
  @model.Pending
}

///|
#export_name("clientProgramInferCallEntryPersistenceUnknown")
pub fn client_program_infer_call_entry_persistence_unknown() -> @model.ModelEntryPersistenceObservation {
  @model.Unknown
}

///|
#export_name("clientProgramInferCallEntryPersistenceSaved")
pub fn client_program_infer_call_entry_persistence_saved(
  acknowledgement : @model.ModelCallEntryAcknowledgement,
) -> @model.ModelEntryPersistenceObservation {
  @model.Saved(acknowledgement)
}

///|
/// The same original Entry can enter from immediate dispatch or an admitted
/// resume. The Node Store supplies the already selected Run row in its Write.
#export_name("clientProgramPrepareInferEntryJournalWrite")
pub fn client_program_prepare_infer_entry_journal_write(
  entry : @model.ModelCallEntry,
  prepared : @model.ModelPreparedCallSet,
  compiled : @publication_host.ClientCompiledRun,
  request : @publication_host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  read : ClientNodeSubmissionPhysicalRead,
  absent : (String, String) -> Bool,
  fund_run : ClientNodeJournalDecodeFunding,
  fund_entry : (Int) -> Bool,
) -> Result[
  @model.ModelCallEntryJournalWrite?,
  @model.ModelCallEntryJournalIssue,
] {
  guard client_node_submission_read_point(
      read,
      "client_runs",
      @publication_host.client_request_scope_cid(request),
      @publication_host.CLIENT_RUN_JOURNAL_BODY_BYTES.to_int64(),
    )
    is Ok(Some(run)) else {
    return Err(@model.ForeignOriginal)
  }
  @model.prepare_model_call_entry_journal_write(
    entry,
    prepared,
    compiled,
    request,
    definition,
    run,
    stage => client_fund_node_run_journal_decode(stage, fund_run),
    point => absent(point.namespace_name, point.key),
    fund_entry,
  )
}

///|
fn client_program_model_entry_capacity(
  plan : @model.ModelCallEntryJournalWrite,
  maximum_scope_bytes : Int64,
  maximum_reservations : Int64,
  exists : Bool,
  words : Array[Double],
) -> Array[Double] {
  guard words.length() == 12 &&
    client_node_submission_nonnegative_word64(words[0], words[1]) is Some(bytes) &&
    client_node_submission_nonnegative_word64(words[2], words[3])
    is Some(objects) &&
    client_node_submission_nonnegative_word64(words[4], words[5])
    is Some(namespace_count) &&
    client_node_submission_nonnegative_word64(words[6], words[7])
    is Some(namespace_bytes) &&
    client_node_submission_nonnegative_word64(words[8], words[9])
    is Some(namespace_objects) &&
    client_node_submission_nonnegative_word64(words[10], words[11])
    is Some(store_count) &&
    (exists || (bytes == 0L && objects == 0L)) else {
    return []
  }
  let previous = if exists { Some((bytes, objects)) } else { None }
  guard @model.model_call_entry_journal_capacity_successor(
      plan,
      previous,
      (namespace_count, namespace_bytes, namespace_objects),
      store_count,
      maximum_scope_bytes,
      maximum_reservations,
    )
    is Ok(successor) else {
    return []
  }
  client_node_delivery_words([
    successor.scope.0,
    successor.scope.1,
    successor.namespace_totals.0,
    successor.namespace_totals.1,
    successor.namespace_totals.2,
    successor.store_reservations,
  ])
}

///|
#export_name("clientProgramVisitInferEntryJournalWrite")
pub fn client_program_visit_infer_entry_journal_write(
  selected : @model.ModelCallEntryJournalWrite,
  maximum_words : Array[Double],
  guard_run : (String, String, Double, Double, Bytes) -> Bool,
  reserve : (String, String, (Bool, Array[Double]) -> Array[Double]) -> Bool,
  mutation : (String, String, Bool, Double, Double, Bytes) -> Bool,
) -> Bool {
  guard maximum_words.length() == 4 &&
    client_node_submission_nonnegative_word64(
      maximum_words[0],
      maximum_words[1],
    )
    is Some(maximum_scope_bytes) &&
    client_node_submission_nonnegative_word64(
      maximum_words[2],
      maximum_words[3],
    )
    is Some(maximum_reservations) else {
    return false
  }
  let (run, write) = @model.model_call_entry_journal_write_rows(selected)
  let scope = @model.model_call_entry_journal_capacity_target(selected)
  client_visit_node_submission_exact_rows([run], guard_run) &&
  reserve(scope.namespace_name, scope.key, (exists, words) => {
    client_program_model_entry_capacity(
      selected, maximum_scope_bytes, maximum_reservations, exists, words,
    )
  }) &&
  client_visit_node_submission_mutation(
    write.target.namespace_name,
    write.target.key,
    write.expected_revision,
    write.body,
    mutation,
  )
}

///|
/// Read back the same attempt using its original funded extent. The receipt
/// stays data. The existing poll/send gate still owns permission and cleanup.
#export_name("clientProgramObserveInferEntryJournalWrite")
pub fn client_program_observe_infer_entry_journal_write(
  selected : @model.ModelCallEntryJournalWrite,
  prepared : @model.ModelPreparedCallSet,
  read : ClientNodeSubmissionPhysicalRead,
) -> Result[Bool, Int] {
  let (_, write) = @model.model_call_entry_journal_write_rows(selected)
  client_node_submission_read_point(
    read,
    write.target.namespace_name,
    write.target.key,
    write.body.length().to_int64(),
  ).map(row => {
    row is Some(actual) &&
    @model.model_call_entry_journal_write_matches_saved(
      selected, prepared, actual,
    )
  })
}
