///|
pub type ClientNodePendingStart = (
  @publication_host.ClientLocalNodeValuesPendingStart,
  @publication.PublicationContract,
  String,
  String,
  String,
)

///|
/// Bind the real Pending Run before the Host awaits its installed authorizer.
/// The returned Definition comes from that same original, not a copied Ref.
#export_name("clientReadNodeValuesPendingStart")
pub fn client_read_node_values_pending_start(
  accepted : @publication_host.ClientLocalNodeValuesFirstWrite,
  reference_wire : String,
  requested : @publication_host.ClientRequestIdentity,
  physical_read : ClientNodeSubmissionPhysicalRead,
  fund_submission : ClientNodeJournalDecodeFunding,
  current : () -> Bool,
) -> Result[ClientNodePendingStart, Int32] {
  if !current() {
    return Err(1)
  }
  guard @publication_host.admit_client_submission_reference_record(
      reference_wire,
    )
    is Ok(reference) else {
    return Err(2)
  }
  let result = @publication_host.read_client_local_node_values_pending_start(
    accepted,
    reference,
    requested,
    (namespace_name, key, limit) => {
      client_node_submission_read_point(
        physical_read, namespace_name, key, limit,
      )
    },
    stage => client_fund_node_submitted_journal_decode(stage, fund_submission),
    2,
  )
  if !current() {
    return Err(1)
  }
  result.bind(pending => {
    match node_values_pending_start(pending) {
      Some(selected) => Ok(selected)
      None => Err(2)
    }
  })
}

///|
fn node_values_pending_start(
  pending : @publication_host.ClientLocalNodeValuesPendingStart,
) -> ClientNodePendingStart? {
  let (_, request, definition) = @publication_host.client_local_node_values_pending_start_originals(
    pending,
  )
  @publication.run_definition_namespace(definition).map(namespace_id => {
    (
      pending,
      definition,
      namespace_id,
      @publication_host.client_request_authority_scope_cid(request),
      @publication.publication_contract_identity(definition),
    )
  })
}

///|
#export_name("clientLocalSavedValuesResume")
pub fn client_local_saved_values_resume(
  saved : @publication_host.ClientLocalSavedRunOriginal,
) -> (String, @publication.PublicationContract?)? {
  @publication_host.client_local_saved_values_resume(saved).map(original => {
    let (definition, retention) = original
    (@publication.publication_contract_json(definition), retention)
  })
}

///|
#export_name("clientInspectNodeSourcePhysicalStart")
pub fn client_inspect_node_source_physical_start(
  saved : @publication_host.ClientLocalSavedRunOriginal,
  physical_read : ClientNodeSubmissionPhysicalRead,
  fund : (Int32, Int32, Int32) -> Bool,
  current : () -> Bool,
) -> Result[Bool, Int32] {
  if !current() {
    return Err(1)
  }
  let result = @publication_host.inspect_client_saved_source_physical_start(
    saved,
    (namespace_name, key, limit) => {
      client_node_submission_read_point(
        physical_read, namespace_name, key, limit,
      )
    },
    fund,
    2,
  )
  if current() {
    result
  } else {
    Err(1)
  }
}

///|
#export_name("clientCheckNodeSavedModelSourceAcquisition")
pub fn client_check_node_saved_model_source_acquisition(
  saved : @publication_host.ClientLocalSavedRunOriginal,
  source : @publication_host.ClientSourceAcquisitionOriginals,
  physical_read : ClientNodeSubmissionPhysicalRead,
  fund : (Int32, Int32, Int32) -> Bool,
  current : () -> Bool,
) -> Bool {
  current() &&
  @publication_host.check_client_saved_model_source_acquisition(
    saved,
    source,
    (namespace_name, key, limit) => {
      client_node_submission_read_point(
        physical_read, namespace_name, key, limit,
      )
    },
    fund,
    2,
  ) &&
  current()
}

