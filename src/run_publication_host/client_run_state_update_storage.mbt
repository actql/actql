///|
/// A state candidate tied to the exact original Run and submitted row.
struct ClientRunStateStorageUpdate {
  update : ClientSavedRunStateUpdate
  run : ClientJournalPhysicalRow
  run_revision : Int64
  owner : ClientJournalPhysicalExactRow?
}

///|
/// Revalidate the two originals after an external observation before
/// constructing a state candidate. Forward progress calls for a new
/// observation; missing or changed bytes at one revision fail custody.
pub fn prepare_client_run_state_storage_update(
  before : ClientSavedSubmissionSnapshot,
  current : ClientSavedSubmissionSnapshot,
  definition : @publication.PublicationContract,
  manifest : @publication.PublicationContract?,
  state_wire : String,
  fund : (Int64, Int64) -> Bool,
  settle~ : ((ClientSavedSubmissionSnapshot) -> Result[
    ClientLocalNodeValuesSettledOwner,
    ClientSavedRunStateUpdateIssue,
  ])? = None,
  project_control~ : Bool = false,
  confirm_unclaimed_start~ : Bool = false,
  observe_current_time~ : Bool = false,
) -> Result[ClientRunStateStorageUpdate?, ClientSavedRunStateUpdateIssue] {
  match current_client_run_state_storage_original(before, current) {
    Err(issue) => return Err(issue)
    Ok(false) => return Ok(None)
    Ok(true) => ()
  }
  guard current.run is Some(run) && current.inspection is Some(original) else {
    return Err(OriginalUnavailable)
  }
  if settle is Some(observe_stop) {
    return observe_stop(current).bind(stopped => {
      prepare_client_run_state_storage_stop(
        current, stopped, manifest, state_wire, fund,
      ).map(update => Some(update))
    })
  }
  guard client_saved_status_update_construction_capacity(current, state_wire)
    is Some((retained, working)) &&
    fund(retained, working) else {
    return Err(Encoding(CapacityExceeded))
  }
  let retained_control = if project_control || manifest is Some(_) {
    match client_run_state_storage_retained_control(current) {
      Ok(control) => control
      Err(issue) => return Err(issue)
    }
  } else {
    None
  }
  let control : @publication.RunControlFacts? = if project_control ||
    retained_control is Some(_) {
    guard run.revision <= 2147483647L else { return Err(RevisionExhausted) }
    let confirmed = match retained_control {
      Some((revision, stopped)) if revision <= run.revision => stopped
      None => false
      Some(_) => return Err(OriginalUnavailable)
    }
    Some({
      revision: run.revision.to_int(),
      cancellation_requested: original.cancellation_head is Some(_),
      physically_unstarted: current.physically_unstarted ||
      (
        confirm_unclaimed_start &&
        manifest is None &&
        current.physical_start_unclaimed
      ),
      pre_dispatch_failure_confirmed: false,
      physical_close_confirmed: confirmed,
    })
  } else {
    None
  }
  prepare_client_run_state_update_body(
    current,
    original.request,
    definition,
    manifest,
    state_wire,
    fund_submitted_row=Some(fund_saved_run_state_row(current, fund)),
    observe_current_time~,
    control~,
  ).map(update => {
    Some({ update, run, run_revision: run.revision, owner: None, })
  })
}

///|
fn current_client_run_state_storage_original(
  before : ClientSavedSubmissionSnapshot,
  current : ClientSavedSubmissionSnapshot,
) -> Result[Bool, ClientSavedRunStateUpdateIssue] {
  guard before.run is Some(prior_run) &&
    before.inspection is Some(_) &&
    current.run is Some(run) &&
    current.inspection is Some(_) &&
    prior_run.key == run.key &&
    before.submission.key == current.submission.key &&
    prior_run.revision <= run.revision &&
    before.submission.revision <= current.submission.revision else {
    return Err(OriginalUnavailable)
  }
  if (prior_run.revision == run.revision && prior_run.body != run.body) ||
    (
      before.submission.revision == current.submission.revision &&
      before.submission.body != current.submission.body
    ) {
    return Err(OriginalUnavailable)
  }
  Ok(
    prior_run.revision == run.revision &&
    before.submission.revision == current.submission.revision,
  )
}

///|
fn client_run_state_storage_retained_control(
  current : ClientSavedSubmissionSnapshot,
) -> Result[(Int64, Bool)?, ClientSavedRunStateUpdateIssue] {
  guard current.state_original is Some(retained) else { return Ok(None) }
  guard retained.resolve() is Ok(state) &&
    @publication.run_definition_run_id(retained.definition) is Ok(run_id) else {
    return Err(OriginalUnavailable)
  }
  @publication.prepare_run_state_observation(
    state.state_wire(),
    run_id,
    0L,
    65536,
    8192,
    64,
  )
  .map(observation => observation.control_revision_and_stop())
  .map_err(issue => Observation(issue))
}

