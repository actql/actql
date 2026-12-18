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
  replaces : ClientNodeModelWaitingPredecessor?
}

///|
pub(all) struct ClientNodeModelWaitingPredecessor {
  previous_id : String
  store_binding : String
  lease : @publication_host.ClientModelResumeLease?
  source_read : (() -> ClientNodeTargetReadResume)?
  clock : () -> Int64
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
) -> (String, String, String, String, (String) -> Bool) {
  let invalid = node_effect_journal_error(
    "ClientModelWaitingCheckpointUnavailable",
  )
  let limit = @publication.private_evidence_plaintext_limit(
    storage.max_record_bytes,
  )
  let limits = @checkpoint.installed_checkpoint_wire_limits()
  guard (access.current)() &&
    @scalar.admit_utf8_length(input.body, limits.max_wire_bytes)
    is Ok(body_bytes) &&
    @scalar.admit_utf8_length(input.continuation, limit)
    is Ok(continuation_bytes) &&
    @publication.private_evidence_record_bytes(continuation_bytes)
    is Some(continuation_extent) &&
    (access.fund_nested)(
      body_bytes,
      Int32::min(body_bytes, limits.max_nodes),
      limits.max_depth,
    ) &&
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
  fn prepare_waiting(
    read : ClientNodePublicationRead,
    reader : @node_sqlite.SqliteRecordLoan,
    before : @publication_host.ClientJournalPhysicalRow,
  ) -> (
    @publication_host.ClientCheckpointWaitingProjection,
    String?,
    @publication_host.ClientJournalPhysicalWritePlan,
  )? {
    let decode = stage => {
      client_fund_node_run_journal_decode(stage, access.fund_run)
    }
    let output = (bytes, nodes, depth) => {
      access.fund_output(bytes, nodes, depth)
    }
    match input.replaces {
      None => {
        guard @publication_host.prepare_client_model_waiting_checkpoint_write(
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
            decode,
            access.fund_nested,
            () => {
              (access.fund_nested)(
                body_bytes,
                Int32::min(body_bytes, limits.max_nodes),
                limits.max_depth,
              )
            },
            output,
            authorization=Some(authorization),
          )
          is Ok(waiting) else {
          return None
        }
        let (guarded, mutations) = @publication_host.client_model_waiting_checkpoint_storage(
          waiting,
        )
        Some(
          (
            waiting.projection(),
            waiting.publication_binding(),
            {
              guards: [guarded],
              mutations: FixedArray::from_array(mutations),
              exact_replacement: None,
            },
          ),
        )
      }
      Some(replaces) => {
        let (claim, previous_binding, next_binding) = match
          (replaces.lease, replaces.source_read) {
          (Some(lease), None) => (lease.claim, binding, None)
          (None, Some(source_read)) => {
            let opened = source_read()
            guard opened.input.checkpoint_id == replaces.previous_id &&
              opened.input.scope.store_binding == replaces.store_binding &&
              @publication_host.client_request_identity_relation(
                opened.original.request,
                input.request,
              ) ==
              @publication_host.SameRequest &&
              @publication.publication_contract_identity(
                opened.original.definition,
              ) ==
              @publication.publication_contract_identity(input.definition) &&
              opened.source_capture_current(
                reader,
                access.current,
                (replaces.clock)(),
              ) else {
              return None
            }
            (opened.input.claim, opened.input.resume_binding, Some(binding))
          }
          _ => return None
        }
        let key = @publication_host.client_checkpoint_locator_key(
          @publication_host.client_request_authority_scope_cid(input.request),
          replaces.previous_id,
        )
        guard @checkpoint.bind_model_checkpoint(
            checkpoint,
            input.scope,
            input.review,
          )
          is Ok(_) &&
          read.point(
            "client_checkpoint_id_index",
            key,
            @publication_host.CLIENT_CHECKPOINT_LOCATOR_BYTES.to_int64(),
          )
          is Ok(Some(locator)) &&
          @publication_host.prepare_client_checkpoint_replacement(
            before,
            locator,
            claim,
            previous_binding,
            replaces.store_binding,
            (replaces.clock)(),
            checkpoint,
            input.at,
            access.fund_nested,
            decode,
            effect_authorization=Some(authorization),
            model_lease=replaces.lease,
            next_binding~,
          )
          is Ok(waiting) &&
          waiting.write_plan((replaces.clock)()) is Ok(plan) else {
          return None
        }
        Some(
          (
            @publication_host.client_checkpoint_waiting_projection(waiting.next),
            Some(replaces.store_binding),
            plan,
          ),
        )
      }
    }
  }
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
        prepare_waiting(read, rows.record_reader(), before)
        is Some((projection, binding, plan)) &&
        reserve_node_checkpoint_evidence(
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
      let write = {
        ..plan,
        mutations: FixedArray::from_array(
          Array::from_iter(plan.mutations.iter()) + holdings,
        ),
      }
      committed = Some((projection, binding, write))
      Some(write)
    },
    () => access.assert_current(),
  )
  require_node_effect_journal_commit(
    outcome, "ClientModelWaitingCheckpointCommitUnknown",
  )
  let (projection, publication_binding, write) = committed.unwrap()
  let (checkpoint_cid, checkpoint_id, state) = projection
  (
    checkpoint_cid,
    checkpoint_id,
    state.run_id,
    state.wire,
    at => {
      if journal.read((rows, _) => {
          access.assert_current()
          let reader = rows.record_reader()
          write.matches_successor((namespace_name, key, revision, body) => {
            reader.matches(namespace_name, key, Some({ revision, body, }))
          })
        })
        is Ok(true) {
        return true
      }
      guard publication_binding is Some(store_binding) &&
        @publication.run_definition_namespace(input.definition)
        is Some(namespace_id) else {
        return false
      }
      let scope = {
        namespace_id,
        authority_scope_cid: @publication_host.client_request_authority_scope_cid(
          input.request,
        ),
        store_binding,
      }
      client_close_node_waiting_checkpoint(
        journal,
        {
          scope,
          checkpoint_id,
          checkpoint_cid,
          run_definition_cid: @publication.publication_contract_identity(
            input.definition,
          ),
        },
        at,
        true,
        access,
      )
      is Ok((true, _))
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
    @publication_host.client_checkpoint_review_parts(plaintext)
    is Some((held_id, review)) &&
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
            peak => access.fund_saved_task(peak),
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
  effect : @publication_host.ClientEffectResumeSubmission?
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
    effect: preparation.effect,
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
  now : () -> String,
  providers : FixedArray[@publication_host.ClientModelProviderSelection],
  provider_invalidated : () -> Unit,
  provider_unavailable : () -> Unit,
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
        let scope = @checkpoint.model_invocation_grant_scope(approved.grant)
        let reader = rows.record_reader()
        let existing = () => {
          // Entries advance from ordinal zero under the same scope reservation.
          let key = @model.model_call_entry_journal_ordinal_key(scope, 0)
          !reader.matches(key.namespace_name, key.key, None)
        }
        let unresolved = () => {
          match
            observe_node_model_resume_unknown(reader, scope, access.fund_body) {
            Ok(value) => value
            Err(_) => {
              @node_journal.abort_write(invalid)
              panic()
            }
          }
        }
        guard original.prepare_resume(
            approved.grant,
            installed,
            claimant,
            lease_ms,
            now(),
            existing,
            unresolved,
            providers,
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
  })
  .map_err(cause => ClientNodeEffectResolutionIssue::Commit(cause))
  .bind(claim => {
    match claim {
      @publication_host.ModelClaimedForStop(lease) =>
        finish_node_model_resume_stop(
          journal,
          target,
          lease,
          approved.grant,
          now,
          access,
          RecoveryUnknown,
        ).map(_ => @publication_host.ModelClaimCompleted)
      @publication_host.ModelClaimProviderInvalidated => {
        provider_invalidated()
        Ok(claim)
      }
      @publication_host.ModelClaimProviderUnavailable => {
        provider_unavailable()
        Ok(claim)
      }
      _ => Ok(claim)
    }
  })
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
#export_name("clientCloseNodeWaitingCheckpoint")
pub fn client_close_node_waiting_checkpoint(
  journal : @node_journal.Journal,
  target : ClientNodeCheckpointResumeTarget,
  at : String,
  physical_stop_confirmed : Bool,
  access : ClientNodeEffectJournalAccess,
) -> Result[(Bool, Bool), ClientNodeEffectResolutionIssue] {
  let selected = journal
    .read_snapshot(rows => {
      access.assert_current()
      read_node_configured_checkpoint(
        rows,
        target.scope,
        target.checkpoint_id,
        access,
        close_cancelled_model=true,
      ).bind(value => {
        match value {
          Some(waiting) => {
            guard waiting.waiting_original() is Some((run, checkpoint, _)) else {
              return Ok(None)
            }
            guard checkpoint.artifact.checkpoint_cid == target.checkpoint_cid &&
              @publication.publication_contract_identity(run.definition) ==
              target.run_definition_cid else {
              return Err(Changed)
            }
            waiting
            .prepare_exit(
              at,
              physical_stop_confirmed,
              stage => {
                client_fund_node_run_journal_decode(stage, access.fund_run)
              },
              (bytes, nodes, depth) => access.fund_output(bytes, nodes, depth),
            )
            .map(exit => {
              exit.map(pair => {
                (
                  pair.0,
                  pair.1,
                  checkpoint.artifact.checkpoint.kind ==
                  @checkpoint.ModelInvocation,
                  if !run.cancellation_requested() &&
                    @checkpoint.checkpoint_expired_at(checkpoint.artifact, at) ==
                    Ok(true) {
                    Some(checkpoint.artifact)
                  } else {
                    None
                  },
                )
              })
            })
            .map_err(_ => Changed)
          }
          _ => Ok(None)
        }
      })
    })
    .map_err(cause => Loan(cause))
    .bind(value => value)
  selected.bind(expiry => {
    guard expiry is Some((plan, pending, closed_model, expired_review)) else {
      return Ok((false, false))
    }
    @node_journal.attempt(() => {
      let outcome = journal.commit_run_write(
        rows => {
          Some(
            match expired_review {
              Some(checkpoint) =>
                retire_expired_node_checkpoint_review(
                  rows, checkpoint, plan, access,
                )
              None => plan
            },
          )
        },
        () => access.assert_current(),
        retire=Some(pending),
      )
      match outcome {
        Conflict(_) => (false, false)
        _ => {
          require_node_effect_journal_commit(
            outcome, "CheckpointExitCommitUnknown",
          )
          (true, closed_model)
        }
      }
    }).map_err(cause => Commit(cause))
  })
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
pub struct ClientNodeRestoredModelInput {
  scope_cid : String
  receipt : @publication_host.ClientModelCapturedInputReceipt
  body : Bytes
  send_mask : FixedArray[Bool]
}

///|
pub struct ClientNodeModelResumeInputs {
  active_send_mask : FixedArray[Bool]
  others : FixedArray[ClientNodeRestoredModelInput]
}

///|
/// The current approval selects the same Run's captured scopes. Other
/// retained scopes supply input and saved calls, with no inherited grant.
#export_name("clientReadNodeModelResumeInputs")
pub fn client_read_node_model_resume_inputs(
  journal : @node_journal.Journal,
  active : ClientNodeApprovedModelInput,
  access : ClientNodeEffectJournalAccess,
  storage : ClientNodeModelEvidenceStorage,
) -> Result[ClientNodeModelResumeInputs, ClientNodeEffectResolutionIssue] {
  let active_scope = @checkpoint.model_invocation_grant_scope(active.grant)
  let active_cid = @publication.model_invocation_scope_cid(active_scope)
  let receipt = active.receipt
  journal
  .read_snapshot(rows => {
    access.assert_current()
    let reader = rows.record_reader()
    guard node_model_scope_index_point(
        reader,
        receipt.run_definition_cid,
        access.fund_body,
      )
      is Ok(Some(index)) &&
      @model.read_model_scope_index(index.revision, index.body) is Some(scopes) &&
      scopes.any(item => {
        item.scope_cid == active_cid && item.input_cid == receipt.cid
      }) else {
      return Err(Changed)
    }
    let saved = []
    for item in scopes {
      if item.scope_cid == active_cid {
        continue
      }
      let original = { ..receipt, cid: item.input_cid, }
      guard original.aad() is Some(aad) &&
        read_node_model_captured_input_original(
          rows,
          original,
          aad,
          storage,
          storage.fund,
        )
        is Some(body) else {
        return Err(Changed)
      }
      guard node_admit_captured_resume_scope(body, item.scope_cid, receipt)
        is Some(scope) else {
        return Err(Changed)
      }
      let send_mask = match node_model_resume_send_mask(reader, scope, access) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      saved.push({
        scope_cid: item.scope_cid,
        receipt: original,
        body,
        send_mask,
      })
    }
    node_model_resume_send_mask(reader, active_scope, access).map(active_send_mask => {
      active_send_mask,
      others: FixedArray::from_array(saved),
    })
  })
  .map_err(cause => Loan(cause))
  .bind(result => result)
}

///|
fn node_admit_captured_resume_scope(
  body : Bytes,
  scope_cid : String,
  receipt : @publication_host.ClientModelCapturedInputReceipt,
) -> @publication.BoundModelInvocationScope? {
  let scope = @checkpoint.read_captured_model_scope(
    @json.parse(@utf8.decode(body), reject_duplicate_keys=true),
    scope_cid,
  ) catch {
    _ => return None
  }
  let (run_id, definition_cid, _) = @publication.model_invocation_scope_run(
    scope,
  )
  if run_id == receipt.run_id && definition_cid == receipt.run_definition_cid {
    Some(scope)
  } else {
    None
  }
}

///|
pub struct ClientNodeModelReplayOriginal {
  providers : FixedArray[@publication_host.ClientModelProviderSelection]
}

///|
/// Reopen just the Model scopes retained by this same accepted Run. Keep the
/// existing encrypted originals and their identity checks on this side.
#export_name("clientReadNodeModelReplayOriginal")
pub fn client_read_node_model_replay_original(
  rows : @node_journal.ReadRows,
  saved : @publication_host.ClientLocalSavedRunOriginal,
  storage : ClientNodeModelEvidenceStorage,
  unavailable : () -> Unit,
) -> Result[ClientNodeModelReplayOriginal?, ClientNodeEffectResolutionIssue] {
  let (_, run) = saved.run()
  let definition_cid = @publication.publication_contract_identity(
    run.definition,
  )
  guard @publication.run_definition_run_id(run.definition) is Ok(run_id) else {
    return Err(Changed)
  }
  let reader = rows.record_reader()
  match node_model_scope_index_point(reader, definition_cid, storage.fund) {
    Ok(None) => Ok(None)
    Err(_) => Err(Changed)
    Ok(Some(index)) => {
      guard @model.read_model_scope_index(index.revision, index.body)
        is Some(entries) else {
        return Err(Changed)
      }
      let providers = []
      for entry in entries {
        let receipt : @publication_host.ClientModelCapturedInputReceipt = {
          owner_id: "model-" + run_id,
          cid: entry.input_cid,
          run_id,
          run_definition_cid: definition_cid,
        }
        guard receipt.aad() is Some(aad) else { return Err(Changed) }
        guard read_node_model_captured_input_original(
            rows,
            receipt,
            aad,
            storage,
            storage.fund,
          )
          is Some(body) else {
          if reader.matches(
              model_evidence_namespace,
              model_captured_input_key(definition_cid, entry.input_cid),
              None,
            ) {
            unavailable()
          }
          return Err(Changed)
        }
        guard node_admit_captured_resume_scope(body, entry.scope_cid, receipt)
          is Some(scope) else {
          return Err(Changed)
        }
        providers.push(@publication_host.client_model_provider_selection(scope))
      }
      Ok(Some({ providers: FixedArray::from_array(providers), }))
    }
  }
}

///|
#export_name("clientCheckNodeModelReplayProviders")
pub fn client_check_node_model_replay_providers(
  original : ClientNodeModelReplayOriginal,
  selected : FixedArray[@publication_host.ClientModelProviderSelection],
  changed : () -> Unit,
  unavailable : () -> Unit,
) -> Unit {
  for provider in original.providers {
    match @publication_host.client_model_provider_replay(provider, selected) {
      @publication_host.ProviderUnchanged => ()
      @publication_host.ProviderChanged => {
        changed()
        return
      }
      @publication_host.ProviderUnavailable => {
        unavailable()
        return
      }
    }
  }
}

///|
fn node_model_resume_send_mask(
  read : @node_sqlite.SqliteRecordLoan,
  scope : @publication.BoundModelInvocationScope,
  access : ClientNodeEffectJournalAccess,
) -> Result[FixedArray[Bool], ClientNodeEffectResolutionIssue] {
  let count = @publication.model_invocation_scope_slots(scope).length()
  access
  .fund_output(count, count + 1, 2)
  .map_err(_ => Capacity)
  .map(_ => {
    FixedArray::makei(count, slot => {
      let key = @model.model_call_entry_journal_ordinal_key(scope, slot)
      read.matches(key.namespace_name, key.key, None)
    })
  })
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
fn observe_node_model_resume_unknown(
  reader : @node_sqlite.SqliteRecordLoan,
  scope : @publication.BoundModelInvocationScope,
  fund : (Int64) -> Bool,
) -> Result[Bool, @model.ModelCallEntryJournalIssue] {
  let mut unresolved = false
  for slot in 0..<@publication.model_invocation_scope_slots(scope).length() {
    match observe_node_model_call_records(reader, scope, slot, fund) {
      Ok(Some(false)) => unresolved = true
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
  }
  Ok(unresolved)
}

///|
priv enum NodeModelResumeStop {
  PhysicalStopped
  RecoveryUnknown
}

///|
#export_name("clientFinishNodeModelResumeStop")
pub fn client_finish_node_model_resume_stop(
  journal : @node_journal.Journal,
  target : ClientNodeCheckpointResumeTarget,
  lease : @publication_host.ClientModelResumeLease,
  grant : @checkpoint.ModelInvocationGrant,
  at : String,
  access : ClientNodeEffectJournalAccess,
) -> Result[Unit, ClientNodeEffectResolutionIssue] {
  finish_node_model_resume_stop(
    journal,
    target,
    lease,
    grant,
    () => at,
    access,
    PhysicalStopped,
  )
}

///|
fn finish_node_model_resume_stop(
  journal : @node_journal.Journal,
  target : ClientNodeCheckpointResumeTarget,
  lease : @publication_host.ClientModelResumeLease,
  grant : @checkpoint.ModelInvocationGrant,
  now : () -> String,
  access : ClientNodeEffectJournalAccess,
  mode : NodeModelResumeStop,
) -> Result[Unit, ClientNodeEffectResolutionIssue] {
  let unavailable = node_effect_journal_error(
    "ClientModelResumeStopUnavailable",
  )
  @node_journal.attempt(() => {
    let outcome = journal.commit_run_write(
      rows => {
        access.assert_current()
        guard read_node_configured_checkpoint(
            delivery_read_loan(rows),
            target.scope,
            target.checkpoint_id,
            access,
          )
          is Ok(Some(ClosedModelReview(original))) &&
          original.checkpoint.artifact.checkpoint_cid == target.checkpoint_cid else {
          @node_journal.abort_write(unavailable)
          return None
        }
        let scope = @checkpoint.model_invocation_grant_scope(grant)
        let reader = rows.record_reader()
        guard @publication.model_invocation_scope_cid(scope) ==
          original.checkpoint.artifact.checkpoint.required_artifact_cid else {
          @node_journal.abort_write(unavailable)
          return None
        }
        guard observe_node_model_resume_unknown(reader, scope, access.fund_body)
          is Ok(unresolved) else {
          @node_journal.abort_write(unavailable)
          return None
        }
        // Restart owns the new fence, but has no acknowledgement of an old
        // physical stop. It can retain only the unresolved outcome.
        if mode is RecoveryUnknown && !unresolved {
          return None
        }
        match
          original.prepare_resume_stop(
            lease,
            now(),
            unresolved,
            node_checkpoint_reader(reader, access),
            Commit(unavailable),
            (bytes, nodes, depth) => access.fund_output(bytes, nodes, depth),
          ) {
          Ok(plan) => plan
          Err(_) => {
            @node_journal.abort_write(unavailable)
            None
          }
        }
      },
      () => access.assert_current(),
    )
    require_node_effect_journal_commit(outcome, "ClientModelResumeStopUnknown")
  }).map_err(cause => Commit(cause))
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

///|
pub(all) struct ClientNodeModelEffectReplacement {
  target : ClientNodeCheckpointResumeTarget
  lease : @publication_host.ClientModelResumeLease
  binding : @checkpoint.ResumeBinding
}

///|
#export_name("clientBindNodeModelEffectCapture")
pub fn client_bind_node_model_effect_capture(
  journal : @node_journal.Journal,
  target : ClientNodeCheckpointResumeTarget,
  lease : @publication_host.ClientModelResumeLease,
  approved : ClientNodeApprovedModelInput,
  restored : @publication_host.ClientEffectRunMaterials,
  selected : @publication_host.ClientLocalNodeValuesPublicationBinding,
  policy : @publication_host.ClientLocalNodeValuesInstalledPolicy,
  access : ClientNodeEffectJournalAccess,
  clock : () -> Int64,
) -> Result[
  (
    @publication_host.ClientEffectCaptureOriginal,
    ClientNodeModelEffectReplacement,
  ),
  ClientNodeEffectResolutionIssue,
] {
  journal
  .read_snapshot(rows => {
    access.assert_current()
    guard read_node_configured_checkpoint(
        rows,
        target.scope,
        target.checkpoint_id,
        access,
      )
      is Ok(Some(ClosedModelReview(original))) &&
      original.checkpoint.artifact.checkpoint_cid == target.checkpoint_cid &&
      original.effect_capture_original(
        lease,
        clock(),
        approved.preparation,
        restored,
        selected,
        policy,
      )
      is Some(capture) else {
      return Err(Changed)
    }
    Ok((capture, { target, lease, binding: original.checkpoint.binding, }))
  })
  .map_err(cause => Loan(cause))
  .bind(result => result)
}