///|
#export_name("clientRestoreNodeValuesStart")
pub fn client_restore_node_values_start(
  saved : @publication_host.ClientLocalSavedRunOriginal,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  request : @publication_host.ClientRequestIdentity,
  publication : @publication_host.ClientLocalNodeValuesPublicationBinding,
  policy : @publication_host.ClientLocalNodeValuesInstalledPolicy,
  source : @publication_host.ClientSourceAcquisitionOriginals?,
  retention : @publication.PublicationContract?,
  physical_read : ClientNodeSubmissionPhysicalRead,
  fund_encode : (Int32, Int32, Int32) -> Bool,
  current : () -> Bool,
  reopen_debug : Bool,
) -> Result[(ClientNodePendingStart, ClientNodeValuesPublication), String] {
  if !current() {
    return Err("ClientRunStartDenied")
  }
  let pending = @publication_host.restore_client_local_node_values_start(
    saved,
    compiled,
    definition,
    request,
    publication,
    policy,
    source,
    retention,
    (namespace_name, key, limit) => {
      client_node_submission_read_point(
        physical_read, namespace_name, key, limit,
      )
    },
    (bytes, nodes, depth) => {
      if fund_encode(bytes, nodes, depth) {
        Ok(())
      } else {
        Err(@publication_host.CapacityExceeded)
      }
    },
    2,
    reopen_debug~,
  )
  if !current() {
    return Err("ClientRunStartDenied")
  }
  pending
  .map_err(issue => {
    match issue {
      @publication_host.ChangedOriginal | @publication_host.RequestCancelled =>
        "ClientRunStartDenied"
      _ => "ClientSubmissionUnresolvable"
    }
  })
  .bind(value => {
    match
      (
        node_values_pending_start(value),
        value.retained_values_publication(saved),
      ) {
      (Some(selected), Some(accepted)) =>
        Ok((selected, { accepted, prepare_terminal: (_, _) => Ok(None), }))
      _ => Err("ClientSubmissionUnresolvable")
    }
  })
}

///|
fn prepare_node_values_start_step(
  pending : @publication_host.ClientLocalNodeValuesPendingStart,
  requested : @publication_host.ClientRequestIdentity,
  authorization : Bool,
  publication : @publication_host.ClientLocalNodeValuesPublicationBinding,
  dispatch : @publication_host.ClientLocalNodeValuesObservedStartStep?,
  physical_read : ClientNodeSubmissionPhysicalRead,
  fund_submission : ClientNodeJournalDecodeFunding,
  fund_decode : ClientNodeJournalDecodeFunding,
  fund_encode : (Int32, Int32, Int32) -> Bool,
  current : () -> Bool,
  debug_entry~ : @publication_host.ClientCombinedDebugAcceptedEntry? = None,
) -> Result[
  @publication_host.ClientLocalNodeValuesStartStep,
  @publication_host.ClientLocalNodeValuesStartIssue[Int32],
] {
  if !current() {
    return Err(@publication_host.Observation(1))
  }
  let result = @publication_host.prepare_client_local_node_values_start_step(
    pending,
    requested,
    authorization,
    publication,
    (namespace_name, key, limit) => {
      client_node_submission_read_point(
        physical_read, namespace_name, key, limit,
      )
    },
    stage => client_fund_node_submitted_journal_decode(stage, fund_submission),
    // The start step compares with the already-held request and Definition.
    stage => {
      client_fund_node_run_journal_decode(
        stage,
        fund_decode,
        require_retained_identity=true,
      )
    },
    (bytes, nodes, depth) => {
      if fund_encode(bytes, nodes, depth) {
        Ok(())
      } else {
        Err(@publication_host.CapacityExceeded)
      }
    },
    2,
    dispatch~,
    debug_entry~,
  )
  if !current() {
    return Err(@publication_host.Observation(1))
  }
  result
}

///|
struct ClientNodeValuesDispatchStep {
  step : @publication_host.ClientLocalNodeValuesStartStep
}

