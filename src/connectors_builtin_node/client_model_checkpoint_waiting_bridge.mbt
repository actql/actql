///|
pub(all) struct ClientNodeModelWaitingInput {
  compiled : @publication_host.ClientCompiledRun
  request : @publication_host.ClientRequestIdentity
  definition : @publication.PublicationContract
  scope : @publication.BoundModelInvocationScope
  review : @publication.RunEvidenceValue
  body : String
  continuation : String
  binding : @checkpoint.ResumeBinding
  authorities : FixedArray[@checkpoint.ReviewerAuthority]
  decision_subject_cid : String
  configuration_cid : String?
  at : String
}

///|
fn model_checkpoint_continuation_key(
  checkpoint_cid : String,
) -> @publication_host.ClientJournalPhysicalKey {
  {
    namespace_name: "model_evidence_custody",
    key: checkpoint_cid + "/continuation",
  }
}

///|
fn model_checkpoint_continuation_reservation(checkpoint_cid : String) -> String {
  "model-checkpoint:continuation:" + checkpoint_cid
}

///|
/// Persist the waiting transition and the exact sealed review and continuation
/// under the Run's one Journal loan, before the gate returns a Checkpoint.
#export_name("clientCommitNodeModelWaitingCheckpoint")
pub fn client_commit_node_model_waiting_checkpoint(
  journal : @node_journal.Journal,
  input : ClientNodeModelWaitingInput,
  access : ClientNodeEffectJournalAccess,
  storage : ClientNodeModelEvidenceStorage,
  max_reservations : Int64,
) -> (String, String, String, String, () -> Bool) {
  let invalid = node_effect_journal_error(
    "ClientModelWaitingCheckpointUnavailable",
  )
  let limit = @publication.private_evidence_plaintext_limit(
    storage.max_record_bytes,
  )
  let limits : @checkpoint.WireLimits = {
    max_wire_bytes: 65536,
    max_nodes: 4096,
    max_depth: 64,
  }
  guard (access.current)() &&
    @scalar.admit_utf8_length(input.body, limits.max_wire_bytes)
    is Ok(body_bytes) &&
    @scalar.admit_utf8_length(input.continuation, limit)
    is Ok(continuation_bytes) &&
    @publication.private_evidence_record_bytes(continuation_bytes)
    is Some(continuation_extent) &&
    (access.fund_nested)(body_bytes, limits.max_nodes, limits.max_depth) &&
    @checkpoint.seal_checkpoint_body(input.body, limits) is Ok(checkpoint) &&
    checkpoint.checkpoint.kind == @checkpoint.ModelInvocation else {
    @node_journal.abort_write(invalid)
    panic()
  }
  let id = checkpoint.checkpoint_cid
  guard @publication_host.client_checkpoint_review_body(
      checkpoint,
      input.review,
      limit,
      review_bytes => {
        guard @publication.private_evidence_record_bytes(review_bytes)
          is Some(review_extent) else {
          return false
        }
        (storage.fund)(
          4L * (continuation_bytes.to_int64() + review_bytes.to_int64()) +
          3L * (continuation_extent.to_int64() + review_extent.to_int64()) +
          512L,
        )
      },
    )
    is Ok(review) &&
    @publication.private_evidence_record_bytes(review.length())
    is Some(review_extent) else {
    @node_journal.abort_write(invalid)
    panic()
  }
  let continuation = @utf8.encode(input.continuation)
  guard "sha256:" + @sha.hex(continuation) ==
    checkpoint.checkpoint.continuation_state_cid else {
    @node_journal.abort_write(invalid)
    panic()
  }
  let authorization : @publication_host.ClientEffectCheckpointAuthorization = {
    authorities: Array::from_iter(input.authorities.iter()),
    decision_subject_cid: input.decision_subject_cid,
    requested_claims: [@checkpoint.InvocationScopeApproved],
    configuration_cid: input.configuration_cid,
  }
  let binding = @publication_host.client_model_checkpoint_resume_binding(
    input.compiled,
    input.binding,
  )
  let mut committed = None
  let outcome = journal.commit_run_write(
    rows => {
      let read = client_bind_node_publication_read(
        rows.record_reader(),
        access.fund_body,
        None,
      )
      guard read.point(
          "client_runs",
          @publication_host.client_request_scope_cid(input.request),
          @publication_host.CLIENT_RUN_JOURNAL_BODY_BYTES.to_int64(),
        )
        is Ok(Some(before)) &&
        @publication_host.prepare_client_model_waiting_checkpoint_write(
          input.request,
          input.compiled,
          input.definition,
          before,
          checkpoint,
          input.scope,
          input.review,
          binding,
          input.at,
          access.current,
          stage => client_fund_node_run_journal_decode(stage, access.fund_run),
          access.fund_nested,
          () => {
            (access.fund_nested)(body_bytes, limits.max_nodes, limits.max_depth)
          },
          (bytes, nodes, depth) => access.fund_output(bytes, nodes, depth),
          authorization=Some(authorization),
        )
        is Ok(waiting) &&
        reserve_node_model_evidence(
          rows,
          storage,
          (continuation_extent.to_int64() + review_extent.to_int64(), 2L),
          max_reservations,
        )
        is Ok(_) &&
        stage_node_checkpoint_evidence(rows, storage.key, [
          (
            model_checkpoint_continuation_key(id),
            model_checkpoint_continuation_reservation(id),
            "continuation_record",
            checkpoint.checkpoint.continuation_state_cid,
            continuation,
            continuation_extent,
          ),
          (
            checkpoint_review_key(id),
            checkpoint_review_reservation(id),
            "review_projection",
            id,
            review,
            review_extent,
          ),
        ])
        is Some(holdings) else {
        @node_journal.abort_write(invalid)
        return None
      }
      let (guarded, changes) = @publication_host.client_model_waiting_checkpoint_storage(
        waiting,
      )
      let write : @publication_host.ClientJournalPhysicalWritePlan = {
        guards: [guarded],
        mutations: FixedArray::from_array(changes + holdings),
        exact_replacement: None,
      }
      committed = Some((waiting, write))
      Some(write)
    },
    () => access.assert_current(),
  )
  require_node_effect_journal_commit(
    outcome, "ClientModelWaitingCheckpointCommitUnknown",
  )
  let (waiting, write) = committed.unwrap()
  let (checkpoint_cid, checkpoint_id, run_id, state) = waiting.projection()
  (
    checkpoint_cid,
    checkpoint_id,
    run_id,
    state,
    () => {
      journal.read((rows, _) => {
        access.assert_current()
        let reader = rows.record_reader()
        write.matches_successor((namespace_name, key, revision, body) => {
          reader.matches(namespace_name, key, Some({ revision, body, }))
        })
      })
      is Ok(true)
    },
  )
}

