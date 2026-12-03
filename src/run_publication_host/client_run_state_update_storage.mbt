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
) -> Result[ClientRunStateStorageUpdate?, ClientSavedRunStateUpdateIssue] {
  prepare_client_run_state_storage_observation(
    before,
    current,
    definition,
    manifest,
    () => Ok(state_wire),
    fund,
    settle,
    project_control,
  )
}

///|
fn prepare_client_run_state_storage_observation(
  before : ClientSavedSubmissionSnapshot,
  current : ClientSavedSubmissionSnapshot,
  definition : @publication.PublicationContract,
  manifest : @publication.PublicationContract?,
  observation_wire : () -> Result[String, ClientSavedRunStateUpdateIssue],
  fund : (Int64, Int64) -> Bool,
  settle : ((ClientSavedSubmissionSnapshot) -> Result[
    ClientLocalNodeValuesSettledOwner,
    ClientSavedRunStateUpdateIssue,
  ])?,
  project_control : Bool,
) -> Result[ClientRunStateStorageUpdate?, ClientSavedRunStateUpdateIssue] {
  guard before.run is Some(prior_run) &&
    before.inspection is Some(_) &&
    current.run is Some(run) &&
    current.inspection is Some(original) &&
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
  if prior_run.revision < run.revision ||
    before.submission.revision < current.submission.revision {
    return Ok(None)
  }
  if settle is Some(observe_stop) {
    return observe_stop(current).bind(stopped => {
      observation_wire().bind(state_wire => {
        prepare_client_run_state_storage_stop(
          current, stopped, manifest, state_wire, fund,
        ).map(update => Some(update))
      })
    })
  }
  guard client_saved_run_state_update_construction_capacity()
    is Some((retained, working)) &&
    fund(retained, working) else {
    return Err(Encoding(CapacityExceeded))
  }
  let state_wire = match observation_wire() {
    Err(issue) => return Err(issue)
    Ok(state_wire) => state_wire
  }
  let state_wire = if project_control {
    guard run.revision <= 2147483647L else { return Err(RevisionExhausted) }
    let confirmed = match client_run_state_storage_retained_control(current) {
      Ok(Some((revision, stopped))) if revision <= run.revision => stopped
      Ok(None) => false
      Ok(Some(_)) => return Err(OriginalUnavailable)
      Err(issue) => return Err(issue)
    }
    match
      @publication.run_state_wire_with_control(
        state_wire,
        run.revision.to_int(),
        original.cancellation_head is Some(_),
        false,
        false,
        confirmed,
        65536,
        8192,
        64,
      ) {
      Ok(wire) => wire
      Err(issue) => return Err(Observation(issue))
    }
  } else {
    state_wire
  }
  prepare_client_run_state_update_body(
    current,
    original.request,
    definition,
    manifest,
    state_wire,
    row_construction_funded=true,
  ).map(update => {
    Some({ update, run, run_revision: run.revision, owner: None, })
  })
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
  guard client_saved_run_state_update_construction_capacity()
    is Some((retained, working)) &&
    fund(retained, working) else {
    return Err(Encoding(CapacityExceeded))
  }
  if stopped.advance && run.revision == 2147483647L {
    return Err(RevisionExhausted)
  }
  let revision = if stopped.advance { run.revision + 1L } else { run.revision }
  let wire = match
    @publication.run_state_wire_with_control(
      state_wire,
      revision.to_int(),
      original.cancellation_head is Some(_),
      false,
      false,
      true,
      65536,
      8192,
      64,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Observation(issue))
  }
  prepare_client_run_state_update_body(
    current,
    original.request,
    original.definition,
    manifest,
    wire,
    row_construction_funded=true,
  ).bind(update => {
    if stopped.advance && update.revision == update.prior_revision {
      return Err(OriginalUnavailable)
    }
    Ok({ update, run, run_revision: revision, owner: Some(stopped.owner), })
  })
}

///|
/// A regular state observation guards the Run. A first confirmed local
/// stop advances the Run and state together and leaves the owner immutable.
pub fn client_run_state_storage_update_rows(
  value : ClientRunStateStorageUpdate,
) -> (
  Array[ClientJournalPhysicalExactRow],
  Array[ClientJournalPhysicalMutation],
) {
  let update = value.update
  let guards : Array[ClientJournalPhysicalExactRow] = [
    { namespace_name: "client_runs", row: value.run, },
    {
      namespace_name: "client_submitted_intents",
      row: {
        key: update.key,
        revision: update.prior_revision,
        body: update.prior_body,
      },
    },
  ]
  if value.owner is Some(row) {
    guards.push(row)
  }
  let writes : Array[ClientJournalPhysicalMutation] = []
  if value.run_revision > value.run.revision {
    writes.push({
      target: { namespace_name: "client_runs", key: value.run.key, },
      expected_revision: Some(value.run.revision),
      body: value.run.body,
    })
  }
  if update.revision != update.prior_revision {
    writes.push({
      target: { namespace_name: "client_submitted_intents", key: update.key, },
      expected_revision: Some(update.prior_revision),
      body: update.body,
    })
  }
  (guards, writes)
}

///|
/// Resolve after a successful loan return using the exact same Run and
/// submitted successor. A host can use this for a fresh Read after Unknown.
pub fn confirm_client_run_state_storage_update(
  value : ClientRunStateStorageUpdate,
  read_current : () -> ClientSavedSubmissionSnapshot,
  acknowledged~ : ClientJournalOriginalDataStamp? = None,
  observed~ : ClientJournalOriginalDataStamp? = None,
  confirm_owner~ : ((ClientJournalPhysicalExactRow) -> Bool)? = None,
) -> Result[String, ClientSavedRunStateUpdateIssue] {
  if acknowledged is Some(written) &&
    observed is Some(current) &&
    written.same_original_data(current) {
    return Ok(client_saved_run_state_update_candidate_wire(value.update))
  }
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
