///|
/// Borrow the submitted Effect's current AQLB Write. The same installed
/// Run owner seals the candidates, then the Journal reports the original
/// commit or verifies its complete successors on an uncertain reply.
#export_name("clientCommitNodeEffectFirstWrite")
pub fn client_commit_node_effect_first_write(
  journal : @node_journal.Journal,
  owner : @client_local_host.ClientInstalledManagedRun,
  materials : @publication_host.ClientEffectJournalMaterials,
  intent : @publication_host.ClientSubmittedIntent,
  select_submission : (@node_journal.WriteRows) -> @publication_host.ClientLocalNodeValuesSubmission,
  policy : @publication_host.ClientLocalNodeValuesInstalledPolicy,
  publisher : @publication_host.ClientLocalNodeValuesPublicationBinding,
  started_at : Double,
  request_observed_at : String,
  max_records : Int32,
  fund_body : (Int64) -> Bool,
  fund_candidate : (Int64, Int64) -> Bool,
  fund_encoding : (Int32, Int32, Int32) -> Bool,
  assert_current : () -> Unit,
) -> (ClientNodePendingStart, String) {
  let mut candidate = None
  let outcome = journal.commit_run_write(
    rows => {
      let submitted = select_submission(rows)
      let records = rows.record_reader()
      let (pending, admission_wire, plan) = match
        @client_local_host.prepare_installed_node_effect_first_write(
          owner,
          materials,
          intent,
          submitted,
          policy,
          publisher,
          started_at,
          request_observed_at,
          max_records,
          point => {
            let { key: { namespace_name, key, }, max_body_bytes, } = point
            records
            .read(namespace_name, key, max_body_bytes, fund_body)
            .map(value => {
              value.map(row => { key, revision: row.revision, body: row.body, })
            })
          },
          fund_candidate,
          (bytes, nodes, depth) => {
            if fund_encoding(bytes, nodes, depth) {
              Ok(())
            } else {
              Err(@publication_host.CapacityExceeded)
            }
          },
          @node_sqlite.PointChanged,
        ) {
        Ok(selected) => selected
        Err(issue) => {
          @node_journal.abort_write(
            node_effect_journal_error(
              match issue {
                @publication_host.RequestCancelled => "ClientRequestCancelled"
                @publication_host.CapacityExceeded
                | @publication_host.Encoding(@publication_host.CapacityExceeded) =>
                  "ClientEffectRunJournalCapacityUnavailable"
                _ => "ClientEffectRunJournalOriginalUnavailable"
              },
            ),
          )
          panic()
        }
      }
      candidate = node_values_pending_start(pending).map(selected => {
        (selected, admission_wire)
      })
      if candidate is None {
        @node_journal.abort_write(
          node_effect_journal_error("ClientEffectRunJournalOriginalUnavailable"),
        )
      }
      plan
    },
    assert_current,
  )
  require_node_effect_journal_commit(
    outcome, "ClientEffectRunJournalCommitUnknown",
  )
  candidate.unwrap()
}

///|
/// Commit the original waiting Run and indexes from the acknowledged physical
/// claim. The common plan guards the exact Run, and this loan also guards its
/// execution receipt, without copying the original Run out of SQLite again.
#export_name("clientCommitNodeEffectWaiting")
pub fn client_commit_node_effect_waiting(
  journal : @node_journal.Journal,
  claim : ClientNodeValuesPhysicalClaim,
  checkpoint_body : String,
  resume_binding : @checkpoint.ResumeBinding,
  at : String,
  fund_run : ClientNodeJournalDecodeFunding,
  fund_checkpoint : (Int32, Int32, Int32) -> Bool,
  fund_encoding : (Int32, Int32, Int32, Int32) -> Bool,
  assert_current : () -> Unit,
  effect_authorization : String,
) -> (String, String, String, String) {
  let (key, body) = @publication_host.client_local_node_values_execution_owner_row(
    claim.receipt,
  )
  let mut receipt = None
  let outcome = journal.commit_run_write(
    _ => {
      let (checkpoint, approval) = match
        @publication_host.admit_client_effect_checkpoint_gate(
          checkpoint_body, effect_authorization, fund_checkpoint,
        ) {
        Ok(gate) => gate
        Err(issue) => {
          let code = match issue {
            @publication_host.Encoding(@publication_host.CapacityExceeded) =>
              "ClientEffectRunJournalCapacityUnavailable"
            _ => "InvalidCheckpoint"
          }
          @node_journal.abort_write(node_effect_journal_error(code))
          panic()
        }
      }
      let step = match
        claim.step.prepare_effect_waiting(
          checkpoint,
          resume_binding,
          at,
          effect_authorization=Some(approval),
          before_decode=Some(stage => {
            client_fund_node_run_journal_decode(stage, fund_run)
          }),
          before_encode=Some((bytes, nodes, depth, held) => {
            if fund_encoding(bytes, nodes, depth, held) {
              Ok(())
            } else {
              Err(@publication_host.CapacityExceeded)
            }
          }),
        ) {
        Ok(step) => step
        Err(issue) => {
          @node_journal.abort_write(
            node_effect_journal_error(
              match issue {
                @publication_host.Encoding(@publication_host.CapacityExceeded) =>
                  "ClientEffectRunJournalCapacityUnavailable"
                _ => "ClientEffectRunJournalOriginalUnavailable"
              },
            ),
          )
          panic()
        }
      }
      let plan = step.write_plan()
      let execution : @publication_host.ClientJournalPhysicalExactRow = {
        namespace_name: key.namespace_name,
        row: { key: key.key, revision: 0L, body, },
      }
      let (checkpoint_cid, checkpoint_id, state) = step.receipt()
      receipt = Some((checkpoint_cid, checkpoint_id, state.run_id, state.wire))
      { ..plan, guards: [plan.guards[0], execution], }
    },
    assert_current,
  )
  require_node_effect_journal_commit(
    outcome, "ClientEffectCheckpointCommitUnknown",
  )
  receipt.unwrap()
}