///|
fn read_node_model_checkpoint_continuation(
  rows : @node_journal.ReadRows,
  artifact : @checkpoint.SealedCheckpoint,
  access : ClientNodeEffectJournalAccess,
  storage : ClientNodeModelEvidenceStorage,
  at : String,
) -> Result[
  @publication_host.ClientModelSavedReviewReference,
  @publication_host.ClientCheckpointJournalIssue,
] {
  let cid = artifact.checkpoint_cid
  guard @publication.private_evidence_aad(
      "continuation_record",
      artifact.checkpoint.continuation_state_cid,
    )
    is Some(aad) &&
    read_node_private_evidence_bytes(
      rows,
      model_checkpoint_continuation_key(cid),
      model_checkpoint_continuation_reservation(cid),
      aad,
      storage,
      storage.fund,
    )
    is Ok(Some(continuation)) else {
    return Err(@publication_host.InvalidMaterial)
  }
  @publication_host.admit_client_model_review_continuation(
    artifact,
    continuation,
    continuation.length(),
    access.fund_nested,
    at,
    access.current,
  )
}

///|
/// Restore the previously selected scope on the same loan as its holding.
fn read_node_model_checkpoint_input(
  rows : @node_journal.ReadRows,
  artifact : @checkpoint.SealedCheckpoint,
  limits : @checkpoint.WireLimits,
  access : ClientNodeEffectJournalAccess,
  storage : ClientNodeModelEvidenceStorage,
  at : String,
) -> Result[
  (
    @checkpoint.ModelCheckpointBinding,
    @publication.RunEvidenceValue,
    @publication_host.ClientModelCapturedInputReceipt,
    Bytes,
  ),
  @publication_host.ClientCheckpointJournalIssue,
] {
  let scope_cid = artifact.checkpoint.required_artifact_cid
  let invalid : @publication_host.ClientCheckpointJournalIssue = InvalidMaterial
  let cid = artifact.checkpoint_cid
  guard @publication.private_evidence_aad("review_projection", cid) is Some(aad) &&
    read_node_private_evidence_bytes(
      rows,
      checkpoint_review_key(cid),
      checkpoint_review_reservation(cid),
      aad,
      storage,
      storage.fund,
    )
    is Ok(Some(plaintext)) &&
    node_checkpoint_review_parts(plaintext) is Some((held_id, review)) &&
    held_id == artifact.checkpoint.checkpoint_id &&
    read_node_model_checkpoint_continuation(rows, artifact, access, storage, at)
    is Ok(original) &&
    original.captured_input() is Ok((receipt, aad)) &&
    node_model_scope_index_point(
      rows.record_reader(),
      receipt.run_definition_cid,
      access.fund_body,
    )
    is Ok(Some(index)) &&
    @model.read_model_scope_index(index.revision, index.body) is Some(scopes) &&
    scopes.any(item => {
      item.scope_cid == scope_cid && item.input_cid == receipt.cid
    }) &&
    read_node_model_captured_input_original(
      rows,
      receipt,
      aad,
      storage,
      storage.fund,
    )
    is Some(body) else {
    return Err(invalid)
  }
  let scope = try {
    let text = @utf8.decode(body)
    let snapshot = @json.parse(text, reject_duplicate_keys=true)
    @checkpoint.read_captured_model_scope(snapshot, scope_cid)
  } catch {
    _ => return Err(invalid)
  }
  original
  .bind_review(
    scope,
    review.to_owned(),
    limits.max_wire_bytes,
    access.fund_nested,
    at,
    access.current,
  )
  .map(review => (review.0, review.1, receipt, body))
}

