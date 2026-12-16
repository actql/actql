///|
pub struct ClientNodeTargetReadResume {
  input : ClientNodeEffectResumeAdmissionInput
  original : @publication_host.ClientEffectResumeSubmission
  continuation : String
  kind : String
  priv admission : @publication_host.ClientEffectResumeAdmission
  priv points : @publication_host.ClientJournalPointSelection
  priv source_entered : Bool
}

///|
pub struct NodeTargetReadOriginal {
  mut opened : ClientNodeTargetReadResume
}

///|
#export_name("clientOwnNodeTargetReadOriginal")
pub fn client_own_node_target_read_original(
  opened : ClientNodeTargetReadResume,
) -> NodeTargetReadOriginal {
  { opened, }
}

///|
#export_name("clientCurrentNodeTargetReadOriginal")
pub fn client_current_node_target_read_original(
  owner : NodeTargetReadOriginal,
) -> ClientNodeTargetReadResume {
  owner.opened
}

///|
#export_name("clientAdvanceNodeTargetReadOriginal")
pub fn client_advance_node_target_read_original(
  owner : NodeTargetReadOriginal,
  journal : @node_journal.Journal,
  access : ClientNodeEffectJournalAccess,
  clock : () -> Int64,
  renewal : Int64?,
) -> Result[Unit, ClientNodeEffectResolutionIssue] {
  advance_node_source_read(journal, owner.opened, access, clock, renewal).map(opened => {
    owner.opened = opened
  })
}

///|
pub(all) struct NodeTargetReadWorkspacePorts {
  begin : () -> Unit
  stop : () -> Unit
  close : (@node_journal.HostError) -> Unit
  run : (NodeApprovedReadFlight, () -> Unit) -> @js_async.Promise[
    NodeQueryValue,
  ]
}

///|
#export_name("clientRunNodeTargetReadWorkspace")
pub fn client_run_node_target_read_workspace(
  ports : NodeTargetReadWorkspacePorts,
) -> @js_async.Promise[NodeQueryValue] {
  @js_async.Promise::from_async(() => {
    try {
      restore_effect_port(ports.begin)
      let flight = client_create_node_approved_read_flight()
      let failure = Ref(no_node_query_failure())
      let release = () => (ports.close)(failure.val)
      let finish = () => {
        flight.client_finish_node_approved_read(ports.stop, release)
      }
      let result = await_effect_restore_port(() => (ports.run)(flight, release)) catch {
        NodeEffectRestoreHostFailure(cause) => {
          failure.val = cause
          restore_effect_port(finish)
          return reject_node_query(cause)
        }
      }
      restore_effect_port(finish)
      result
    } catch {
      NodeEffectRestoreHostFailure(cause) => reject_node_query(cause)
    }
  })
}

///|
pub(all) struct ClientNodeTargetCheckpointReplacement {
  opened : ClientNodeTargetReadResume?
  model : ClientNodeModelEffectReplacement?
  capture : @publication_host.ClientEffectCaptureOriginal
}

///|
fn read_node_closed_read_checkpoint(
  loan : @node_sqlite.SqliteRecordLoan,
  target : ClientNodeCheckpointResumeTarget,
  binding : @publication_host.ClientEffectWaitingBinding,
  access : ClientNodeEffectJournalAccess,
  selected? : @publication_host.ClientJournalPointSelection,
) -> Result[
  (@publication_host.ClientEffectClosedOriginal, String)?,
  ClientNodeEffectResolutionIssue,
] {
  read_node_closed_read_by_locator(
    loan,
    target.scope,
    target.checkpoint_id,
    target.run_definition_cid,
    binding,
    access,
    selected?,
  ).bind(selection => {
    let (closed, _) = selection
    if closed.checkpoint.artifact.checkpoint_cid != target.checkpoint_cid {
      Err(Changed)
    } else {
      Ok(Some(selection))
    }
  })
}

///|
fn read_node_closed_target_by_locator(
  loan : @node_sqlite.SqliteRecordLoan,
  scope : ClientNodeEffectCheckpointScope,
  checkpoint_id : String,
  run_definition_cid : String,
  binding : @publication_host.ClientEffectWaitingBinding,
  access : ClientNodeEffectJournalAccess,
  selected? : @publication_host.ClientJournalPointSelection,
) -> Result[
  @publication_host.ClientEffectClosedOriginal,
  ClientNodeEffectResolutionIssue,
] {
  read_node_closed_read_by_locator(
    loan,
    scope,
    checkpoint_id,
    run_definition_cid,
    binding,
    access,
    selected?,
  ).bind(selection => {
    let (closed, kind) = selection
    if kind == "target" {
      Ok(closed)
    } else {
      Err(Changed)
    }
  })
}