///|
/// A first confirmed stop uses the same canonical state encoder, together
/// with the exact unchanged Run bytes and its next physical control revision.
pub fn prepare_client_run_state_storage_stop(
  current : ClientSavedSubmissionSnapshot,
  stopped : ClientLocalNodeValuesSettledOwner,
  manifest : @publication.PublicationContract?,
  state_wire : String,
  fund : (Int64, Int64) -> Bool,
) -> Result[ClientRunStateStorageUpdate, ClientSavedRunStateUpdateIssue] {
  guard current.run is Some(run) &&
    run.key == stopped.run.key &&
    run.revision == stopped.run.revision &&
    run.body == stopped.run.body &&
    current.submission.key == stopped.submission.key &&
    current.submission.revision == stopped.submission.revision &&
    current.submission.body == stopped.submission.body &&
    current.inspection is Some(original) &&
    run.revision <= 2147483647L else {
    return Err(OriginalUnavailable)
  }
  guard client_saved_status_update_construction_capacity(current, state_wire)
    is Some((retained, working)) &&
    fund(retained, working) else {
    return Err(Encoding(CapacityExceeded))
  }
  if stopped.advance && run.revision == 2147483647L {
    return Err(RevisionExhausted)
  }
  let revision = if stopped.advance { run.revision + 1L } else { run.revision }
  let control : @publication.RunControlFacts = {
    revision: revision.to_int(),
    cancellation_requested: original.cancellation_head is Some(_),
    physically_unstarted: false,
    pre_dispatch_failure_confirmed: false,
    physical_close_confirmed: true,
  }
  prepare_client_run_state_update_body(
    current,
    original.request,
    original.definition,
    manifest,
    state_wire,
    fund_submitted_row=Some(fund_saved_run_state_row(current, fund)),
    control=Some(control),
  ).bind(update => {
    if stopped.advance && update.revision == update.prior_revision {
      return Err(OriginalUnavailable)
    }
    Ok({ update, run, run_revision: revision, owner: stopped.owner, })
  })
}

///|
/// A regular state observation guards the Run. A first confirmed local
/// stop advances the Run and state together and leaves the owner immutable.
pub fn client_run_state_storage_update_plan(
  value : ClientRunStateStorageUpdate,
) -> ClientJournalPhysicalWritePlan {
  let update = value.update
  let run : ClientJournalPhysicalExactRow = {
    namespace_name: "client_runs",
    row: value.run,
  }
  let submitted : ClientJournalPhysicalExactRow = {
    namespace_name: "client_submitted_intents",
    row: {
      key: update.key,
      revision: update.prior_revision,
      body: update.prior_body,
    },
  }
  let guards : FixedArray[ClientJournalPhysicalExactRow] = match value.owner {
    Some(owner) => [run, submitted, owner]
    None => [run, submitted]
  }
  let advance_run : ClientJournalPhysicalMutation? = if value.run_revision >
    value.run.revision {
    Some({
      target: { namespace_name: run.namespace_name, key: run.row.key, },
      expected_revision: Some(run.row.revision),
      body: run.row.body,
    })
  } else {
    None
  }
  let advance_state : ClientJournalPhysicalMutation? = if update.revision !=
    update.prior_revision {
    Some({
      target: {
        namespace_name: submitted.namespace_name,
        key: submitted.row.key,
      },
      expected_revision: Some(submitted.row.revision),
      body: update.body,
    })
  } else {
    None
  }
  let mutations : FixedArray[ClientJournalPhysicalMutation] = match
    (advance_run, advance_state) {
    (Some(run), Some(state)) => [run, state]
    (Some(change), None) | (None, Some(change)) => [change]
    (None, None) => []
  }
  { guards, mutations, exact_replacement: None, }
}

///|
/// Resolve after a successful loan return using the exact same Run and
/// submitted successor. A host can use this for a fresh Read after Unknown.
pub fn confirm_client_run_state_storage_update(
  value : ClientRunStateStorageUpdate,
  read_current : () -> ClientSavedSubmissionSnapshot,
  confirm_owner~ : ((ClientJournalPhysicalExactRow) -> Bool)? = None,
) -> Result[String, ClientSavedRunStateUpdateIssue] {
  let current = read_current()
  guard current.run is Some(run) &&
    run.key == value.run.key &&
    run.revision == value.run_revision &&
    run.body == value.run.body else {
    return Err(OriginalUnavailable)
  }
  if value.owner is Some(owner) {
    guard confirm_owner is Some(confirm) && confirm(owner) else {
      return Err(OriginalUnavailable)
    }
  }
  confirm_client_saved_run_state_update(value.update, current)
}

