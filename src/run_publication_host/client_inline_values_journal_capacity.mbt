///|
/// Check the original inline Values submission before accepting it. The
/// checked pipeline supplies its successful output cardinality bound. CIDs
/// and UTC observations below supply only the width/escaping of future data.
pub fn check_client_inline_values_journal_capacity(
  prepared : PreparedClientProgram,
  reference : ClientSubmissionReferenceRecord,
  intent : ClientSubmittedIntent,
  node_status~ : Bool,
) -> Result[Unit, ClientJournalEncodingIssue] {
  let graph = prepared.graph
  if !client_values_row_limit_supported(graph, 1) ||
    !prepared_client_serialization_occurrences(prepared).is_empty() ||
    client_submitted_intent_execution_profile(intent) is Debug {
    return Ok(())
  }
  let reference_wire = client_submission_reference_record_wire(reference)
  match
    measure_client_inline_values_submission_row(
      reference_wire,
      intent,
      None,
      None,
      None,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  guard @strategy.graph_task_owner(graph, 0) is Some(owner) else {
    return Err(Encoding)
  }
  let lowered = @lower.bound_preparation(owner)
  let names : Array[String] = []
  let rows : Array[Int32] = []
  for index in 0..<@strategy.graph_result_count(graph) {
    guard @strategy.graph_result_occurrence(graph, index) is Some(result) &&
      @results.port_target(@execution.managed_result_occurrence_port(result))
      is @pipeline.Step(step) else {
      return Err(Encoding)
    }
    names.push(@execution.managed_result_occurrence_name(result))
    rows.push(
      @lower.prepared_closed_row_bound(lowered, 8192, target_step=Some(step))
      .map(bound => bound.0)
      .unwrap_or(2147483647),
    )
  }
  let id = client_submission_reference_record_request_id(reference)
  guard prepare_source_free_client_request_identity(
      prepared,
      reference.epoch.authority_scope_cid,
      id,
    )
    is Ok(request) else {
    return Err(Encoding)
  }
  // The Node plan gives a new occurrence a UUID. The Native CLI uses the
  // original submission request ID as the Run ID. It appears twice in
  // the terminal row, once in the state and once in its observation key.
  let run_id = if node_status {
    "00000000-0000-4000-8000-000000000000"
  } else {
    id
  }
  let cid = "sha256:" + "0".repeat(64)
  let at = "2000-01-01T00:00:00.000Z"
  let admission = Some(
    client_submitted_run_admission_wire(request, cid, 0L).map_err(_ => {
      ClientJournalEncodingIssue::Encoding
    }),
  )
  // Unknown with a pending verification includes every name in the refresh
  // action. The Node observer can report a failed Store query instead. A
  // result with no refresh action drops its name from that action's array.
  let observations : Array[@publication.ResultAvailability] = names.map(name => {
    name,
    state: @publication.Unknown,
    reason: if node_status {
      @publication.StoreQueryFailed
    } else {
      @publication.VerificationPending
    },
  })
  guard @publication.issue_succeeded_run_state(
      run_id,
      at,
      names,
      observations,
      names.map(_ => at),
      65536,
      8192,
      64,
    )
    is Ok(state) &&
    @publication.measure_complete_result_manifest_wire(names, rows)
    is Some(manifest) else {
    return Err(CapacityExceeded)
  }
  let control : @publication.RunControlFacts? = if node_status {
    Some({
      revision: 0,
      cancellation_requested: false,
      physically_unstarted: false,
      pre_dispatch_failure_confirmed: false,
      physical_close_confirmed: true,
    })
  } else {
    None
  }
  guard @publication.prepare_run_state_observation(
      state,
      run_id,
      0L,
      65536,
      8192,
      64,
      control~,
    )
    is Ok(observation) &&
    observation.wire(0L) is Ok(state) &&
    encode_client_run_state_original_body(cid, Some(manifest), state, None)
    is Ok(original) else {
    return Err(CapacityExceeded)
  }
  measure_client_inline_values_submission_row(
    reference_wire,
    intent,
    admission,
    None,
    Some((0L, None)),
  ).bind(_ => {
    measure_client_inline_values_submission_row(
      reference_wire,
      intent,
      admission,
      Some(original),
      Some((0L, Some(observation.key()))),
    )
  })
}

///|
fn measure_client_inline_values_submission_row(
  reference_wire : String,
  intent : ClientSubmittedIntent,
  admission : Result[String, ClientJournalEncodingIssue]?,
  original : String?,
  observation : (Int64, String?)?,
) -> Result[Unit, ClientJournalEncodingIssue] {
  try {
    let writer = @encode.measuring_writer(
      CLIENT_SUBMITTED_JOURNAL_BODY_BYTES,
      16,
      2,
    )
    @encode.begin_object(writer)
    @encode.key(writer, "intent")
    @encode.string_value(writer, client_submitted_intent_wire(intent))
    match
      write_client_submitted_row_tail(
        writer,
        reference_wire,
        admission is Some(_),
        admission,
        original,
        observation,
        None,
      ) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
    ignore(@encode.finish_measurement_usage(writer))
    Ok(())
  } catch {
    @encode.OutputLimit => Err(CapacityExceeded)
    _ => Err(Encoding)
  }
}