///|
fn read_node_closed_read_by_locator(
  loan : @node_sqlite.SqliteRecordLoan,
  scope : ClientNodeEffectCheckpointScope,
  checkpoint_id : String,
  run_definition_cid : String,
  binding : @publication_host.ClientEffectWaitingBinding,
  access : ClientNodeEffectJournalAccess,
  selected? : @publication_host.ClientJournalPointSelection,
) -> Result[
  (@publication_host.ClientEffectClosedOriginal, String),
  ClientNodeEffectResolutionIssue,
] {
  read_node_configured_checkpoint_from_loan(
    loan,
    scope,
    checkpoint_id,
    access,
    binding,
    false,
    selected?,
  ).bind(value => {
    let (closed, kind) = match value {
      Some(TargetReadReview(ClosedEffect(closed))) => (closed, "target")
      Some(SourceReadReview(ClosedEffect(closed))) => (closed, "source")
      _ => return Err(Changed)
    }
    guard closed.checkpoint.artifact.checkpoint.subject
      is @checkpoint.RunUnit(run_definition_cid=actual, ..) &&
      actual == run_definition_cid else {
      return Err(Changed)
    }
    Ok((closed, kind))
  })
}

///|
fn read_node_target_continuation(
  rows : @node_journal.ReadRows,
  checkpoint : @checkpoint.SealedCheckpoint,
  storage : ClientNodeModelEvidenceStorage,
) -> Result[String, ClientNodeEffectResolutionIssue] {
  let cid = checkpoint.checkpoint_cid
  let original_cid = checkpoint.checkpoint.continuation_state_cid
  guard @publication.private_evidence_aad("continuation_record", original_cid)
    is Some(aad) &&
    read_node_private_evidence_bytes(
      rows,
      effect_checkpoint_continuation_key(cid),
      effect_checkpoint_continuation_reservation(cid),
      aad,
      storage,
      storage.fund,
    )
    is Ok(Some(bytes)) else {
    return Err(Changed)
  }
  decode_node_target_continuation(bytes, original_cid)
}

///|
fn decode_node_target_continuation(
  bytes : Bytes,
  original_cid : String,
) -> Result[String, ClientNodeEffectResolutionIssue] {
  if "sha256:" + @sha.hex(bytes) != original_cid {
    return Err(Changed)
  }
  Ok(@utf8.decode(bytes)) catch {
    _ => Err(Changed)
  }
}

///|
/// Claim only a Target approval on this original Run. No Effect evidence or
/// send witness is required or issued by this operation.
#export_name("clientOpenNodeTargetReadResume")
pub fn client_open_node_target_read_resume(
  journal : @node_journal.Journal,
  target : ClientNodeCheckpointResumeTarget,
  claimant : String,
  lease_ms : Int64,
  binding : @checkpoint.ResumeBinding,
  access : ClientNodeEffectJournalAccess,
  fund_submission : ClientNodeJournalDecodeFunding,
  storage : ClientNodeModelEvidenceStorage,
  clock : () -> Int64,
) -> Result[ClientNodeTargetReadResume?, ClientNodeEffectResolutionIssue] {
  let mut reserved = None
  let mut failure = None
  let outcome = journal.commit_run_write(
    rows => {
      let sampled_at = clock()
      guard read_node_closed_read_checkpoint(
          rows.record_reader(),
          target,
          @publication_host.ConfiguredMetadata,
          access,
        )
        is Ok(Some((closed, kind))) &&
        closed.pending_approved_read_run() is Some(_) &&
        closed.approval is Some(approval) &&
        @admitted.epoch_milliseconds_timestamp(sampled_at) is Some(at) &&
        @checkpoint.resumed_approval_current(approval, at) else {
        return None
      }
      if closed.checkpoint.binding != binding {
        if kind != "target" {
          return None
        }
        match
          closed.prepare_unclaimed_target_read_refusal(
            claimant,
            sampled_at,
            lease_ms,
            binding,
            (bytes, nodes, depth) => access.fund_output(bytes, nodes, depth),
          ) {
          Ok(plan) => return plan
          Err(issue) => {
            failure = Some(issue)
            @node_journal.abort_write(
              node_effect_journal_error("CheckpointResumeOriginalUnavailable"),
            )
            panic()
          }
        }
      }
      guard closed.prepare_resume(claimant, sampled_at, lease_ms, binding, (
          bytes,
          nodes,
          depth,
        ) => access.fund_output(bytes, nodes, depth))
        is Ok(step) else {
        return None
      }
      match step {
        @publication_host.ReserveEffectResume(offer) => {
          reserved = Some({
            scope: target.scope,
            checkpoint_id: target.checkpoint_id,
            checkpoint_cid: target.checkpoint_cid,
            intent_id: offer.intent_id,
            claim: offer.claim,
            resume_binding: binding,
          })
          Some(offer.write)
        }
        @publication_host.EffectResumeBusy
        | @publication_host.EffectResumeCompleted => None
      }
    },
    () => access.assert_current(),
  )
  if failure is Some(issue) {
    return Err(Resolution(issue))
  }
  @node_journal.attempt(() => {
    require_node_effect_journal_commit(outcome, "TargetReadResumeCommitUnknown")
  })
  .map_err(cause => ClientNodeEffectResolutionIssue::Commit(cause))
  .bind(_ => {
    guard reserved is Some(input) else { return Ok(None) }
    journal
    .read_snapshot(rows => {
      access.assert_current()
      let points = @publication_host.new_client_journal_point_selection()
      guard read_node_closed_read_checkpoint(
          rows.record_reader(),
          target,
          @publication_host.ExactResumeBinding(binding),
          access,
          selected=points,
        )
        is Ok(Some((closed, kind))) &&
        closed.admit_resume(input.intent_id, input.claim, binding, clock())
        is Ok(admission) else {
        return Err(Changed)
      }
      let records = client_bind_node_publication_read(
        rows.record_reader(),
        access.fund_body,
        None,
      )
      closed
      .read_resume_submission(
        selected => {
          records
          .point(
            selected.key.namespace_name,
            selected.key.key,
            selected.max_body_bytes,
          )
          .map_err(issue => Read(issue))
        },
        (bytes, nodes, depth) => {
          access.fund_output(bytes, nodes, depth).map_err(_ => Capacity)
        },
        peak => access.fund_saved_task(peak),
        stage => {
          client_fund_node_submitted_journal_decode(stage, fund_submission)
        },
        Changed,
        fund_material_read=Some(peak => access.fund_saved_task(peak)),
      )
      .bind(original => {
        read_node_target_continuation(rows, closed.checkpoint.artifact, storage).map(continuation => {
            Some({
              input,
              original,
              continuation,
              kind,
              admission,
              points,
              source_entered: false,
            })
          },
        )
      })
    })
    .map_err(cause => Loan(cause))
    .bind(result => result)
  })
}