///|
/// The existing wire is already current under the exact retained Read.
pub fn client_run_state_storage_update_retained_wire(
  value : ClientRunStateStorageUpdate,
) -> String? {
  if value.update.revision == value.update.prior_revision {
    Some(client_saved_run_state_update_candidate_wire(value.update))
  } else {
    None
  }
}

///|
/// Close an exact dispatch reservation that stopped before any physical claim.
pub fn prepare_client_run_pre_dispatch_refusal(
  reserved : ClientLocalNodeValuesObservedStartStep,
  saved : ClientLocalSavedRunOriginal,
  at : String,
  fund : (Int64, Int64) -> Bool,
) -> Result[ClientJournalPhysicalWritePlan?, ClientSavedRunStateUpdateIssue] {
  guard !reserved.selected.physical else { return Err(OriginalUnavailable) }
  prepare_client_unstarted_run_failure(
    reserved.selected.pending,
    reserved.row,
    reserved.submission,
    true,
    saved,
    at,
    fund,
  )
}

///|
/// The barrier stopped the exact admitted Effect before any reservation.
pub fn prepare_client_effect_dispatch_barrier_refusal(
  pending : ClientLocalNodeValuesPendingStart,
  saved : ClientLocalSavedRunOriginal,
  at : String,
  fund : (Int64, Int64) -> Bool,
) -> Result[ClientJournalPhysicalWritePlan?, ClientSavedRunStateUpdateIssue] {
  guard pending.companion is Effect(_) else { return Err(OriginalUnavailable) }
  prepare_client_unstarted_run_failure(
    pending,
    pending.run,
    pending.submission,
    false,
    saved,
    at,
    fund,
  )
}

///|
fn prepare_client_unstarted_run_failure(
  pending : ClientLocalNodeValuesPendingStart,
  before : ClientJournalPhysicalRow,
  submitted : ClientJournalPhysicalRow,
  reserved : Bool,
  saved : ClientLocalSavedRunOriginal,
  at : String,
  fund : (Int64, Int64) -> Bool,
) -> Result[ClientJournalPhysicalWritePlan?, ClientSavedRunStateUpdateIssue] {
  let (row, run) = saved.run()
  let (snapshot, _, _) = saved.originals()
  guard run.dispatch_reserved == reserved &&
    !run.physical_start_claimed &&
    run.checkpoint is None &&
    row.key == before.key &&
    snapshot.submission.key == submitted.key &&
    client_submission_reference_record_wire(snapshot.record.reference) ==
    client_submission_reference_record_wire(pending.reference) &&
    client_submitted_intent_wire(snapshot.record.intent) ==
    client_submitted_intent_wire(pending.intent) &&
    before.revision < 2147483647L &&
    client_request_identity_relation(run.request, pending.request) ==
    SameRequest &&
    @publication.publication_contract_identity(run.definition) ==
    @publication.publication_contract_identity(pending.definition) else {
    return Err(OriginalUnavailable)
  }
  // A committed cancellation already owns the outcome of this unstarted Run.
  if !reserved && run.cancellation_requested() {
    return Ok(None)
  }
  guard !run.cancellation_requested() && row.body == before.body else {
    return Err(OriginalUnavailable)
  }
  let revision = before.revision + 1L
  let repeat = row.revision == revision
  // Dispatch can be reserved against Preparing before the outer Ready
  // write. Status can subsequently record Running. The saved reader
  // authenticated the same Ready admission and Run. This write guards the
  // currently observed row, including its exact mutable state bytes.
  guard (row.revision == before.revision || repeat) &&
    (
      snapshot.submission.revision > submitted.revision ||
      (
        !repeat &&
        snapshot.submission.revision == submitted.revision &&
        snapshot.submission.body == submitted.body
      )
    ) else {
    return Err(OriginalUnavailable)
  }
  guard client_saved_run_state_update_construction_capacity()
    is Some((retained, working)) &&
    fund(retained, working) else {
    return Err(Encoding(CapacityExceeded))
  }
  guard @publication.run_definition_run_id(run.definition) is Ok(run_id) else {
    return Err(OriginalUnavailable)
  }
  let wire = match pending.companion {
    Compiled(compiled) =>
      issue_client_computation_pre_dispatch_failure(
        run_id,
        at,
        client_compiled_run_result_names(compiled),
      )
    Effect(materials) if !reserved =>
      @publication.issue_confirmed_dispatch_barrier_failure_run_state_wire(
        run_id,
        at,
        client_effect_compilation_result_names(materials.compilation),
        65536,
        8192,
        64,
      )
    Effect(materials) if !client_effect_run_start_current(
        materials.allowed,
        run.definition,
        at,
      ) =>
      @publication.issue_pre_checkpoint_unpublished_run_state_wire(
        run_id,
        at,
        client_effect_compilation_result_names(materials.compilation),
        true,
        true,
        65536,
        8192,
        64,
        effect_authorization_expired=true,
      )
    _ => return Err(OriginalUnavailable)
  }
  guard wire is Ok(wire) else { return Err(OriginalUnavailable) }
  prepare_client_unstarted_run_failure_state(
    snapshot,
    row,
    run.request,
    run.definition,
    wire,
    revision,
    repeat,
    fund,
  )
}