///|
pub(all) struct ClientNodeEffectResolutionInput {
  namespace_id : String
  authority_scope_cid : String
  store_binding : String
  resume_binding : @checkpoint.ResumeBinding
  checkpoint_cid : String
  resolution_wire : String
  approval_evidence_wire : String
  at : String
}

///|
pub(all) enum ClientNodeEffectResolutionIssue {
  Loan(@node_journal.HostError)
  Commit(@node_journal.HostError)
  Read(ClientNodePublicationIssue)
  Decode(@publication_host.ClientJournalDecodingIssue)
  Resolution(@publication_host.ClientEffectResolutionOriginalIssue)
  NotFound
  Changed
  Capacity
}

///|
/// Join the signed target, waiting Run and original reviewer authority on
/// one Journal Read. The caller binds the physical verifier before signing.
fn client_prepare_node_effect_resolution(
  journal : @node_journal.Journal,
  input : ClientNodeEffectResolutionInput,
  services : ClientNodeEffectResolutionServices,
  limits : @checkpoint.WireLimits,
) -> Result[
  @publication_host.ClientEffectResolutionAttestationOriginal,
  ClientNodeEffectResolutionIssue,
] {
  let { current, fund_body, fund_run, fund_nested, select_reviewer, verify, .. } = services
  @publication_host.prepare_client_configured_effect_resolution(
    input.checkpoint_cid,
    input.resolution_wire,
    if input.approval_evidence_wire.is_empty() {
      None
    } else {
      Some(input.approval_evidence_wire)
    },
    input.at,
    current,
    limits,
    fund_nested,
    select_reviewer,
    id => {
      journal
      .read_snapshot(rows => {
        let records = client_bind_node_publication_read(
          rows.record_reader(),
          fund_body,
          None,
        )
        let bound = @publication_host.CLIENT_RUN_JOURNAL_BODY_BYTES.to_int64()
        fn read(namespace_name, key) {
          records
          .point(namespace_name, key, bound)
          .map_err(issue => Read(issue))
        }
        let key = @publication_host.client_checkpoint_locator_key(
          input.authority_scope_cid,
          id,
        )
        read("client_checkpoint_id_index", key).bind(value => {
          guard value is Some(locator) else { return Err(NotFound) }
          @publication_host.read_client_effect_checkpoint_original(
            input.namespace_id,
            input.authority_scope_cid,
            input.store_binding,
            locator,
            (namespace_name, requested) => {
              if namespace_name == "client_checkpoint_id_index" &&
                requested == key {
                Ok(Some(locator))
              } else {
                read(namespace_name, requested)
              }
            },
            row => {
              @publication_host.decode_client_run_journal_row_with_observation_originals(
                row.body,
                before_construction=Some(stage => {
                  client_fund_node_run_journal_decode(stage, fund_run)
                }),
              )
              .map(value => value.0)
              .map_err(issue => Decode(issue))
            },
            Changed,
            (bytes, nodes, depth) => {
              if fund_nested(bytes, nodes, depth) {
                Ok(())
              } else {
                Err(Capacity)
              }
            },
            resume_binding=Some(input.resume_binding),
          ).bind(original => {
            match original {
              Some(selected) => Ok(selected)
              None => Err(NotFound)
            }
          })
        })
      })
      .map_err(cause => Loan(cause))
      .bind(result => result)
    },
    issue => Resolution(issue),
  ).bind(proof => {
    proof.verified(current, verify).map_err(issue => Resolution(issue))
  })
}

///|
pub(all) struct ClientNodeEffectHostAttestation {
  hostKeyId : String
  signature : String
}