///|
/// The admitted claim is tied to the exact selected rows. Provider guards
/// match them under a fresh Read and recheck the lease and approval clock.
#export_name("clientNodeTargetReadResumeCurrent")
pub fn client_node_target_read_resume_current(
  rows : @node_sqlite.SqliteRecordLoan,
  opened : ClientNodeTargetReadResume,
  access : ClientNodeEffectJournalAccess,
  clock : () -> Int64,
) -> @node_journal.HostError? {
  node_target_read_resume_current_issue(rows, opened, access.current, clock())
}

///|
fn node_target_read_resume_current_issue(
  rows : @node_sqlite.SqliteRecordLoan,
  opened : ClientNodeTargetReadResume,
  current : () -> Bool,
  sampled : Int64,
) -> @node_journal.HostError? {
  if sampled >= opened.admission.lease_expires_ms {
    return Some(node_effect_journal_error("ResumeClaimStale"))
  }
  guard @admitted.epoch_milliseconds_timestamp(sampled) is Some(at) else {
    return Some(node_effect_journal_error("ResumeClaimStale"))
  }
  node_target_approval_current_issue(
    rows,
    opened.points,
    opened.admission.approval,
    at,
    current,
  )
}

///|
pub(all) struct ClientNodeSourceReadApproval {
  intent_id : String
  claimant : String
  generation : Int64
  checkpoint_cid : String
  resolution_cid : String
  verified_resolution_cid : String
  scope_cid : String
  decision_subject_cid : String
  configuration_cid : String?
  reviewer_id : String
  requested_claims : FixedArray[String]
  observed_claims : FixedArray[String]
  lease_expires_ms : Int64
  approval_expires_at : String?
  admitted_at : String
}

///|
/// Project only the checked Source claim's original admission to the gate.
#export_name("clientNodeSourceReadApproval")
pub fn client_node_source_read_approval(
  opened : ClientNodeTargetReadResume,
) -> Result[ClientNodeSourceReadApproval, ClientNodeEffectResolutionIssue] {
  guard opened.kind == "source" else { return Err(Changed) }
  let { admission, input, .. } = opened
  let approval = admission.approval
  Ok({
    intent_id: admission.intent_id,
    claimant: admission.claim.claimant,
    generation: admission.claim.generation,
    checkpoint_cid: input.checkpoint_cid,
    resolution_cid: approval.resolution_cid,
    verified_resolution_cid: approval.verified_resolution_cid,
    scope_cid: admission.checkpoint.checkpoint.required_artifact_cid,
    decision_subject_cid: admission.authorization.decision_subject_cid,
    configuration_cid: admission.authorization.configuration_cid,
    reviewer_id: approval.reviewer_id,
    requested_claims: FixedArray::from_array(
      admission.authorization.requested_claims.map(
        @checkpoint.checkpoint_requirement_token,
      ),
    ),
    observed_claims: FixedArray::from_array(approval.claims),
    lease_expires_ms: admission.lease_expires_ms,
    approval_expires_at: approval.expires_at,
    admitted_at: admission.admitted_at,
  })
}

///|
#export_name("clientAssertNodeSourceReadClaim")
pub fn client_assert_node_source_read_claim(
  original : ClientNodeSourceReadApproval,
  intent_id : String,
  claimant : String,
  generation : Double,
  checkpoint_cid : String?,
  resolution_cid : String?,
  entering : Bool,
) -> Unit {
  if intent_id != original.intent_id ||
    claimant != original.claimant ||
    generation != original.generation.to_double() ||
    checkpoint_cid != Some(original.checkpoint_cid) ||
    (entering && resolution_cid != Some(original.resolution_cid)) {
    @node_journal.abort_write(@node_journal.coded_error("ResumeClaimStale"))
  }
}

///|
/// Fence the protected Source read in a Write. Unknown commit stays a
/// refusal. Only a confirmed successor can be used by the provider.
#export_name("clientEnterNodeSourceRead")
pub fn client_enter_node_source_read(
  journal : @node_journal.Journal,
  opened : ClientNodeTargetReadResume,
  access : ClientNodeEffectJournalAccess,
  clock : () -> Int64,
) -> Result[ClientNodeTargetReadResume, ClientNodeEffectResolutionIssue] {
  advance_node_source_read(journal, opened, access, clock, None)
}

