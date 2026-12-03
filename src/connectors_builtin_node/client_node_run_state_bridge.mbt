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
  fund_decode : ClientNodeJournalDecodeFunding?,
  fund_encode : ((Int32, Int32, Int32) -> Bool)?,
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
        fund_run=fund_decode.map(fund => {
          stage => client_fund_node_run_journal_decode(stage, fund)
        }),
        fund_encode=fund_encode.map(fund => {
          (bytes, nodes, depth) => {
            if fund(bytes, nodes, depth) {
              Ok(())
            } else {
              Err(@publication_host.CapacityExceeded)
            }
          }
        }),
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
/// Reuse the authenticated state from the same saved Journal observation.
#export_name("clientRestoreJournalSavedRunState")
pub fn client_restore_journal_saved_run_state(
  saved : @publication_host.ClientLocalSavedRunOriginal,
) -> Result[String?, Int32] {
  let restored : Result[
    @publication_host.ClientSavedRunState?,
    @publication_host.ClientSavedRunStateRestoreIssue[Unit],
  ] = saved.restore_state()
  match restored {
    Ok(Some(state)) if state.original is Some(original) &&
      original.is_unpublished_terminal() => Ok(Some(state.state_wire))
    Ok(_) => Ok(None)
    Err(@publication_host.SavedModelProofRequired) => Err(4)
    Err(_) => Err(2)
  }
}

///|
/// The original Publisher confirmed absence in this observation. The Run's
/// cancellation head and the actual execution owner determine unpublished
/// outcomes through the existing portable state issuer.
#export_name("clientObserveNodeUnpublishedRunState")
pub fn client_observe_node_unpublished_run_state(
  saved : @publication_host.ClientLocalSavedRunOriginal,
  at : String,
  live : Bool,
  settled : Bool,
  failed : Bool,
) -> Result[String, Int32] {
  let (_, record) = saved.run()
  guard @publication.run_definition_run_id(record.definition) is Ok(run_id) else {
    return Err(2)
  }
  let cancelled = record.cancellation_requested()
  let outcome = if settled && cancelled {
    Some(@publication.RunOutcomeStatus::Cancelled)
  } else if settled && failed {
    Some(@publication.RunOutcomeStatus::Failed)
  } else {
    None
  }
  @publication.issue_effect_free_unpublished_run_state_wire(
    run_id,
    at,
    [],
    record.dispatch_reserved,
    false,
    65536,
    8192,
    64,
    cancelled_before_start=cancelled && !record.physical_start_claimed,
    observed_terminal_outcome=outcome,
    execution_unknown=record.physical_start_claimed && !live && outcome is None,
  ).map_err(_ => 2)
}

///|
#export_name("clientVisitNodeRunStateStorageUpdate")
pub fn client_visit_node_run_state_storage_update(
  update : @publication_host.ClientRunStateStorageUpdate,
  guard_row : (String, String, Double, Double, Bytes) -> Bool,
  mutation : (String, String, Bool, Double, Double, Bytes) -> Bool,
) -> Bool {
  client_visit_node_journal_write_plan(
    @publication_host.client_run_state_storage_update_plan(update),
    guard_row,
    mutation,
  )
}

///|
fn client_visit_node_journal_write_plan(
  plan : @publication_host.ClientJournalPhysicalWritePlan,
  guard_row : (String, String, Double, Double, Bytes) -> Bool,
  mutation : (String, String, Bool, Double, Double, Bytes) -> Bool,
) -> Bool {
  plan.guards.all(exact => client_visit_node_journal_exact_row(exact, guard_row)) &&
  !plan.mutations.is_empty() &&
  plan.mutations.all(write => {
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

///|
#export_name("clientObserveNodeValuesRunAvailability")
pub fn client_observe_node_values_run_availability(
  saved : @publication_host.ClientLocalSavedRunOriginal,
  owner : @publication.PublicationCommitPreparation,
  view : @publication.PublicationCommitReadView,
  at : String,
  max_results : Int32,
  read : ClientNodeSubmissionPhysicalRead,
  fund_policy : (FixedArray[Double]) -> Bool,
  trusted_clock : (String) -> Bool,
  generation_current : (String, String, FixedArray[Double]) -> Bool,
  current : () -> Bool,
) -> Result[
  (String, @publication.PublicationContract),
  @client_local_run.LocalSDKReadPayloadCodecIssue[Int32],
] {
  guard current() else { return Err(@client_local_run.Observation(1)) }
  let observed = @client_local_run.observe_local_node_values_run_availability(
    saved,
    owner,
    view,
    at,
    max_results,
    (namespace_name, key, extent) => {
      client_node_submission_read_point(
        read,
        namespace_name,
        key,
        extent.to_int64(),
      )
    },
    stage => {
      match @publication_host.client_task_policy_construction_capacity(stage) {
        Some((retained, working)) => {
          let retained = @publication_host.client_journal_physical_split_word64(
            retained.reinterpret_as_uint64(),
          )
          let working = @publication_host.client_journal_physical_split_word64(
            working.reinterpret_as_uint64(),
          )
          fund_policy([
            retained.low.to_double(),
            retained.high.to_double(),
            working.low.to_double(),
            working.high.to_double(),
          ])
        }
        None => false
      }
    },
    trusted_clock,
    (directory_name, directory, name, file) => {
      let directory_device = @publication_host.client_journal_physical_split_word64(
        directory.device,
      )
      let directory_inode = @publication_host.client_journal_physical_split_word64(
        directory.inode,
      )
      let file_device = @publication_host.client_journal_physical_split_word64(
        file.device,
      )
      let file_inode = @publication_host.client_journal_physical_split_word64(
        file.inode,
      )
      let size = @publication_host.client_journal_physical_split_word64(
        file.size.reinterpret_as_uint64(),
      )
      generation_current(directory_name, name, [
        directory_device.low.to_double(),
        directory_device.high.to_double(),
        directory_inode.low.to_double(),
        directory_inode.high.to_double(),
        file_device.low.to_double(),
        file_device.high.to_double(),
        file_inode.low.to_double(),
        file_inode.high.to_double(),
        size.low.to_double(),
        size.high.to_double(),
      ])
    },
  )
  if !current() {
    return Err(@client_local_run.Observation(1))
  }
  observed
}
