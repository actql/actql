///|
extern "js" fn NodeStatusServices::claim(
  self : Self,
) -> ClientNodeValuesPhysicalClaim? = "(services) => services.claim()"

///|
extern "js" fn NodeStatusServices::effect_stop(
  self : Self,
) -> ClientNodeEffectResumeAdmissionInput? = "(services) => services.effectStop"

///|
extern "js" fn NodeStatusServices::waiting_stop(
  self : Self,
) -> ((@publication_host.ClientJournalPhysicalRow) -> Bool)? = "(services) => services.waitingStop"

///|
extern "js" fn NodeStatusServices::fund_body(self : Self) -> (Int64) -> Bool = "(services) => services.fundBody"

///|
extern "js" fn NodeStatusServices::fund_decode(
  self : Self,
) -> ClientNodeJournalDecodeFunding = "(services) => services.fundDecode"

///|
extern "js" fn NodeStatusServices::fund_submission(
  self : Self,
) -> ClientNodeJournalDecodeFunding = "(services) => services.fundSubmission"

///|
extern "js" fn NodeStatusServices::fund_encode(
  self : Self,
) -> (Int32, Int32, Int32) -> Bool = "(services) => services.fundEncode"

///|
fn read_node_saved_status_original(
  services : NodeStatusServices,
  rows : @node_journal.ReadRows,
  stamp : @publication_host.ClientJournalOriginalDataStamp?,
  purpose : @publication_host.ClientStatusReadPurpose[
    @publication_host.ClientJournalOriginalDataStamp,
  ],
) -> @publication_host.ClientSavedStatusOriginal {
  let acknowledged = match purpose {
    ReadStatusSuccessor(_, acknowledged) => acknowledged
    ReadStatusOriginal | ReadStatusUpdate => None
  }
  let snapshot = services.read(
    rows, stamp, @node_journal.same_stamp, acknowledged,
  )
  let stopped = match purpose {
    ReadStatusUpdate if services.effect_stop() is Some(input) => {
      let access : ClientNodeEffectJournalAccess = {
        current: () => true,
        fund_body: services.fund_body(),
        fund_run: services.fund_decode(),
        fund_submission: Some(services.fund_submission()),
        fund_nested: services.fund_encode(),
        fund_construction: None,
        with_dispatch_original: None,
      }
      match
        read_node_effect_resume_original(rows.record_reader(), input, access) {
        Ok(original) =>
          match
            @publication_host.prepare_client_resumed_effect_stop(
              original,
              snapshot,
              input.intent_id,
              input.claim,
              input.resume_binding,
            ) {
            Ok(proof) => proof.map(value => Ok(value))
            Err(issue) => Some(Err(issue))
          }
        Err(_) => Some(Err(OriginalUnavailable))
      }
    }
    ReadStatusUpdate =>
      services
      .claim()
      .map(claim => {
        let read = client_bind_node_publication_read(
          rows.record_reader(),
          services.fund_body(),
          None,
        )
        let decode = services.fund_decode()
        let encode = services.fund_encode()
        let lost : @publication_host.ClientSavedRunStateUpdateIssue = OriginalUnavailable
        @publication_host.read_client_local_node_values_settled_owner(
          claim.step,
          claim.receipt,
          snapshot,
          (namespace_name, key, extent) => {
            read.point(namespace_name, key, extent).map_err(_ => lost)
          },
          lost,
          waiting_stop=services.waiting_stop(),
          debug_boundary=claim.debug_boundary,
          fund_run=Some(stage => {
            client_fund_node_run_journal_decode(stage, decode)
          }),
          fund_encode=Some((bytes, nodes, depth) => {
            if encode(bytes, nodes, depth) {
              Ok(())
            } else {
              Err(@publication_host.CapacityExceeded)
            }
          }),
        )
      })
    ReadStatusOriginal | ReadStatusSuccessor(_, _) => None
  }
  let matched_owner = match purpose {
    ReadStatusSuccessor(Some(owner), acknowledged) =>
      if acknowledged is Some(written) &&
        stamp is Some(current) &&
        written.same_original_data(current) {
        false
      } else {
        rows.matches_exact(
          owner.namespace_name,
          owner.row.key,
          owner.row.revision,
          owner.row.body,
        )
      }
    ReadStatusOriginal | ReadStatusUpdate | ReadStatusSuccessor(None, _) =>
      false
  }
  { snapshot, stopped, matched_owner, }
}