///|
#export_name("clientPrepareNodeValuesStartStep")
pub fn client_prepare_node_values_dispatch_step(
  pending : @publication_host.ClientLocalNodeValuesPendingStart,
  requested : @publication_host.ClientRequestIdentity,
  authorization : Bool,
  publication : @publication_host.ClientLocalNodeValuesPublicationBinding,
  physical_read : ClientNodeSubmissionPhysicalRead,
  fund_submission : ClientNodeJournalDecodeFunding,
  fund_decode : ClientNodeJournalDecodeFunding,
  fund_encode : (Int32, Int32, Int32) -> Bool,
  current : () -> Bool,
) -> Result[
  ClientNodeValuesDispatchStep,
  @publication_host.ClientLocalNodeValuesStartIssue[Int32],
] {
  prepare_node_values_start_step(
    pending,
    requested,
    authorization,
    publication,
    None,
    physical_read,
    fund_submission,
    fund_decode,
    fund_encode,
    current,
  ).map(step => { step, })
}

///|
/// Require all three exact predecessors. A revision-only CAS cannot detect
/// a changed Run body at the same generation.
fn visit_node_values_start_step_storage(
  selected : @publication_host.ClientLocalNodeValuesStartStep,
  guard_row : (String, String, Double, Double, Bytes) -> Bool,
  mutation : (String, String, Bool, Double, Double, Bytes) -> Bool,
) -> Bool {
  let (guards, run, next) = @publication_host.client_local_node_values_start_step_rows(
    selected,
  )
  guards.push({ namespace_name: "client_runs", row: run, })
  client_visit_node_submission_exact_rows(guards, guard_row) &&
  (
    selected.retained_reservation() ||
    client_visit_node_submission_mutation(
      "client_runs",
      run.key,
      Some(run.revision),
      next,
      mutation,
    )
  )
}

///|
#export_name("clientVisitNodeValuesStartStepStorage")
pub fn client_visit_node_values_dispatch_step_storage(
  selected : ClientNodeValuesDispatchStep,
  guard_row : (String, String, Double, Double, Bytes) -> Bool,
  mutation : (String, String, Bool, Double, Double, Bytes) -> Bool,
) -> Bool {
  visit_node_values_start_step_storage(selected.step, guard_row, mutation)
}

///|
/// Read the exact durable successor in this Store. This projection supplies
/// no acknowledgement of a lost COMMIT reply and never invokes Compute.
fn observe_node_values_start_step(
  selected : @publication_host.ClientLocalNodeValuesStartStep,
  reference_wire : String,
  physical_read : ClientNodeSubmissionPhysicalRead,
  fund_submission : ClientNodeJournalDecodeFunding,
  current : () -> Bool,
) -> Result[@publication_host.ClientLocalNodeValuesObservedStartStep, Int32] {
  if !current() {
    return Err(1)
  }
  guard @publication_host.admit_client_submission_reference_record(
      reference_wire,
    )
    is Ok(reference) else {
    return Err(2)
  }
  let result = @publication_host.observe_client_local_node_values_start_step(
    selected,
    reference,
    (namespace_name, key, limit) => {
      client_node_submission_read_point(
        physical_read, namespace_name, key, limit,
      )
    },
    stage => client_fund_node_submitted_journal_decode(stage, fund_submission),
    2,
  )
  if !current() {
    return Err(1)
  }
  result
}

///|
#export_name("clientObserveNodeValuesStartStep")
pub fn client_observe_node_values_dispatch_step(
  selected : ClientNodeValuesDispatchStep,
  reference_wire : String,
  physical_read : ClientNodeSubmissionPhysicalRead,
  fund_submission : ClientNodeJournalDecodeFunding,
  current : () -> Bool,
) -> Result[@publication_host.ClientLocalNodeValuesObservedStartStep, Int32] {
  observe_node_values_start_step(
    selected.step,
    reference_wire,
    physical_read,
    fund_submission,
    current,
  )
}