///|
/// A fresh borrow of the already approved fixed input. This supplies the
/// selected originals for recovery, with no lease or permission to dispatch.
pub struct ClientNodeApprovedModelInput {
  request : @publication_host.ClientRequestIdentity
  preparation : @publication_host.ClientModelResumePreparationOriginal
  receipt : @publication_host.ClientModelCapturedInputReceipt
  body : Bytes
  grant : @checkpoint.ModelInvocationGrant
  priv checkpoint_wire : String
  priv review : @publication.RunEvidenceValue
}

///|
#export_name("clientReadNodeApprovedModelInput")
pub fn client_read_node_approved_model_input(
  journal : @node_journal.Journal,
  target : ClientNodeCheckpointResumeTarget,
  access : ClientNodeEffectJournalAccess,
  storage : ClientNodeModelEvidenceStorage,
  at : String,
) -> Result[ClientNodeApprovedModelInput, ClientNodeEffectResolutionIssue] {
  journal
  .read_snapshot(rows => {
    access.assert_current()
    read_node_configured_checkpoint(
      rows,
      target.scope,
      target.checkpoint_id,
      access,
    ).bind(selected => {
      guard selected is Some(ClosedModelReview(original)) else {
        return Err(Changed)
      }
      let record = original.checkpoint
      guard record.state.status == @publication.Resuming &&
        record.artifact.checkpoint_cid == target.checkpoint_cid &&
        record.artifact.checkpoint.subject
        is @checkpoint.RunUnit(run_definition_cid~, ..) &&
        run_definition_cid == target.run_definition_cid &&
        record.verified_wire is Some(verified) &&
        @checkpoint.confirm_checkpoint_persisted(
          record.artifact,
          record.artifact.wire,
        )
        is Ok(persisted) else {
        return Err(Changed)
      }
      let limits = @checkpoint.installed_checkpoint_wire_limits()
      read_node_model_checkpoint_input(
        rows,
        record.artifact,
        limits,
        access,
        storage,
        at,
      )
      .map_err(_ => Changed)
      .bind(input => {
        let (binding, review, receipt, body) = input
        @checkpoint.confirm_model_invocation_grant_wire(
          binding, persisted, verified, at, limits,
        )
        .map_err(issue => Resolution(@publication_host.Resolution(issue)))
        .bind(grant => {
          original
          .read_preparation(
            target.scope.namespace_id,
            target.scope.authority_scope_cid,
            node_checkpoint_reader(rows.record_reader(), access),
            Changed,
            peak => {
              if (access.fund_body)(peak) {
                Ok(())
              } else {
                Err(Capacity)
              }
            },
          )
          .map(preparation => {
            request: original.request,
            preparation,
            receipt,
            body,
            grant,
            checkpoint_wire: record.artifact.wire,
            review,
          })
        })
      })
    })
  })
  .map_err(cause => Loan(cause))
  .bind(result => result)
}

