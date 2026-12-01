///|
#export_name("clientPrepareNodeRunStateStorageUpdate")
pub fn client_prepare_node_run_state_storage_update(
  before : @publication_host.ClientSavedSubmissionSnapshot,
  before_mark : @publication_host.ClientJournalOriginalDataStamp,
  current_mark : @publication_host.ClientJournalOriginalDataStamp,
  read_current : () -> @publication_host.ClientSavedSubmissionSnapshot,
  manifest : @publication.PublicationContract?,
  wire : String,
  fund : (Double, Double, Double, Double) -> Bool,
  settled : ClientNodeValuesPhysicalClaim?,
  physical_read : ClientNodeSubmissionPhysicalRead,
) -> Result[
  (@publication_host.ClientRunStateStorageUpdate, String?)?,
  @publication_host.ClientSavedRunStateUpdateIssue,
] {
  let current = if before_mark.same_original_data(current_mark) {
    before
  } else {
    read_current()
  }
  guard @publication_host.client_saved_submission_run_identity(current)
    is Some((_, definition)) else {
    return Err(@publication_host.OriginalUnavailable)
  }
  let lost : @publication_host.ClientSavedRunStateUpdateIssue = OriginalUnavailable
  let settle = settled.map(claim => {
    snapshot => {
      @publication_host.read_client_local_node_values_settled_owner(
        claim.step,
        claim.receipt,
        snapshot,
        (namespace_name, key, extent) => {
          client_node_submission_read_point(
            physical_read, namespace_name, key, extent,
          ).map_err(_ => lost)
        },
        lost,
      )
    }
  })
  @publication_host.prepare_client_run_state_storage_update(
    before,
    current,
    definition,
    manifest,
    wire,
    (retained, working) => {
      let retained = @publication_host.client_journal_physical_split_word64(
        retained.reinterpret_as_uint64(),
      )
      let working = @publication_host.client_journal_physical_split_word64(
        working.reinterpret_as_uint64(),
      )
      fund(
        retained.low.to_double(),
        retained.high.to_double(),
        working.low.to_double(),
        working.high.to_double(),
      )
    },
    settle~,
    project_control=true,
  ).map(candidate => {
    candidate.map(update => {
      (
        update,
        @publication_host.client_run_state_storage_update_retained_wire(update),
      )
    })
  })
}

///|
#export_name("clientVisitNodeRunStateStorageUpdate")
pub fn client_visit_node_run_state_storage_update(
  update : @publication_host.ClientRunStateStorageUpdate,
  guard_row : (String, String, Double, Double, Bytes) -> Bool,
  mutation : (String, String, Bool, Double, Double, Bytes) -> Bool,
) -> Bool {
  let (guards, writes) = @publication_host.client_run_state_storage_update_rows(
    update,
  )
  client_visit_node_submission_exact_rows(guards, guard_row) &&
  !writes.is_empty() &&
  writes.all(write => {
    client_visit_node_submission_mutation(
      write.target.namespace_name,
      write.target.key,
      write.expected_revision,
      write.body,
      mutation,
    )
  })
}

///|
#export_name("clientConfirmNodeRunStateStorageUpdate")
pub fn client_confirm_node_run_state_storage_update(
  update : @publication_host.ClientRunStateStorageUpdate,
  acknowledged : @publication_host.ClientJournalOriginalDataStamp?,
  observed : @publication_host.ClientJournalOriginalDataStamp?,
  read_current : () -> @publication_host.ClientSavedSubmissionSnapshot,
  guard_owner : (String, String, Double, Double, Bytes) -> Bool,
) -> Result[String, @publication_host.ClientSavedRunStateUpdateIssue] {
  @publication_host.confirm_client_run_state_storage_update(
    update,
    read_current,
    acknowledged~,
    observed~,
    confirm_owner=Some(owner => {
      client_visit_node_submission_exact_rows([owner], guard_owner)
    }),
  )
}

///|
#export_name("clientObserveNodePublishedRunState")
pub fn client_observe_node_published_run_state(
  owner : @publication.PublicationCommitPreparation,
  view : @publication.PublicationCommitReadView,
  at : String,
) -> Result[
  (String, @publication.PublicationContract),
  @publication.ObservedPublicationRunStateIssue,
] {
  guard owner.view_contract(view, 2) is Ok(manifest) else {
    return Err(@publication.Commit(@publication.CommitEncoding))
  }
  owner
  .observed_run_state_wire(view, at, 65536, 8192, 64)
  .map(wire => (wire, manifest))
}
