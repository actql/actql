///|
/// A state candidate tied to the exact original Run and submitted row.
struct ClientRunStateStorageUpdate {
  update : ClientSavedRunStateUpdate
  run : ClientJournalPhysicalRow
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
  guard client_saved_run_state_update_construction_capacity()
    is Some((retained, working)) &&
    fund(retained, working) else {
    return Err(Encoding(CapacityExceeded))
  }
  prepare_client_run_state_update_body(
    current,
    original.request,
    definition,
    manifest,
    state_wire,
  ).map(update => Some({ update, run, }))
}

///|
/// The Run is a guard. The state revision belongs to the submitted row.
pub fn client_run_state_storage_update_rows(
  value : ClientRunStateStorageUpdate,
) -> (Array[ClientJournalPhysicalExactRow], ClientJournalPhysicalMutation?) {
  let update = value.update
  (
    [
      { namespace_name: "client_runs", row: value.run, },
      {
        namespace_name: "client_submitted_intents",
        row: {
          key: update.key,
          revision: update.prior_revision,
          body: update.prior_body,
        },
      },
    ],
    if update.revision == update.prior_revision {
      None
    } else {
      Some({
        target: { namespace_name: "client_submitted_intents", key: update.key, },
        expected_revision: Some(update.prior_revision),
        body: update.body,
      })
    },
  )
}

///|
/// Resolve after a successful loan return using the exact same Run and
/// submitted successor. A host can use this for a fresh Read after Unknown.
pub fn confirm_client_run_state_storage_update(
  value : ClientRunStateStorageUpdate,
  read_current : () -> ClientSavedSubmissionSnapshot,
  acknowledged? : ClientJournalOriginalDataStamp? = None,
  observed? : ClientJournalOriginalDataStamp? = None,
) -> Result[String, ClientSavedRunStateUpdateIssue] {
  if acknowledged is Some(written) &&
    observed is Some(current) &&
    written.same_original_data(current) {
    return Ok(client_saved_run_state_update_candidate_wire(value.update))
  }
  let current = read_current()
  guard current.run is Some(run) &&
    run.key == value.run.key &&
    run.revision == value.run.revision &&
    run.body == value.run.body else {
    return Err(OriginalUnavailable)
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