///|
pub struct ClientNodeApprovedModelPreparation {
  request : @publication_host.ClientRequestIdentity
  definition : @publication.PublicationContract
  materials_wire : String
  policy_cid : String
  policy_wire : String
  prepared_wire : String
  authorization_wire : String
  checkpoint_wire : String
  review_wire : String
  inventory_wire : String
}

///|
/// Supply the existing installed recovery constructor with the originals
/// already checked by the Journal and the approved Model scope.
#export_name("clientDescribeNodeApprovedModelPreparation")
pub fn client_describe_node_approved_model_preparation(
  approved : ClientNodeApprovedModelInput,
) -> ClientNodeApprovedModelPreparation {
  let preparation = approved.preparation
  let scope = @checkpoint.model_invocation_grant_scope(approved.grant)
  let (prepared, authorization) = scope.run_evidence()
  let inventory = @checkpoint.model_scope_fields(scope)
  inventory["checkpointCid"] = Json::string(
    @checkpoint.model_invocation_grant_checkpoint_cid(approved.grant),
  )
  {
    request: approved.request,
    definition: preparation.definition,
    materials_wire: preparation.materials_wire,
    policy_cid: @publication.captured_effect_dependency_body_cid(
      preparation.result_policy,
    ),
    policy_wire: @publication.captured_effect_dependency_body_json(
      preparation.result_policy,
    ),
    prepared_wire: @publication.run_evidence_value_json(prepared),
    authorization_wire: @publication.run_evidence_value_json(authorization),
    checkpoint_wire: approved.checkpoint_wire,
    review_wire: @publication.run_evidence_value_json(approved.review),
    inventory_wire: Json::object(inventory).stringify(),
  }
}