///|
struct ClientNodeValuesPhysicalClaim {
  step : @publication_host.ClientLocalNodeValuesStartStep
  receipt : @publication_host.ClientLocalNodeValuesExecutionOwnerReceipt
  sample_start : @publication_host.ClientJournalPhysicalMutation?
  mut debug_boundary : @publication_host.ClientCombinedDebugTaskBoundary?
}

///|
#export_name("clientNodeValuesDispatchRevision")
pub fn client_node_values_dispatch_revision(
  dispatch : @publication_host.ClientLocalNodeValuesObservedStartStep,
) -> Int64 {
  dispatch.revision()
}

///|
#export_name("clientRecordNodeValuesDebugBoundary")
pub fn client_record_node_values_debug_boundary(
  claim : ClientNodeValuesPhysicalClaim,
  boundary : @publication_host.ClientCombinedDebugTaskBoundary,
) -> Bool {
  guard claim.sample_start is Some(_) &&
    claim.step.accept_debug_boundary(claim.debug_boundary, boundary) else {
    return false
  }
  claim.debug_boundary = Some(boundary)
  true
}

///|
#export_name("clientNodeValuesPhysicalSampleRevision")
pub fn client_node_values_physical_sample_revision(
  claim : ClientNodeValuesPhysicalClaim,
) -> Int32 {
  match claim.sample_start {
    Some(sample) =>
      @publication_host.decode_client_relation_sample_start(sample.body)
      .map(start => start.start_revision)
      .unwrap_or(0)
    None => 0
  }
}

///|
/// Retain the selected physical successor and the receipt for that exact Run.
#export_name("clientPrepareNodeValuesPhysicalClaim")
pub fn client_prepare_node_values_physical_claim(
  pending : @publication_host.ClientLocalNodeValuesPendingStart,
  requested : @publication_host.ClientRequestIdentity,
  dispatch : @publication_host.ClientLocalNodeValuesObservedStartStep,
  reference_wire : String,
  token : String,
  anchor_identity : String,
  publication : @publication_host.ClientLocalNodeValuesPublicationBinding,
  physical_read : ClientNodeSubmissionPhysicalRead,
  fund_submission : ClientNodeJournalDecodeFunding,
  fund_decode : ClientNodeJournalDecodeFunding,
  fund_encode : (Int32, Int32, Int32) -> Bool,
  current : () -> Bool,
  debug_entry : @publication_host.ClientCombinedDebugAcceptedEntry?,
  sample_profile : @client_local_host.ClientCheckedRelationSampleProfile?,
) -> Result[
  ClientNodeValuesPhysicalClaim,
  @publication_host.ClientLocalNodeValuesStartIssue[Int32],
] {
  let (original, _, _) = @publication_host.client_local_node_values_pending_start_originals(
    pending,
  )
  guard @publication_host.admit_client_submission_reference_record(
      reference_wire,
    )
    is Ok(reference) &&
    @publication_host.client_submission_reference_record_wire(original) ==
    @publication_host.client_submission_reference_record_wire(reference) else {
    return Err(@publication_host.ChangedOriginal)
  }
  let owner : @publication_host.ClientLocalExecutionOwnerOriginal = {
    token,
    anchor_identity,
  }
  prepare_node_values_start_step(
    pending,
    requested,
    true,
    publication,
    Some(dispatch),
    physical_read,
    fund_submission,
    fund_decode,
    fund_encode,
    current,
    debug_entry~,
  ).bind(step => {
    let sample_start = match sample_profile {
      None => None
      Some(profile) => {
        let (admission, resolved, _, compiled, _) = @client_local_host.installed_relation_sample_profile_start_original(
          profile,
        )
        guard debug_entry is Some(_) &&
          @publication_host.client_local_node_values_sample_start(
            step, compiled, admission, resolved, fund_encode,
          )
          is Some(sample) &&
          current() else {
          return Err(@publication_host.ChangedOriginal)
        }
        Some(sample)
      }
    }
    guard debug_entry is None || sample_start is Some(_) else {
      return Err(@publication_host.ChangedOriginal)
    }
    @publication_host.prepare_client_local_node_values_execution_owner_receipt(
      step, owner,
    )
    .map(receipt => { step, receipt, sample_start, debug_boundary: None, })
    .map_err(_ => @publication_host.ChangedOriginal)
  })
}