///|
#export_name("clientRenewNodeSourceRead")
pub fn client_renew_node_source_read(
  journal : @node_journal.Journal,
  opened : ClientNodeTargetReadResume,
  access : ClientNodeEffectJournalAccess,
  clock : () -> Int64,
  lease_ms : Int64,
) -> Result[ClientNodeTargetReadResume, ClientNodeEffectResolutionIssue] {
  advance_node_source_read(journal, opened, access, clock, Some(lease_ms))
}

///|
fn advance_node_source_read(
  journal : @node_journal.Journal,
  opened : ClientNodeTargetReadResume,
  access : ClientNodeEffectJournalAccess,
  clock : () -> Int64,
  renewal : Int64?,
) -> Result[ClientNodeTargetReadResume, ClientNodeEffectResolutionIssue] {
  guard opened.kind == "source" else { return Err(Changed) }
  let input = opened.input
  let target = {
    scope: input.scope,
    checkpoint_id: input.checkpoint_id,
    checkpoint_cid: input.checkpoint_cid,
    run_definition_cid: @publication.publication_contract_identity(
      opened.original.definition,
    ),
  }
  let invalid = node_effect_journal_error("SourceReadAdmissionUnavailable")
  let mut written = None
  let outcome = journal.commit_run_write(
    rows => {
      let reader = rows.record_reader()
      guard client_node_journal_points_match(reader, opened.points) &&
        read_node_closed_read_checkpoint(
          reader,
          target,
          @publication_host.ExactResumeBinding(input.resume_binding),
          access,
        )
        is Ok(Some((closed, "source"))) else {
        @node_journal.abort_write(invalid)
        return None
      }
      let fund = (bytes, nodes, depth) => {
        access.fund_output(bytes, nodes, depth)
      }
      let sampled = clock()
      let plan = match renewal {
        None =>
          closed.prepare_source_read_entry(
            input.intent_id,
            input.claim,
            input.resume_binding,
            sampled,
            fund,
          )
        Some(lease) =>
          closed.renew_source_read(
            input.intent_id,
            input.claim,
            input.resume_binding,
            sampled,
            lease,
            fund,
          )
      }
      guard plan is Ok(plan) else {
        @node_journal.abort_write(invalid)
        return None
      }
      written = Some(plan)
      Some(plan)
    },
    () => access.assert_current(),
  )
  @node_journal.attempt(() => {
    require_node_effect_journal_commit(outcome, "SourceReadEntryCommitUnknown")
  })
  .map_err(cause => ClientNodeEffectResolutionIssue::Commit(cause))
  .bind(_ => {
    guard written is Some(plan) else { return Err(Changed) }
    journal
    .read_snapshot(rows => {
      let reader = rows.record_reader()
      let points = @publication_host.new_client_journal_point_selection()
      guard (access.current)() &&
        plan.matches_successor((namespace_name, key, revision, body) => {
          reader.matches(namespace_name, key, Some({ revision, body, }))
        }) &&
        read_node_closed_read_checkpoint(
          reader,
          target,
          @publication_host.ExactResumeBinding(input.resume_binding),
          access,
          selected=points,
        )
        is Ok(Some((closed, "source"))) &&
        closed.checkpoint.source_read_entered_generation ==
        (if renewal is None || opened.source_entered {
          Some(input.claim.generation)
        } else {
          None
        }) &&
        closed.admit_resume(
          input.intent_id,
          input.claim,
          input.resume_binding,
          clock(),
        )
        is Ok(admission) else {
        return Err(Changed)
      }
      Ok({
        ..opened,
        admission,
        points,
        source_entered: renewal is None || opened.source_entered,
      })
    })
    .map_err(cause => Loan(cause))
    .bind(result => result)
  })
}

///|
fn ClientNodeTargetReadResume::source_capture_current(
  self : Self,
  rows : @node_sqlite.SqliteRecordLoan,
  current : () -> Bool,
  sampled_at : Int64,
) -> Bool {
  self.source_entered &&
  sampled_at < self.admission.lease_expires_ms &&
  @admitted.epoch_milliseconds_timestamp(sampled_at) is Some(at) &&
  node_target_approval_current_issue(
    rows,
    self.points,
    self.admission.approval,
    at,
    current,
  )
  is None
}

///|
pub struct ClientNodeRetainedSourceApproval {
  priv approval : @checkpoint.ResumedApproval
  priv locator : @publication_host.ClientJournalPointSelection
}