///|
/// Apply the original Run's claim under the Journal's existing exact
/// successor acknowledgement. The lease cannot escape on an unknown Write.
#export_name("clientClaimNodeModelResume")
pub fn client_claim_node_model_resume(
  journal : @node_journal.Journal,
  target : ClientNodeCheckpointResumeTarget,
  approved : ClientNodeApprovedModelInput,
  installed : @checkpoint.ResumeBinding,
  claimant : String,
  lease_ms : Int64,
  at : String,
  access : ClientNodeEffectJournalAccess,
) -> Result[
  @publication_host.ClientModelResumeClaim,
  ClientNodeEffectResolutionIssue,
] {
  @node_journal.attempt(() => {
    let mut claimed = None
    let outcome = journal.commit_run_write(
      rows => {
        let invalid = node_effect_journal_error(
          "CheckpointResumeOriginalUnavailable",
        )
        guard read_node_configured_checkpoint(
            delivery_read_loan(rows),
            target.scope,
            target.checkpoint_id,
            access,
          )
          is Ok(Some(ClosedModelReview(original))) &&
          original.checkpoint.artifact.checkpoint_cid == target.checkpoint_cid &&
          @publication_host.client_request_identity_relation(
            original.request,
            approved.request,
          ) ==
          @publication_host.SameRequest &&
          approved.receipt.run_definition_cid == target.run_definition_cid else {
          @node_journal.abort_write(invalid)
          panic()
        }
        let existing = () => {
          // Entries advance from ordinal zero under the same scope reservation.
          // A reservation for a later slot cannot bypass that prefix.
          let scope = @checkpoint.model_invocation_grant_scope(approved.grant)
          let key = @model.model_call_entry_journal_ordinal_key(scope, 0)
          !rows.record_reader().matches(key.namespace_name, key.key, None)
        }
        guard original.prepare_resume(
            approved.grant,
            installed,
            claimant,
            lease_ms,
            at,
            existing,
            (bytes, nodes, depth) => access.fund_output(bytes, nodes, depth),
          )
          is Ok(transition) else {
          @node_journal.abort_write(invalid)
          panic()
        }
        claimed = Some(transition.claim)
        transition.write
      },
      () => access.assert_current(),
    )
    require_node_effect_journal_commit(outcome, "CheckpointResumeCommitUnknown")
    claimed.unwrap()
  }).map_err(cause => Commit(cause))
}

///|
#export_name("clientNodeModelResumeLease")
pub fn client_node_model_resume_lease(
  claimed : @publication_host.ClientModelResumeClaim,
) -> @publication_host.ClientModelResumeLease? {
  match claimed {
    ModelClaimed(lease) => Some(lease)
    _ => None
  }
}

///|
#export_name("clientRenewNodeModelResume")
pub fn client_renew_node_model_resume(
  journal : @node_journal.Journal,
  target : ClientNodeCheckpointResumeTarget,
  lease : @publication_host.ClientModelResumeLease,
  clock : () -> Int64,
  lease_ms : Int64,
  access : ClientNodeEffectJournalAccess,
) -> Result[Unit, ClientNodeEffectResolutionIssue] {
  @node_journal.attempt(() => {
    let outcome = journal.commit_run_write(
      rows => {
        guard read_node_configured_checkpoint(
            delivery_read_loan(rows),
            target.scope,
            target.checkpoint_id,
            access,
          )
          is Ok(Some(ClosedModelReview(original))) &&
          original.renew_resume(lease, clock(), lease_ms, (bytes, nodes, depth) => {
            access.fund_output(bytes, nodes, depth)
          })
          is Ok(plan) else {
          @node_journal.abort_write(
            node_effect_journal_error("ResumeClaimStale"),
          )
          panic()
        }
        Some(plan)
      },
      () => access.assert_current(),
    )
    require_node_effect_journal_commit(outcome, "CheckpointResumeCommitUnknown")
  }).map_err(cause => Commit(cause))
}

///|
/// Prepare the original executor's send mask in one Journal snapshot. Any
/// durable Entry suppresses send, even if there is no saved settlement.
#export_name("clientReadNodeModelResumeSendMask")
pub fn client_read_node_model_resume_send_mask(
  journal : @node_journal.Journal,
  grant : @checkpoint.ModelInvocationGrant,
  access : ClientNodeEffectJournalAccess,
) -> Result[FixedArray[Bool], ClientNodeEffectResolutionIssue] {
  journal
  .read_snapshot(rows => {
    access.assert_current()
    let scope = @checkpoint.model_invocation_grant_scope(grant)
    let count = @publication.model_invocation_scope_slots(scope).length()
    access
    .fund_output(count, count + 1, 2)
    .map_err(_ => Capacity)
    .map(_ => {
      let read = rows.record_reader()
      FixedArray::makei(count, slot => {
        let key = @model.model_call_entry_journal_ordinal_key(scope, slot)
        read.matches(key.namespace_name, key.key, None)
      })
    })
  })
  .map_err(cause => Loan(cause))
  .bind(result => result)
}

///|
pub struct ClientNodeModelResumeAuthorization {
  decision_subject_cid : String
  configuration_cid : String?
  requested_claims : FixedArray[String]
  observed_claims : FixedArray[String]
  reviewer_id : String
  resolution_cid : String
}