///|
#export_name("clientVisitNodeValuesPhysicalClaimStorage")
pub fn client_visit_node_values_physical_claim_storage(
  claim : ClientNodeValuesPhysicalClaim,
  guard_row : (String, String, Double, Double, Bytes) -> Bool,
  mutation : (String, String, Bool, Double, Double, Bytes) -> Bool,
) -> Bool {
  let (key, body) = @publication_host.client_local_node_values_execution_owner_row(
    claim.receipt,
  )
  visit_node_values_start_step_storage(claim.step, guard_row, mutation) &&
  client_visit_node_submission_mutation(
    key.namespace_name,
    key.key,
    None,
    body,
    mutation,
  ) &&
  (match claim.sample_start {
    None => true
    Some(sample) =>
      client_visit_node_submission_mutation(
        sample.target.namespace_name,
        sample.target.key,
        None,
        sample.body,
        mutation,
      )
  })
}

///|
/// A Read can establish exact durable receipt data, without acknowledging
/// that the physical write reply ever reached the original Host caller.
#export_name("clientObserveNodeValuesPhysicalClaim")
pub fn client_observe_node_values_physical_claim(
  claim : ClientNodeValuesPhysicalClaim,
  reference_wire : String,
  physical_read : ClientNodeSubmissionPhysicalRead,
  fund_submission : ClientNodeJournalDecodeFunding,
  current : () -> Bool,
) -> Result[Unit, Int32] {
  observe_node_values_start_step(
    claim.step,
    reference_wire,
    physical_read,
    fund_submission,
    current,
  ).bind(_ => {
    let (key, body) = @publication_host.client_local_node_values_execution_owner_row(
      claim.receipt,
    )
    match
      client_node_submission_read_point(
        physical_read,
        key.namespace_name,
        key.key,
        body.length().to_int64(),
      ) {
      Ok(Some(row)) if row.key == key.key &&
        row.revision == 0L &&
        row.body == body &&
        current() => Ok(())
      Err(issue) => Err(issue)
      _ => Err(2)
    }
  })
}

///|
pub(all) struct ClientNodeValuesPreworkStopFacts {
  aborted : Bool
  source_or_compute_entered : Bool
  compute_attempted : Bool
  setup_returned : Bool
  source_returned : Bool
  cleanup_returned : Bool
  execution_bound : Bool
}

///|
/// This tests the live entry's returned custody. The saved Run and the
/// settled owner validator check the claim, cancellation head and revision.
#export_name("clientNodeValuesPreworkCleanupReady")
pub fn client_node_values_prework_cleanup_ready(
  facts : ClientNodeValuesPreworkStopFacts,
  publication_committed : Bool,
) -> Bool {
  facts.aborted &&
  !facts.source_or_compute_entered &&
  !facts.compute_attempted &&
  facts.setup_returned &&
  facts.source_returned &&
  facts.cleanup_returned &&
  !facts.execution_bound &&
  !publication_committed
}

///|
#export_name("clientRecordNodeRunPreDispatchRefusal")
pub fn client_record_node_run_pre_dispatch_refusal(
  journal : @node_journal.Journal,
  reserved : @publication_host.ClientLocalNodeValuesObservedStartStep,
  namespace_id : String,
  authority_scope_cid : String,
  definition_cid : String,
  policy : @publication_host.ClientLocalNodeValuesInstalledPolicy,
  at : String,
  current : () -> Bool,
  fund_body : (Int64) -> Bool,
  fund_submission : ClientNodeJournalDecodeFunding,
  fund_run : ClientNodeJournalDecodeFunding,
  fund_retained : (Int64) -> Bool,
  fund_nested : (Int32, Int32, Int32) -> Bool,
) -> Result[Unit, @node_journal.HostError] {
  record_node_run_pre_dispatch_refusal(
    journal,
    namespace_id,
    authority_scope_cid,
    definition_cid,
    policy,
    current,
    fund_body,
    fund_submission,
    fund_run,
    fund_retained,
    fund_nested,
    saved => {
      @publication_host.prepare_client_run_pre_dispatch_refusal(
        reserved,
        saved,
        at,
        (retained, working) => fund_retained(retained + working),
      )
    },
  )
}

