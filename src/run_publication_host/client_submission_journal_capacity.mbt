///|
/// Use the same checked Result inventory for every ordinary Local publication.
/// Compilation profiles affect dispatch, while the saved Manifest and state
/// use the same codecs on each of them.
pub fn check_client_submission_journal_capacity(
  prepared : PreparedClientProgram,
  reference : ClientSubmissionReferenceRecord,
  intent : ClientSubmittedIntent,
  node_status~ : Bool,
  restart~ : Bool = false,
  max_retained_intent_bytes~ : Int64,
) -> Result[Unit, ClientJournalEncodingIssue] {
  let id = client_submission_reference_record_request_id(reference)
  guard prepare_source_free_client_request_identity(
      prepared,
      reference.epoch.authority_scope_cid,
      id,
    )
    is Ok(request) else {
    return Err(Encoding)
  }
  let mut model_outcome = false
  for task in 0..<@strategy.graph_task_count(prepared.graph) {
    if prepared_client_infer_execution_occurrence(prepared, task) is Some(_) {
      model_outcome = true
      break
    }
  }
  measure_client_submission_capacity(
    prepared.graph,
    reference,
    intent,
    request,
    node_status,
    restart,
    max_retained_intent_bytes,
    model_outcome~,
  )
}

///|
pub fn check_client_effect_submission_journal_capacity(
  prepared : PreparedClientEffectComputation,
  reference : ClientSubmissionReferenceRecord,
  intent : ClientSubmittedIntent,
  node_status~ : Bool = false,
  restart~ : Bool = false,
  max_retained_intent_bytes~ : Int64,
) -> Result[Unit, ClientJournalEncodingIssue] {
  guard prepare_client_effect_request_identity(
      prepared,
      reference.epoch.authority_scope_cid,
      client_submission_reference_record_request_id(reference),
      client_submitted_intent_cid(intent),
    )
    is Ok(request) else {
    return Err(Encoding)
  }
  measure_client_submission_capacity(
    @strategy.checked_effect_computation_graph(prepared.graph),
    reference,
    intent,
    request,
    node_status,
    restart,
    max_retained_intent_bytes,
    model_outcome=true,
  )
}