///|
/// Reuse the authenticated state from the same saved Journal observation.
#export_name("clientRestoreJournalSavedRunState")
pub fn client_restore_journal_saved_run_state(
  saved : @publication_host.ClientLocalSavedRunOriginal,
) -> Result[String?, Int32] {
  if saved.check_projection() is Err(_) {
    match saved.checkpoint_status(project_control=true) {
      Ok(None) => ()
      Ok(Some(wire)) => return Ok(Some(wire))
      Err(_) => return Err(2)
    }
  }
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
pub(all) struct ClientNodeUnpublishedStopFacts {
  failure_observed : Bool
  unresolved_model_calls : Bool
  unresolved_effects : Bool
  reconciliation_required : Bool
  prework_cancellation : Bool
}

///|
priv struct ClientNodeUnpublishedRunOriginal {
  run_id : String
  cancelled : Bool
  dispatch_reserved : Bool
  physical_start_claimed : Bool
  effect_owner_required : Bool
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
  claim : ClientNodeValuesPhysicalClaim?,
  stop : ClientNodeUnpublishedStopFacts?,
  failure_message : String?,
  running : @publication_host.ClientLocalNodeValuesFirstWrite?,
  publication_refusal : @resources.PublicationByteRefusal?,
) -> Result[String, Int32] {
  let (_, record) = saved.run()
  guard @publication.run_definition_run_id(record.definition) is Ok(run_id) else {
    return Err(2)
  }
  issue_node_unpublished_run_state(
    {
      run_id,
      cancelled: record.cancellation_requested(),
      dispatch_reserved: record.dispatch_reserved,
      physical_start_claimed: record.physical_start_claimed,
      effect_owner_required: saved.support()
      is Some(@publication_host.SavedEffectOwnerRequired),
    },
    at,
    live,
    claim.map(value => () => value.step.captured_result_names(record.definition)),
    stop,
    failure_message,
    running.map(value => () => value.declared_result_names(record.definition)),
    publication_refusal~,
  )
}

///|
/// A retained Source reference can observe this original while its Host
/// has no Source installed. A pre-start Run has no worker to await there.
#export_name("clientNodeWaitSourceUnavailable")
pub fn client_node_wait_source_unavailable(
  saved : @publication_host.ClientLocalSavedRunOriginal,
  policy : @publication_host.ClientLocalNodeValuesInstalledPolicy,
  source_installed : Bool,
  live : Bool,
) -> Bool {
  guard !source_installed &&
    !live &&
    saved.support() is Some(@publication_host.SavedSourceOwnerRequired) else {
    return false
  }
  let (_, run) = saved.run()
  policy.referenced_scope(
    @publication_host.client_request_authority_scope_cid(run.request),
  )
  is @publication_host.RetainedSourceScope &&
  !run.physical_start_claimed &&
  !run.cancellation_requested()
}

///|
fn issue_node_unpublished_run_state(
  original : ClientNodeUnpublishedRunOriginal,
  at : String,
  live : Bool,
  claim_results : (() -> Array[String])?,
  stop : ClientNodeUnpublishedStopFacts?,
  failure_message : String?,
  running_results : (() -> Array[String])?,
  publication_refusal~ : @resources.PublicationByteRefusal? = None,
) -> Result[String, Int32] {
  guard (claim_results is Some(_)) == (stop is Some(_)) else { return Err(2) }
  let {
    run_id,
    cancelled,
    dispatch_reserved,
    physical_start_claimed,
    effect_owner_required,
  } = original
  let publication_failure = publication_refusal.bind(
    @client_local_host.publication_capacity_failure,
  )
  if stop is Some(facts) &&
    facts.prework_cancellation &&
    (
      !cancelled ||
      !physical_start_claimed ||
      facts.failure_observed ||
      facts.unresolved_model_calls ||
      facts.unresolved_effects ||
      facts.reconciliation_required
    ) {
    return Err(2)
  }
  let unresolved = stop
    .map(facts => {
      facts.unresolved_model_calls ||
      facts.unresolved_effects ||
      facts.reconciliation_required
    })
    .unwrap_or(false)
  // Stopping the local worker cannot resolve an entered Model or Effect response.
  let outcome = match stop {
    Some(_) if unresolved => None
    Some(_) if cancelled => Some(@publication.RunOutcomeStatus::Cancelled)
    Some(facts) if facts.failure_observed =>
      Some(@publication.RunOutcomeStatus::Failed)
    _ => None
  }
  let results = match (claim_results, running_results) {
    (Some(value), _) => value()
    (None, Some(value)) if live => value()
    _ => []
  }
  let cancelled_before_start = cancelled && !physical_start_claimed
  let execution_unknown = physical_start_claimed &&
    (unresolved || (!live && outcome is None))
  if effect_owner_required {
    return @publication.issue_pre_checkpoint_unpublished_run_state_wire(
      run_id,
      at,
      results,
      dispatch_reserved,
      false,
      65536,
      8192,
      64,
      cancelled_before_start~,
      observed_terminal_outcome=outcome,
      execution_unknown~,
      publication_failure~,
    ).map_err(_ => 2)
  }
  @publication.issue_effect_free_unpublished_run_state_wire(
    run_id,
    at,
    results,
    dispatch_reserved,
    false,
    65536,
    8192,
    64,
    cancelled_before_start~,
    observed_terminal_outcome=outcome,
    execution_unknown~,
    failure_code=publication_failure.map(failure => failure.0),
    failure_message=match publication_failure {
      Some((_, message)) => Some(message)
      None => failure_message
    },
  ).map_err(_ => 2)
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
  store : @publication_host.ClientLocalPublicationStoreOriginal,
  owner : @publication.PublicationCommitPreparation,
  view : @publication.PublicationCommitReadView,
  at : String,
  max_results : Int32,
  read : ClientNodePublicationRead,
  fund_policy : (FixedArray[Double]) -> Bool,
  generation_current : (String, String, FixedArray[Double]) -> Bool,
  current : () -> Bool,
) -> Result[
  (String, @publication.PublicationContract),
  @client_local_run.LocalSDKReadPayloadCodecIssue[ClientNodePublicationIssue],
] {
  guard current() else {
    return Err(@client_local_run.Observation(PublisherChanged))
  }
  // The reference belongs to the selected head's same physical Read.
  // The existing head check protects the later status publication.
  let reference_read = { ..read, selected: None, }
  let captured_retention = match
    @publication_host.read_client_captured_result_retention(
      if owner.effect_without_results(view) {
        None
      } else {
        saved.captured_result_retention_key()
      },
      target => {
        reference_read.point(
          target.key.namespace_name,
          target.key.key,
          target.max_body_bytes,
        )
      },
      PublisherChanged,
    ) {
    Ok(value) => value
    Err(issue) => return Err(@client_local_run.Observation(issue))
  }
  let observed = @client_local_run.observe_local_node_values_run_availability(
    saved,
    owner,
    view,
    at,
    max_results,
    (namespace_name, key, extent) => {
      read.point(namespace_name, key, extent.to_int64())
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
    key => {
      match read.point("trusted_clock", key, 64L) {
        Ok(row) =>
          store
          .publication_clocks()
          .permits_observation(key, row.map(value => value.body), at)
        Err(_) => false
      }
    },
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
    captured_retention,
  )
  if !current() {
    return Err(@client_local_run.Observation(PublisherChanged))
  }
  observed
}