///|
/// Reopen the same original Run and Source scope once. Only the immutable
/// archived locator is a witness after the Run advances to another checkpoint.
#export_name("clientSelectNodeSourceApproval")
pub fn client_select_node_source_approval(
  journal : @node_journal.Journal,
  scope : ClientNodeEffectCheckpointScope,
  run_id : String,
  run_definition_cid : String,
  checkpoint_cid : String,
  scope_cid : String,
  binding : @checkpoint.ResumeBinding,
  access : ClientNodeEffectJournalAccess,
  clock : () -> Int64,
) -> ClientNodeRetainedSourceApproval? {
  guard @checkpoint.effect_source_read_checkpoint_id(run_id, scope_cid)
    is Some(checkpoint_id) else {
    return None
  }
  journal
  .read_snapshot(rows => {
    let selected = @publication_host.new_client_journal_point_selection()
    guard (access.current)() &&
      read_node_closed_read_by_locator(
        rows.record_reader(),
        scope,
        checkpoint_id,
        run_definition_cid,
        @publication_host.ExactResumeBinding(binding),
        access,
        selected~,
      )
      is Ok((closed, "source")) &&
      closed.current is None &&
      closed.checkpoint.source_read_entered_generation is Some(_) &&
      closed.checkpoint.artifact.checkpoint_cid == checkpoint_cid &&
      closed.approval is Some(approval) &&
      @admitted.epoch_milliseconds_timestamp(clock()) is Some(at) &&
      @checkpoint.resumed_approval_current(approval, at) else {
      return None
    }
    let locator = @publication_host.new_client_journal_point_selection()
    let key = @publication_host.client_checkpoint_locator_key(
      scope.authority_scope_cid,
      checkpoint_id,
    )
    let found = Ref(false)
    selected.matches((target, row) => {
      if target.namespace_name == "client_checkpoint_id_index" &&
        target.key == key &&
        row is Some(_) {
        locator.retain(target, row)
        found.val = true
      }
      true
    })
    |> ignore
    if found.val {
      Some({ approval, locator, })
    } else {
      None
    }
  })
  .unwrap_or(None)
}

///|
#export_name("clientNodeRetainedSourceApprovalCurrent")
pub fn client_node_retained_source_approval_current(
  rows : @node_sqlite.SqliteRecordLoan,
  selected : ClientNodeRetainedSourceApproval,
  current : () -> Bool,
  clock : () -> Int64,
) -> Bool {
  @admitted.epoch_milliseconds_timestamp(clock()) is Some(at) &&
  node_target_approval_current_issue(
    rows,
    selected.locator,
    selected.approval,
    at,
    current,
  )
  is None
}

///|
#export_name("clientNodeActiveSourceApprovalCurrent")
pub fn client_node_active_source_approval_current(
  rows : @node_sqlite.SqliteRecordLoan,
  opened : ClientNodeTargetReadResume,
  checkpoint_cid : String,
  scope_cid : String,
  access : ClientNodeEffectJournalAccess,
  clock : () -> Int64,
) -> Bool {
  opened.kind == "source" &&
  opened.input.checkpoint_cid == checkpoint_cid &&
  opened.admission.checkpoint.checkpoint.required_artifact_cid == scope_cid &&
  client_node_target_read_resume_current(rows, opened, access, clock) is None
}

///|
#export_name("clientRecordStoppedNodeTargetReadResume")
pub fn client_record_stopped_node_target_read_resume(
  journal : @node_journal.Journal,
  opened : ClientNodeTargetReadResume,
  with_workspace : (
    (ClientNodeEffectJournalAccess) -> Result[
      Unit,
      ClientNodeEffectResolutionIssue,
    ],
  ) -> Result[Unit, ClientNodeEffectResolutionIssue],
  clock : () -> Int64,
  commit_timed_out : Bool,
  interrupted : Bool,
) -> Result[Bool, ClientNodeEffectResolutionIssue] {
  if !commit_timed_out && !interrupted {
    return Ok(true)
  }
  with_workspace(access => {
    record_stopped_node_read_resume(
      journal, opened, access, clock, commit_timed_out,
    )
  }).map(_ => !commit_timed_out)
}

///|
fn record_stopped_node_read_resume(
  journal : @node_journal.Journal,
  opened : ClientNodeTargetReadResume,
  access : ClientNodeEffectJournalAccess,
  clock : () -> Int64,
  commit_timed_out : Bool,
) -> Result[Unit, ClientNodeEffectResolutionIssue] {
  let input = opened.input
  let target = {
    scope: input.scope,
    checkpoint_id: input.checkpoint_id,
    checkpoint_cid: input.checkpoint_cid,
    run_definition_cid: @publication.publication_contract_identity(
      opened.original.definition,
    ),
  }
  let mut issue = None
  let outcome = journal.commit_run_write(
    rows => {
      let reader = rows.record_reader()
      let closed = read_node_closed_read_checkpoint(
        reader,
        target,
        @publication_host.ExactResumeBinding(input.resume_binding),
        access,
      )
      let proposed = match closed {
        Ok(Some((original, kind))) if kind == opened.kind => {
          let fund = (bytes, nodes, depth) => {
            access.fund_output(bytes, nodes, depth)
          }
          let settled = if commit_timed_out {
            original.prepare_stopped_read_resume(
              input.intent_id,
              input.claim,
              clock(),
              fund,
            )
          } else {
            original.prepare_cancelled_read_resume(
              input.intent_id,
              input.claim,
              clock(),
              node_checkpoint_reader(reader, access),
              Changed,
              access.submission_decoder(),
              fund,
            )
          }
          settled.map_err(cause => Resolution(cause))
        }
        Ok(_) | Err(Changed) if !commit_timed_out => Ok(None)
        Ok(_) => Err(Changed)
        Err(issue) => Err(issue)
      }
      match proposed {
        Ok(plan) => plan
        Err(failure) => {
          issue = Some(failure)
          @node_journal.abort_write(
            node_effect_journal_error("TargetReadResumeStopUnavailable"),
          )
          None
        }
      }
    },
    () => access.assert_current(),
  )
  if issue is Some(cause) {
    return Err(cause)
  }
  @node_journal.attempt(() => {
    require_node_effect_journal_commit(
      outcome, "TargetReadResumeStopCommitUnknown",
    )
  }).map_err(cause => Commit(cause))
}