///|
#export_name("clientRecordNodeEffectDispatchBarrierRefusal")
pub fn client_record_node_effect_dispatch_barrier_refusal(
  journal : @node_journal.Journal,
  pending : @publication_host.ClientLocalNodeValuesPendingStart,
  namespace_id : String,
  authority_scope_cid : String,
  definition_cid : String,
  policy : @publication_host.ClientLocalNodeValuesInstalledPolicy,
  at : String,
  current : () -> Bool,
  fund_body : (Int64) -> Bool,
  fund_submission : ClientNodeJournalDecodeFunding,
  fund_run : ClientNodeJournalDecodeFunding,
  fund_retained : (Int64) -> Bool,
  fund_nested : (Int32, Int32, Int32) -> Bool,
) -> Result[Unit, @node_journal.HostError] {
  record_node_run_pre_dispatch_refusal(
    journal,
    namespace_id,
    authority_scope_cid,
    definition_cid,
    policy,
    current,
    fund_body,
    fund_submission,
    fund_run,
    fund_retained,
    fund_nested,
    saved => {
      @publication_host.prepare_client_effect_dispatch_barrier_refusal(
        pending,
        saved,
        at,
        (retained, working) => fund_retained(retained + working),
      )
    },
  )
}

///|
fn record_node_run_pre_dispatch_refusal(
  journal : @node_journal.Journal,
  namespace_id : String,
  authority_scope_cid : String,
  definition_cid : String,
  policy : @publication_host.ClientLocalNodeValuesInstalledPolicy,
  current : () -> Bool,
  fund_body : (Int64) -> Bool,
  fund_submission : ClientNodeJournalDecodeFunding,
  fund_run : ClientNodeJournalDecodeFunding,
  fund_retained : (Int64) -> Bool,
  fund_nested : (Int32, Int32, Int32) -> Bool,
  prepare : (@publication_host.ClientLocalSavedRunOriginal) -> Result[
    @publication_host.ClientJournalPhysicalWritePlan?,
    @publication_host.ClientSavedRunStateUpdateIssue,
  ],
) -> Result[Unit, @node_journal.HostError] {
  let unavailable = node_publication_coded_error(
    "ClientRunFailureObservationDenied",
  )
  let outcome = journal.commit_run_write(
    rows => {
      let reader = rows.record_reader()
      let read = client_bind_node_publication_read(reader, fund_body, None)
      let (saved, _, _, _) = match
        client_read_journal_saved_run_original(
          namespace_id,
          authority_scope_cid,
          definition_cid,
          policy,
          read,
          fund_submission,
          fund_run,
          fund_retained,
          fund_nested,
          current,
          None,
        ) {
        Ok(value) => value
        Err(issue) => {
          @node_journal.abort_write(client_node_saved_run_read_error(issue))
          return None
        }
      }
      let (_, record) = saved.run()
      let (owner, _) = @publication_host.client_local_node_values_execution_owner_point(
        record.request,
      )
      guard reader.matches(owner.namespace_name, owner.key, None) &&
        prepare(saved) is Ok(change) else {
        @node_journal.abort_write(unavailable)
        return None
      }
      change
    },
    () => if !current() { @node_journal.abort_write(unavailable) },
  )
  match outcome {
    Committed(_) => Ok(())
    OutcomeUnknown(_, _) =>
      Err(node_publication_coded_error("ClientRunFailureObservationUnknown"))
    Unavailable(cause) | Conflict(cause) | DefinitelyNotCommitted(cause) =>
      Err(cause)
  }
}