///|
fn measure_client_submission_capacity(
  graph : @strategy.CheckedDAG,
  reference : ClientSubmissionReferenceRecord,
  intent : ClientSubmittedIntent,
  request : ClientRequestIdentity,
  node_status : Bool,
  restart : Bool,
  max_retained_intent_bytes : Int64,
  model_outcome~ : Bool,
) -> Result[Unit, ClientJournalEncodingIssue] {
  // The Journal charges the exact retained intent against the adopted
  // cumulative budget. Escaping and the mutable state have their own
  // encoding geometry and are funded by the original physical Write.
  if intent.wire_bytes.to_int64() > max_retained_intent_bytes {
    return Err(CapacityExceeded)
  }
  let reference_wire = client_submission_reference_record_wire(reference)
  // Count the escaped intent once. Each row emitted below uses the very same
  // string slot with an empty value, whose two quotes remain in its count.
  let limit = try {
    let writer = @encode.measuring_writer(
      CLIENT_FUNDED_SUBMITTED_JOURNAL_BODY_BYTES,
      2,
      1,
    )
    @encode.string_value(writer, client_submitted_intent_wire(intent))
    let (bytes, _, _) = @encode.finish_measurement_usage(writer)
    CLIENT_FUNDED_SUBMITTED_JOURNAL_BODY_BYTES - (bytes - 2)
  } catch {
    @encode.OutputLimit => return Err(CapacityExceeded)
    _ => return Err(Encoding)
  }
  match
    measure_client_submission_row(
      reference_wire,
      limit,
      None,
      None,
      None,
      restart,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let names : Array[String] = []
  let rows : Array[Int64] = []
  let max_observation_revision = 9007199254740991L
  for index in 0..<@strategy.graph_result_count(graph) {
    guard @strategy.graph_result_occurrence(graph, index) is Some(result) else {
      return Err(Encoding)
    }
    names.push(@execution.managed_result_occurrence_name(result))
    // A checked output guard can bound successful publication even when the
    // earlier Source input is unknown. Unproven outputs keep the codec limit.
    let lowered = @lower.bound_preparation(
      @execution.managed_result_occurrence_owner(result),
    )
    let bound = match
      @results.port_target(@execution.managed_result_occurrence_port(result)) {
      @pipeline.Step(step) =>
        submitted_result_row_bound(lowered, step, 8192).map(count => {
          count.to_int64()
        })
      _ => None
    }
    rows.push(bound.unwrap_or(max_observation_revision))
  }
  let run_id = if node_status {
    "00000000-0000-4000-8000-000000000000"
  } else {
    client_submission_reference_record_request_id(reference)
  }
  let cid = "sha256:" + "0".repeat(64)
  let at = "2000-01-01T00:00:00.000Z"
  let admitted_revision = if node_status {
    max_observation_revision
  } else {
    9223372036854775807L
  }
  let admission = Some(
    client_submitted_run_admission_wire(request, cid, admitted_revision).map_err(_ => {
        ClientJournalEncodingIssue::Encoding
      },
    ),
  )
  match
    measure_client_submission_row(
      reference_wire,
      limit,
      admission,
      None,
      Some((0L, None)),
      restart,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  // The saved state and its observation key both carry the Run revision.
  let control : @publication.RunControlFacts = {
    revision: 2147483647,
    cancellation_requested: false,
    physically_unstarted: false,
    pre_dispatch_failure_confirmed: false,
    physical_close_confirmed: true,
  }
  let measure_terminal = (state, manifest, locator) => {
    guard @publication.prepare_run_state_observation(
        state,
        run_id,
        max_observation_revision,
        65536,
        8192,
        64,
        control=Some(control),
      )
      is Ok(observation) &&
      observation.wire(max_observation_revision) is Ok(wire) &&
      encode_client_run_state_original_body(cid, manifest, wire, locator)
      is Ok(original) else {
      return Err(ClientJournalEncodingIssue::CapacityExceeded)
    }
    measure_client_submission_row(
      reference_wire,
      limit,
      admission,
      Some(original),
      Some((max_observation_revision, Some(observation.key()))),
      restart,
    )
  }
  for
    outcome in [
      Some(@publication.RunOutcomeStatus::Failed),
      Some(@publication.RunOutcomeStatus::Cancelled),
      None,
    ] {
    guard @publication.issue_effect_free_unpublished_run_state_wire(
        run_id,
        at,
        names,
        true,
        false,
        65536,
        8192,
        64,
        observed_terminal_outcome=outcome,
        execution_unknown=outcome is None,
      )
      is Ok(state) else {
      return Err(CapacityExceeded)
    }
    let locator = if model_outcome && outcome is None {
      Some(DependentModelUnknown(cid, cid))
    } else {
      None
    }
    match measure_terminal(state, None, locator) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
  }
  if model_outcome {
    guard @publication.measure_model_http_failed_run_state_wire(
        run_id, at, names,
      )
      is Ok(state) else {
      return Err(CapacityExceeded)
    }
    match measure_terminal(state, None, Some(ModelFailure(cid, cid))) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
  }
  // The measured Manifest must fit inside the same original state
  // envelope that measure_terminal encodes below, including JSON quoting.
  guard @publication.measure_complete_result_manifest_wire(
      names,
      rows,
      max_wire_bytes=CLIENT_RUN_STATE_ORIGINAL_BYTES,
    )
    is Some(manifest) else {
    return Err(CapacityExceeded)
  }
  let observed_at = names.map(_ => at)
  let unknown_reason = if node_status {
    @publication.StoreQueryFailed
  } else {
    @publication.VerificationPending
  }
  // A mixed success lists only the unknown Results if any are unknown, or
  // only the available Results otherwise. Each omitted escaped name saves
  // at least as many bytes as a longer observation for that Result adds.
  // Measure both full lists: the all-available Node state has a shorter
  // action but can exceed the all-unknown state with many Results.
  for
    (availability, reason) in [
      (@publication.ResultAvailabilityState::Unknown, unknown_reason),
      (
        @publication.ResultAvailabilityState::Available,
        @publication.ConfirmedPresent,
      ),
    ] {
    let observations : Array[@publication.ResultAvailability] = names.map(name => {
      name,
      state: availability,
      reason,
    })
    guard @publication.issue_succeeded_run_state(
        run_id, at, names, observations, observed_at, 65536, 8192, 64,
      )
      is Ok(state) else {
      return Err(CapacityExceeded)
    }
    match measure_terminal(state, Some(manifest), None) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
  }
  Ok(())
}

///|
fn submitted_result_row_bound(
  prepared : @lower.Prepared,
  target : Int32,
  max_work : Int32,
) -> Int32? {
  guard target >= 0 && target < @lower.node_count(prepared) && target < max_work else {
    return None
  }
  let bounds : Array[Int32?] = []
  let mut remaining = max_work - target - 1
  for index in 0..<=target {
    guard @lower.node_at(prepared, index) is Some(node) else { return None }
    let ports = @lower.node_input_count(node)
    if ports > remaining {
      return None
    }
    remaining -= ports
    let inputs : Array[Int32] = []
    for port in 0..<ports {
      if @lower.node_input_target(node, port) is Some(@pipeline.Step(step)) &&
        bounds.get(step) is Some(Some(rows)) {
        inputs.push(rows)
      }
    }
    bounds.push(
      if inputs.length() == ports {
        @lower.node_row_count_bound(node, inputs)
      } else {
        @lower.node_input_independent_row_count_bound(node)
      },
    )
  }
  bounds[target]
}

///|
fn measure_client_submission_row(
  reference_wire : String,
  limit : Int32,
  admission : Result[String, ClientJournalEncodingIssue]?,
  original : String?,
  observation : (Int64, String?)?,
  restart : Bool,
) -> Result[Unit, ClientJournalEncodingIssue] {
  if limit < 1 {
    return Err(CapacityExceeded)
  }
  try {
    let writer = @encode.measuring_writer(limit, 16, 2)
    @encode.begin_object(writer)
    @encode.key(writer, "intent")
    @encode.string_value(writer, "")
    match
      write_client_submitted_row_tail(
        writer,
        reference_wire,
        admission is Some(_),
        admission,
        original,
        observation,
        None,
        None,
        if restart {
          Some("sha256:" + "0".repeat(64))
        } else {
          None
        },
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