///|
#export_name("clientBindNodeTargetEffectCapture")
pub fn client_bind_node_target_effect_capture(
  journal : @node_journal.Journal,
  opened : ClientNodeTargetReadResume,
  restored : @publication_host.ClientEffectRunMaterials,
  selected : @publication_host.ClientLocalNodeValuesPublicationBinding,
  installed : @publication_host.ClientLocalNodeValuesInstalledPolicy,
  access : ClientNodeEffectJournalAccess,
  clock : () -> Int64,
) -> Result[
  @publication_host.ClientEffectCaptureOriginal,
  ClientNodeEffectResolutionIssue,
] {
  let input = opened.input
  let target = {
    scope: input.scope,
    checkpoint_id: input.checkpoint_id,
    checkpoint_cid: input.checkpoint_cid,
    run_definition_cid: @publication.publication_contract_identity(
      opened.original.definition,
    ),
  }
  journal
  .read_snapshot(rows => {
    access.assert_current()
    guard read_node_closed_read_checkpoint(
        rows.record_reader(),
        target,
        @publication_host.ExactResumeBinding(input.resume_binding),
        access,
      )
      is Ok(Some((closed, kind))) &&
      kind == opened.kind &&
      closed.target_capture_original(
        input.intent_id,
        input.claim,
        input.resume_binding,
        clock(),
        opened.original,
        restored,
        selected,
        installed,
      )
      is Some(original) else {
      return Err(Changed)
    }
    Ok(original)
  })
  .map_err(cause => Loan(cause))
  .bind(result => result)
}

///|
fn prepare_node_target_checkpoint_replacement(
  loan : @node_sqlite.SqliteRecordLoan,
  opened : ClientNodeTargetReadResume,
  capture : @publication_host.ClientEffectCaptureOriginal,
  next : @checkpoint.SealedCheckpoint,
  approval : @publication_host.ClientEffectCheckpointAuthorization,
  claims : FixedArray[@publication_host.ClientEffectDispatchClaim],
  at : String,
  access : ClientNodeEffectJournalAccess,
  clock : () -> Int64,
  source_review? : String,
) -> Result[
  (
    @publication_host.ClientJournalPhysicalWritePlan,
    @publication_host.ClientCheckpointJournalRecord,
  ),
  ClientNodeEffectResolutionIssue,
] {
  let input = opened.input
  let original = opened.original
  let read = node_checkpoint_reader(loan, access)
  let key = @publication_host.client_request_scope_cid(original.request)
  let locator_key = @publication_host.client_checkpoint_locator_key(
    input.scope.authority_scope_cid,
    input.checkpoint_id,
  )
  guard read("client_runs", key) is Ok(Some(row)) &&
    read("client_checkpoint_id_index", locator_key) is Ok(Some(locator)) else {
    return Err(Changed)
  }
  @publication_host.prepare_client_checkpoint_replacement(
    row,
    locator,
    input.claim,
    input.resume_binding,
    input.scope.store_binding,
    clock(),
    next,
    at,
    access.fund_nested,
    stage => client_fund_node_run_journal_decode(stage, access.fund_run),
    effect_authorization=Some(approval),
    target_capture=Some((capture, claims)),
    source_review?,
  )
  .bind(prepared => {
    prepared.write_plan(clock()).map(plan => (plan, prepared.next))
  })
  .map_err(issue => Replacement(issue))
}

///|
fn prepare_node_effect_checkpoint_replacement(
  loan : @node_sqlite.SqliteRecordLoan,
  replacement : ClientNodeTargetCheckpointReplacement,
  next : @checkpoint.SealedCheckpoint,
  next_binding : @checkpoint.ResumeBinding,
  approval : @publication_host.ClientEffectCheckpointAuthorization,
  claims : FixedArray[@publication_host.ClientEffectDispatchClaim],
  at : String,
  access : ClientNodeEffectJournalAccess,
  clock : () -> Int64,
  source_review? : String,
) -> Result[
  (
    @publication_host.ClientJournalPhysicalWritePlan,
    @publication_host.ClientCheckpointJournalRecord,
  ),
  ClientNodeEffectResolutionIssue,
] {
  match (replacement.opened, replacement.model) {
    (Some(opened), None) =>
      prepare_node_target_checkpoint_replacement(
        loan,
        opened,
        replacement.capture,
        next,
        approval,
        claims,
        at,
        access,
        clock,
        source_review?,
      )
    (None, Some(model)) => {
      let target = model.target
      let read = node_checkpoint_reader(loan, access)
      let locator_key = @publication_host.client_checkpoint_locator_key(
        target.scope.authority_scope_cid,
        target.checkpoint_id,
      )
      guard read("client_checkpoint_id_index", locator_key) is Ok(Some(row)) &&
        @publication_host.decode_client_checkpoint_locator(row) is Ok(locator) &&
        locator.checkpoint_cid == target.checkpoint_cid &&
        read(
          "client_runs",
          @publication_host.client_request_scope_cid(locator.request),
        )
        is Ok(Some(run)) else {
        return Err(Changed)
      }
      @publication_host.prepare_client_checkpoint_replacement(
        run,
        row,
        model.lease.claim,
        model.binding,
        target.scope.store_binding,
        clock(),
        next,
        at,
        access.fund_nested,
        stage => client_fund_node_run_journal_decode(stage, access.fund_run),
        effect_authorization=Some(approval),
        model_lease=Some(model.lease),
        next_binding=Some(next_binding),
        target_capture=Some((replacement.capture, claims)),
      )
      .bind(prepared => {
        prepared.write_plan(clock()).map(plan => (plan, prepared.next))
      })
      .map_err(issue => Replacement(issue))
    }
    _ => Err(Changed)
  }
}