///|
/// The adopted Source owner has already verified the retained decision and
/// checked the exact reservation in its existing Journal Write.
pub fn prepare_client_adopted_source_pre_dispatch_refusal(
  snapshot : ClientSavedSubmissionSnapshot,
  prepared : PreparedClientProgram,
  at : String,
  fund : (Int64, Int64) -> Bool,
) -> Result[ClientJournalPhysicalWritePlan?, ClientSavedRunStateUpdateIssue] {
  guard client_saved_submission_run_identity(snapshot)
    is Some((request, definition)) &&
    snapshot.run is Some(row) &&
    !snapshot.cancellation_requested() &&
    snapshot.inspection is Some(original) &&
    original.checkpoint is None &&
    snapshot.record.run_state_observation == Some((0L, None)) &&
    snapshot.record.run_state_original is None &&
    prepare_client_request_identity(
      prepared,
      client_request_authority_scope_cid(request),
      client_request_caller_id(request),
      client_request_input_cid(request),
    )
    is Ok(checked) &&
    client_request_identity_relation(request, checked) is SameRequest else {
    return Err(OriginalUnavailable)
  }
  guard row.revision < 2147483647L else { return Err(RevisionExhausted) }
  guard client_saved_run_state_update_construction_capacity()
    is Some((retained, working)) &&
    fund(retained, working) else {
    return Err(Encoding(CapacityExceeded))
  }
  let names : Array[String] = []
  for index in 0..<prepared_client_result_count(prepared) {
    guard prepared_client_result_name(prepared, index) is Some(name) else {
      return Err(OriginalUnavailable)
    }
    names.push(name)
  }
  guard @publication.run_definition_run_id(definition) is Ok(run_id) &&
    issue_client_computation_pre_dispatch_failure(run_id, at, names) is Ok(wire) else {
    return Err(OriginalUnavailable)
  }
  prepare_client_unstarted_run_failure_state(
    snapshot,
    row,
    request,
    definition,
    wire,
    row.revision + 1L,
    false,
    fund,
  )
}

///|
fn issue_client_computation_pre_dispatch_failure(
  run_id : String,
  at : String,
  names : Array[String],
) -> Result[String, @publication.RunStateIssue] {
  @publication.issue_effect_free_unpublished_run_state_wire(
    run_id, at, names, true, true, 65536, 8192, 64,
  )
}

///|
fn prepare_client_unstarted_run_failure_state(
  snapshot : ClientSavedSubmissionSnapshot,
  row : ClientJournalPhysicalRow,
  request : ClientRequestIdentity,
  definition : @publication.PublicationContract,
  wire : String,
  revision : Int64,
  repeat : Bool,
  fund : (Int64, Int64) -> Bool,
) -> Result[ClientJournalPhysicalWritePlan?, ClientSavedRunStateUpdateIssue] {
  let control : @publication.RunControlFacts = {
    revision: revision.to_int(),
    cancellation_requested: false,
    physically_unstarted: true,
    pre_dispatch_failure_confirmed: true,
    physical_close_confirmed: false,
  }
  prepare_client_run_state_update_body(
    snapshot,
    request,
    definition,
    None,
    wire,
    fund_submitted_row=Some(fund_saved_run_state_row(snapshot, fund)),
    control=Some(control),
  ).bind(update => {
    let already_saved = update.revision == update.prior_revision
    if repeat != already_saved {
      Err(OriginalUnavailable)
    } else if repeat {
      Ok(None)
    } else {
      Ok(
        Some(
          client_run_state_storage_update_plan({
            update,
            run: row,
            run_revision: revision,
            owner: None,
          }),
        ),
      )
    }
  })
}