///|
/// Read the current claim and exact approval inputs for the installed Model
/// gate. The send attempt must still pass its own durable Entry Write.
#export_name("clientReadNodeModelResumeAuthorization")
pub fn client_read_node_model_resume_authorization(
  journal : @node_journal.Journal,
  target : ClientNodeCheckpointResumeTarget,
  lease : @publication_host.ClientModelResumeLease,
  scope_cid : String,
  at_ms : Int64,
  access : ClientNodeEffectJournalAccess,
) -> Result[
  ClientNodeModelResumeAuthorization?,
  ClientNodeEffectResolutionIssue,
] {
  journal
  .read_snapshot(rows => {
    access.assert_current()
    read_node_configured_checkpoint(
      rows,
      target.scope,
      target.checkpoint_id,
      access,
    ).map(selected => {
      guard selected is Some(ClosedModelReview(original)) &&
        original.checkpoint.artifact.checkpoint_cid == target.checkpoint_cid &&
        original.observe_resume_authorization(lease, scope_cid, at_ms)
        is Some((gate, approval)) else {
        return None
      }
      Some({
        decision_subject_cid: gate.decision_subject_cid,
        configuration_cid: gate.configuration_cid,
        requested_claims: FixedArray::from_array(
          gate.requested_claims.map(@checkpoint.checkpoint_requirement_token),
        ),
        observed_claims: FixedArray::from_array(approval.claims),
        reviewer_id: approval.reviewer_id,
        resolution_cid: approval.resolution_cid,
      })
    })
  })
  .map_err(cause => Loan(cause))
  .bind(result => result)
}

///|
/// Read the live predecessor for the resumed Values publisher. Its terminal
/// plan is built just before commit and guarded by the very same Journal row.
#export_name("clientSelectNodeModelResumePublication")
pub fn client_select_node_model_resume_publication(
  journal : @node_journal.Journal,
  target : ClientNodeCheckpointResumeTarget,
  lease : @publication_host.ClientModelResumeLease,
  policy : @publication_host.ClientLocalNodeValuesInstalledPolicy,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  clock : () -> Int64,
  access : ClientNodeEffectJournalAccess,
) -> Result[
  (ClientNodeValuesPublication, @publication.PublicationContract, String),
  ClientNodePublicationWriteIssue,
] {
  let read = () => {
    journal
    .read_snapshot(rows => {
      access.assert_current()
      read_node_configured_checkpoint(
        rows,
        target.scope,
        target.checkpoint_id,
        access,
      )
      .map_err(issue => {
        match issue {
          Loan(cause) | Commit(cause) =>
            ClientNodePublicationWriteIssue::HostFailure(cause)
          _ => ClientNodePublicationWriteIssue::OriginalChanged
        }
      })
      .bind(selected => {
        guard selected is Some(ClosedModelReview(original)) &&
          original.checkpoint.artifact.checkpoint_cid == target.checkpoint_cid else {
          return Err(ClientNodePublicationWriteIssue::OriginalChanged)
        }
        Ok(original)
      })
    })
    .map_err(cause => ClientNodePublicationWriteIssue::HostFailure(cause))
    .bind(result => result)
  }
  read().bind(original => {
    guard original.publication_original(
        lease,
        policy,
        compiled,
        definition,
        clock(),
        access.fund_nested,
      )
      is Some((accepted, retention, policy_cid)) else {
      return Err(ClientNodePublicationWriteIssue::OriginalChanged)
    }
    Ok(
      (
        {
          accepted,
          prepare_terminal: (preparation, view) => {
            read().bind(current => {
              current
              .prepare_published_run(lease, preparation, view, clock(), (
                bytes,
                nodes,
                depth,
              ) => access.fund_output(bytes, nodes, depth))
              .map(value => Some(value))
              .map_err(_ => ClientNodePublicationWriteIssue::OriginalChanged)
            })
          },
        },
        retention,
        policy_cid,
      ),
    )
  })
}