///|
pub struct ClientNodeTargetApprovalView {
  checkpoint_cid : String
  scope_cid : String
  unit_id : String
  approved : Bool
}

///|
pub struct ClientNodeTargetReadApproval {
  view : ClientNodeTargetApprovalView
  continuation : String
  priv approval : @checkpoint.ResumedApproval
  priv points : @publication_host.ClientJournalPointSelection
}

///|
/// Consult only a declared Target ID of this Run. Archive rows do not grant
/// another resume claim. Their committed approval still has to be current.
#export_name("clientReadNodeTargetApproval")
pub fn client_read_node_target_approval(
  journal : @node_journal.Journal,
  scope : ClientNodeEffectCheckpointScope,
  run_id : String,
  run_definition_cid : String,
  index : Int32,
  binding : @checkpoint.ResumeBinding,
  at : String,
  access : ClientNodeEffectJournalAccess,
  storage : ClientNodeModelEvidenceStorage,
) -> Result[ClientNodeTargetReadApproval?, ClientNodeEffectResolutionIssue] {
  journal
  .read_snapshot(rows => {
    access.assert_current()
    let points = @publication_host.new_client_journal_point_selection()
    match
      read_node_closed_target_by_locator(
        rows.record_reader(),
        scope,
        @checkpoint.effect_target_read_checkpoint_id(run_id, index),
        run_definition_cid,
        @publication_host.ExactResumeBinding(binding),
        access,
        selected=points,
      ) {
      Err(NotFound) => Ok(None)
      Err(issue) => Err(issue)
      Ok(closed) => {
        guard closed.approval is Some(approval) else { return Err(Changed) }
        if !@checkpoint.resumed_approval_current(approval, at) {
          return Err(ExpiredAnswer)
        }
        let checkpoint = closed.checkpoint.artifact
        guard checkpoint.checkpoint.subject
          is @checkpoint.RunUnit(run_id=actual, unit_id~, ..) &&
          actual == run_id else {
          return Err(Changed)
        }
        read_node_target_continuation(rows, checkpoint, storage).map(continuation => {
          Some({
            view: {
              checkpoint_cid: checkpoint.checkpoint_cid,
              scope_cid: checkpoint.checkpoint.required_artifact_cid,
              unit_id,
              approved: true,
            },
            continuation,
            approval,
            points,
          })
        })
      }
    }
  })
  .map_err(cause => Loan(cause))
  .bind(result => result)
}

///|
/// Recheck the same authenticated approval without decoding its rows again.
#export_name("clientNodeTargetApprovalCurrent")
pub fn client_node_target_approval_current(
  journal : @node_journal.Journal,
  retained : ClientNodeTargetReadApproval,
  at : String,
  current : () -> Bool,
) -> @node_journal.HostError? {
  match
    journal.read_snapshot(rows => {
      node_target_approval_current_issue(
        rows.record_reader(),
        retained.points,
        retained.approval,
        at,
        current,
      )
    }) {
    Ok(issue) => issue
    Err(cause) => Some(cause)
  }
}

///|
fn node_target_approval_current_issue(
  rows : @node_sqlite.SqliteRecordLoan,
  points : @publication_host.ClientJournalPointSelection,
  approval : @checkpoint.ResumedApproval,
  at : String,
  current : () -> Bool,
) -> @node_journal.HostError? {
  if !current() {
    return Some(node_effect_journal_error("CheckpointAuthorityChanged"))
  }
  if !client_node_journal_points_match(rows, points) {
    return Some(node_effect_journal_error("EffectTargetBindingChanged"))
  }
  if !@checkpoint.resumed_approval_current(approval, at) {
    return Some(node_effect_journal_error("ApprovalExpired"))
  }
  None
}

///|
fn node_target_submission(
  request : @publication_host.ClientRequestIdentity,
  binding : Map[String, Json],
) -> Result[Json, ClientNodeEffectResolutionIssue] {
  guard binding.get("submission") is Some(Object(fields) as submission) &&
    fields.get("requestId") is Some(String(id)) &&
    id == @publication_host.client_request_caller_id(request) else {
    return Err(Changed)
  }
  Ok(submission)
}

///|
/// The continuation was opened against its authenticated Checkpoint CID.
#export_name("clientNodeTargetResumeSubmission")
pub fn client_node_target_resume_submission(
  opened : ClientNodeTargetReadResume,
) -> Result[String, ClientNodeEffectResolutionIssue] {
  let saved = @json.parse(opened.continuation, reject_duplicate_keys=true) catch {
    _ => return Err(Changed)
  }
  guard saved is Object(fields) else { return Err(Changed) }
  node_target_submission(opened.original.request, fields).map(submission => {
    submission.stringify()
  })
}