///|
/// The Host signs outside SQLite. One original Write applies the answer and
/// removes its pending index entry. An uncertain COMMIT confirms both changes.
fn client_commit_node_effect_resolution(
  journal : @node_journal.Journal,
  original : @publication_host.ClientEffectResolutionAttestationOriginal,
  services : ClientNodeEffectResolutionServices,
  limits : @checkpoint.WireLimits,
) -> @publication_host.ClientEffectResolutionJournalDecision {
  let { current, attest, clock, fund_run, fund_nested, .. } = services
  fn assert_current() {
    if !current() {
      @node_journal.abort_write(
        node_effect_journal_error("CheckpointAuthorityChanged"),
      )
    }
  }
  let pending = match original.configured_pending_order() {
    Ok(value) => value
    Err(_) => {
      @node_journal.abort_write(node_effect_journal_error("InvalidResolution"))
      panic()
    }
  }
  assert_current()
  let { hostKeyId, signature, } = attest(original.attestation_preimage())
  let mut decided = None
  let outcome = journal.commit_run_write(
    _ => {
      match
        original.prepare_configured_journal_decision(
          hostKeyId,
          signature,
          clock(),
          limits,
          stage => client_fund_node_run_journal_decode(stage, fund_run),
          (bytes, nodes, depth) => {
            if fund_nested(bytes, nodes, depth) {
              Ok(())
            } else {
              Err(@publication_host.CapacityExceeded)
            }
          },
        ) {
        Ok((answer, plan)) => {
          decided = Some(answer)
          plan
        }
        Err(_) => {
          @node_journal.abort_write(
            node_effect_journal_error("InvalidResolution"),
          )
          panic()
        }
      }
    },
    assert_current,
    retire=Some(pending),
  )
  require_node_effect_journal_commit(
    outcome, "CheckpointResolutionCommitUnknown",
  )
  match decided.unwrap() {
    @publication_host.AnswerDecision(decision) => decision
    @publication_host.CloseExpiredCheckpoint => {
      @node_journal.abort_write(node_effect_journal_error("CheckpointExpired"))
      panic()
    }
  }
}

///|
pub(all) struct ClientNodeEffectResolutionServices {
  current : () -> Bool
  fund_body : (Int64) -> Bool
  fund_run : ClientNodeJournalDecodeFunding
  fund_nested : (Int32, Int32, Int32) -> Bool
  select_reviewer : (String, String) -> @publication_host.ClientEffectResolutionReviewer?
  verify : (String, String, String) -> Bool
  attest : (String) -> ClientNodeEffectHostAttestation
  clock : () -> String
}

///|
pub(all) enum ClientNodeEffectResolutionReply {
  ResolvedEffect(@publication_host.ClientEffectResolutionJournalDecision)
  DuplicateEffect(@checkpoint.ResolutionDecision, String, String)
}

///|
/// The proof and the Write stay on the same installed Journal.
#export_name("clientSubmitNodeEffectResolution")
pub fn client_submit_node_effect_resolution(
  journal : @node_journal.Journal,
  input : ClientNodeEffectResolutionInput,
  services : ClientNodeEffectResolutionServices,
  limits : @checkpoint.WireLimits,
) -> Result[ClientNodeEffectResolutionReply, ClientNodeEffectResolutionIssue] {
  client_prepare_node_effect_resolution(journal, input, services, limits).bind(original => {
    match original.closed_answer() {
      Some(@publication_host.RepeatAnswer(decision, checkpoint, resolution)) =>
        Ok(DuplicateEffect(decision, checkpoint, resolution))
      Some(@publication_host.ConflictingAnswer) =>
        Err(Commit(node_effect_journal_error("CheckpointResolutionConflict")))
      Some(@publication_host.ExpiredAnswer) =>
        Err(Commit(node_effect_journal_error("CheckpointExpired")))
      None =>
        @node_journal.attempt(() => {
          ResolvedEffect(
            client_commit_node_effect_resolution(
              journal, original, services, limits,
            ),
          )
        }).map_err(cause => Commit(cause))
    }
  })
}

///|
fn require_node_effect_journal_commit(
  outcome : @publication_host.ClientJournalCommitObservation[
    @publication_host.ClientJournalOriginalDataStamp,
    @node_journal.HostError,
    @node_journal.HostError,
    @node_journal.HostError,
  ],
  unknown : String,
) -> Unit {
  match outcome {
    @publication_host.Committed(_) => ()
    @publication_host.Conflict(cause)
    | @publication_host.DefinitelyNotCommitted(cause)
    | @publication_host.Unavailable(cause)
    | @publication_host.OutcomeUnknown(_, Some(cause)) =>
      @node_journal.abort_write(cause)
    @publication_host.OutcomeUnknown(_, None) =>
      @node_journal.abort_write(node_effect_journal_error(unknown))
  }
}

///|
extern "js" fn node_effect_journal_error(
  code : String,
) -> @node_journal.HostError = "(code) => Object.assign(new Error(code), { code })"
