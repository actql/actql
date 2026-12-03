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
  fund_entry : (Int32) -> Bool,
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
fn client_program_model_journal_capacity(
  exists : Bool,
  words : Array[Double],
  select : ((Int64, Int64)?, (Int64, Int64, Int64), Int64) -> Result[
    @model.ModelCallEntryJournalCapacity,
    @model.ModelCallEntryJournalIssue,
  ],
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
  guard select(
      previous,
      (namespace_count, namespace_bytes, namespace_objects),
      store_count,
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
pub fn client_program_visit_infer_entry_journal_write(
  selected : @model.ModelCallEntryJournalWrite,
  maximum_words : Array[Double],
  guard_run : (String, String, Double, Double, Bytes) -> Bool,
  reserve : (String, String, (Bool, Array[Double]) -> Array[Double]) -> Bool,
  mutation : (String, String, Bool, Double, Double, Bytes) -> Bool,
) -> Bool {
  let (run, write) = @model.model_call_entry_journal_write_rows(selected)
  let scope = @model.model_call_entry_journal_capacity_target(selected)
  client_program_visit_infer_model_journal_write(
    [run],
    write,
    scope,
    maximum_words,
    guard_run,
    reserve,
    mutation,
    (previous, totals, count, max_scope, max_reservations) => {
      @model.model_call_entry_journal_capacity_successor(
        selected, previous, totals, count, max_scope, max_reservations,
      )
    },
  )
}

///|
fn client_program_visit_infer_model_journal_write(
  guards : Array[@publication_host.ClientJournalPhysicalExactRow],
  write : @publication_host.ClientJournalPhysicalMutation,
  scope : @publication_host.ClientJournalPhysicalKey,
  maximum_words : Array[Double],
  guard_original : (String, String, Double, Double, Bytes) -> Bool,
  reserve : (String, String, (Bool, Array[Double]) -> Array[Double]) -> Bool,
  mutation : (String, String, Bool, Double, Double, Bytes) -> Bool,
  select : ((Int64, Int64)?, (Int64, Int64, Int64), Int64, Int64, Int64) -> Result[
    @model.ModelCallEntryJournalCapacity,
    @model.ModelCallEntryJournalIssue,
  ],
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
  client_visit_node_submission_exact_rows(guards, guard_original) &&
  reserve(scope.namespace_name, scope.key, (exists, words) => {
    client_program_model_journal_capacity(exists, words, (
      previous,
      totals,
      count,
    ) => {
      select(previous, totals, count, maximum_scope_bytes, maximum_reservations)
    })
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
/// The installed owner lends the still-active INFER and its known Entry
/// original after holding the response and evidence in the original Store.
#export_name("clientProgramPrepareInferSettlementJournalWrite")
pub fn client_program_prepare_infer_settlement_journal_write(
  active : @infer_host.Execution,
  prepared : @model.ModelPreparedCallSet,
  entry : @model.ModelCallEntryJournalWrite,
  request : @publication_host.ClientRequestIdentity,
  publisher : @publication_host.ClientLocalNodeValuesPublicationBinding,
  read : ClientNodeSubmissionPhysicalRead,
  absent : (String, String) -> Bool,
  fund_run : ClientNodeJournalDecodeFunding,
  fund_index : (Int32) -> Bool,
) -> Result[
  @infer_host.ModelCallSettlementJournalWrite?,
  @model.ModelCallEntryJournalIssue,
] {
  let (run_target, entry_target) = @model.model_call_entry_journal_write_rows(
    entry,
  )
  guard @model.prepared_model_scope(prepared) is Some(scope) &&
    client_node_submission_read_point(
      read,
      run_target.namespace_name,
      run_target.row.key,
      @publication_host.CLIENT_RUN_JOURNAL_BODY_BYTES.to_int64(),
    )
    is Ok(Some(run)) &&
    client_node_submission_read_point(
      read,
      entry_target.target.namespace_name,
      entry_target.target.key,
      entry_target.body.length().to_int64(),
    )
    is Ok(Some(original_entry)) &&
    @infer_host.prepare_call_settlement_original(active, prepared, scope)
    is Ok(proof) else {
    return Err(@model.ForeignOriginal)
  }
  @infer_host.prepare_call_settlement_journal_write(
    active,
    proof,
    entry,
    request,
    publisher,
    run,
    original_entry,
    stage => client_fund_node_run_journal_decode(stage, fund_run),
    fund_index,
    point => absent(point.namespace_name, point.key),
  )
}

///|
pub fn client_program_visit_infer_settlement_journal_write(
  selected : @infer_host.ModelCallSettlementJournalWrite,
  maximum_words : Array[Double],
  guard_original : (String, String, Double, Double, Bytes) -> Bool,
  reserve : (String, String, (Bool, Array[Double]) -> Array[Double]) -> Bool,
  mutation : (String, String, Bool, Double, Double, Bytes) -> Bool,
) -> Bool {
  let (guards, write) = @infer_host.call_settlement_journal_write_rows(selected)
  let scope = @infer_host.call_settlement_journal_capacity_target(selected)
  client_program_visit_infer_model_journal_write(
    guards,
    write,
    scope,
    maximum_words,
    guard_original,
    reserve,
    mutation,
    (previous, totals, count, max_scope, max_reservations) => {
      @infer_host.call_settlement_journal_capacity_successor(
        selected, previous, totals, count, max_scope, max_reservations,
      )
    },
  )
}

///|
/// This observes exact durable data and does not acknowledge the settlement.
#export_name("clientProgramObserveInferSettlementJournalWrite")
pub fn client_program_observe_infer_settlement_journal_write(
  selected : @infer_host.ModelCallSettlementJournalWrite,
  read : ClientNodeSubmissionPhysicalRead,
) -> Result[Bool, Int32] {
  let (_, write) = @infer_host.call_settlement_journal_write_rows(selected)
  client_node_submission_read_point(
    read,
    write.target.namespace_name,
    write.target.key,
    write.body.length().to_int64(),
  ).map(row => {
    row is Some(actual) &&
    @infer_host.call_settlement_journal_matches_saved(selected, actual)
  })
}

///|
/// Read back the same attempt using its original funded extent. The receipt
/// stays data. The existing poll/send gate still owns permission and cleanup.
#export_name("clientProgramObserveInferEntryJournalWrite")
pub fn client_program_observe_infer_entry_journal_write(
  selected : @model.ModelCallEntryJournalWrite,
  prepared : @model.ModelPreparedCallSet,
  read : ClientNodeSubmissionPhysicalRead,
) -> Result[Bool, Int32] {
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

///|
#export_name("clientProgramVisitInferEntryJournalWrite")
pub fn client_program_visit_infer_entry_journal_write__js(
  js_arg_0 : @model.ModelCallEntryJournalWrite,
  js_arg_1 : FixedArray[Double],
  js_arg_2 : (String, String, Double, Double, Bytes) -> Bool,
  js_arg_3 : (String, String, (Bool, FixedArray[Double]) -> FixedArray[Double]) -> Bool,
  js_arg_4 : (String, String, Bool, Double, Double, Bytes) -> Bool,
) -> Bool {
  let js_boundary_export_result = client_program_visit_infer_entry_journal_write(
    js_arg_0,
    Array::from_fixed_array(js_arg_1),
    js_arg_2,
    {
      let js_boundary_callback_0 = js_arg_3
      let js_boundary_callback_wrapper_1 = fn(
        js_boundary_argument_2 : String,
        js_boundary_argument_3 : String,
        js_boundary_argument_4 : (Bool, Array[Double]) -> Array[Double],
      ) -> Bool {
        let js_boundary_returned_5 = js_boundary_callback_0(
          js_boundary_argument_2,
          js_boundary_argument_3,
          {
            let js_boundary_callback_6 = js_boundary_argument_4
            let js_boundary_callback_wrapper_7 = fn(
              js_boundary_argument_8 : Bool,
              js_boundary_argument_9 : FixedArray[Double],
            ) -> FixedArray[Double] {
              let js_boundary_returned_10 = js_boundary_callback_6(
                js_boundary_argument_8,
                Array::from_fixed_array(js_boundary_argument_9),
              )
              FixedArray::from_array(js_boundary_returned_10[:])
            }
            js_boundary_callback_wrapper_7
          },
        )
        js_boundary_returned_5
      }
      js_boundary_callback_wrapper_1
    },
    js_arg_4,
  )
  js_boundary_export_result
}

///|
#export_name("clientProgramVisitInferSettlementJournalWrite")
pub fn client_program_visit_infer_settlement_journal_write__js(
  js_arg_0 : @infer_host.ModelCallSettlementJournalWrite,
  js_arg_1 : FixedArray[Double],
  js_arg_2 : (String, String, Double, Double, Bytes) -> Bool,
  js_arg_3 : (String, String, (Bool, FixedArray[Double]) -> FixedArray[Double]) -> Bool,
  js_arg_4 : (String, String, Bool, Double, Double, Bytes) -> Bool,
) -> Bool {
  let js_boundary_export_result = client_program_visit_infer_settlement_journal_write(
    js_arg_0,
    Array::from_fixed_array(js_arg_1),
    js_arg_2,
    {
      let js_boundary_callback_0 = js_arg_3
      let js_boundary_callback_wrapper_1 = fn(
        js_boundary_argument_2 : String,
        js_boundary_argument_3 : String,
        js_boundary_argument_4 : (Bool, Array[Double]) -> Array[Double],
      ) -> Bool {
        let js_boundary_returned_5 = js_boundary_callback_0(
          js_boundary_argument_2,
          js_boundary_argument_3,
          {
            let js_boundary_callback_6 = js_boundary_argument_4
            let js_boundary_callback_wrapper_7 = fn(
              js_boundary_argument_8 : Bool,
              js_boundary_argument_9 : FixedArray[Double],
            ) -> FixedArray[Double] {
              let js_boundary_returned_10 = js_boundary_callback_6(
                js_boundary_argument_8,
                Array::from_fixed_array(js_boundary_argument_9),
              )
              FixedArray::from_array(js_boundary_returned_10[:])
            }
            js_boundary_callback_wrapper_7
          },
        )
        js_boundary_returned_5
      }
      js_boundary_callback_wrapper_1
    },
    js_arg_4,
  )
  js_boundary_export_result
}