///|
#export_name("clientNodeCapturedTargetSubmission")
pub fn client_node_captured_target_submission(
  opened : ClientNodeEffectOpenedResume,
  observed : String?,
) -> Result[String?, ClientNodeEffectResolutionIssue] {
  let wire = @utf8.decode(opened.material.continuation) catch {
    _ => return Err(Changed)
  }
  let saved = @json.parse(wire, reject_duplicate_keys=true) catch {
    _ => return Err(Changed)
  }
  guard saved is Object(envelope) else { return Err(Changed) }
  guard envelope.get("target_read_binding") is Some(Object(fields) as binding) else {
    return if observed is None { Ok(None) } else { Err(Changed) }
  }
  guard fields.get("version")
    is Some(String("actql-effect-target-read-binding/0.1")) &&
    fields.get("inventory_cid") is Some(String(_)) &&
    fields.get("targets") is Some(Array(targets)) &&
    !targets.is_empty() else {
    return Err(Changed)
  }
  if observed is Some(candidate) {
    let value = @json.parse(candidate, reject_duplicate_keys=true) catch {
      _ => return Err(Changed)
    }
    if value != binding {
      return Err(Changed)
    }
  }
  node_target_submission(opened.material.original.request, fields).map(submission => {
    Some(submission.stringify())
  })
}

///|
#export_name("clientCreateNodeRetainedSourceApprovalCheck")
pub fn client_create_node_retained_source_approval_check(
  journal : @node_journal.Journal,
  scope : ClientNodeEffectCheckpointScope,
  run_id : String,
  definition : String,
  binding : @checkpoint.ResumeBinding,
  access : ClientNodeEffectJournalAccess,
  clock : () -> Int64,
  active_current : (String, String) -> Bool,
  with_read : ((@node_sqlite.SqliteRecordLoan) -> Bool) -> Bool,
) -> (String, String) -> Bool {
  let retained : Map[String, (String, ClientNodeRetainedSourceApproval)] = Map([])
  (checkpoint_cid, scope_cid) => {
    if active_current(checkpoint_cid, scope_cid) {
      return true
    }
    let (retained_scope, original) = match retained.get(checkpoint_cid) {
      Some(approval) => approval
      None => {
        guard client_select_node_source_approval(
            journal, scope, run_id, definition, checkpoint_cid, scope_cid, binding,
            access, clock,
          )
          is Some(original) else {
          return false
        }
        let selected = (scope_cid, original)
        retained[checkpoint_cid] = selected
        selected
      }
    }
    retained_scope == scope_cid &&
    with_read(rows => {
      client_node_retained_source_approval_current(
        rows,
        original,
        access.current,
        clock,
      )
    })
  }
}

///|
struct ClientNodeRetainedTargetApprovals {
  approvals : Map[String, ClientNodeTargetReadApproval]
}

///|
#export_name("clientCreateNodeRetainedTargetApprovals")
pub fn client_create_node_retained_target_approvals() -> ClientNodeRetainedTargetApprovals {
  { approvals: {}, }
}

///|
#external
pub type ClientNodeTargetApprovalRecord

///|
extern "js" fn node_restored_target_approval_record(
  view : ClientNodeTargetApprovalView,
  continuation : String,
) -> ClientNodeTargetApprovalRecord = "(view, continuation) => ({view, continuation: JSON.parse(continuation)})"

///|
#export_name("clientReadNodeRetainedTargetApprovals")
pub fn ClientNodeRetainedTargetApprovals::client_read_node_retained_target_approvals(
  self : ClientNodeRetainedTargetApprovals,
  journal : @node_journal.Journal,
  scope : ClientNodeEffectCheckpointScope,
  run_id : String,
  definition : String,
  indices : FixedArray[Int32],
  binding : @checkpoint.ResumeBinding,
  now : () -> String,
  access : ClientNodeEffectJournalAccess,
  storage : ClientNodeModelEvidenceStorage,
) -> Result[
  FixedArray[ClientNodeTargetApprovalRecord],
  ClientNodeEffectResolutionIssue,
] {
  let records = []
  for index in indices {
    match
      client_read_node_target_approval(
        journal,
        scope,
        run_id,
        definition,
        index,
        binding,
        now(),
        access,
        storage,
      ) {
      Err(issue) => return Err(issue)
      Ok(None) => ()
      Ok(Some(approval)) => {
        self.approvals[approval.view.checkpoint_cid] = approval
        records.push(
          node_restored_target_approval_record(
            approval.view,
            approval.continuation,
          ),
        )
      }
    }
  }
  Ok(FixedArray::from_array(records[:]))
}

///|
#export_name("clientCheckNodeRetainedTargetApproval")
pub fn ClientNodeRetainedTargetApprovals::client_check_node_retained_target_approval(
  self : ClientNodeRetainedTargetApprovals,
  journal : @node_journal.Journal,
  checkpoint_cid : String,
  now : () -> String,
  current : () -> Bool,
) -> @node_journal.HostError? {
  guard self.approvals.get(checkpoint_cid) is Some(approval) else {
    return Some(node_effect_journal_error("EffectTargetBindingChanged"))
  }
  client_node_target_approval_current(journal, approval, now(), current)
}
