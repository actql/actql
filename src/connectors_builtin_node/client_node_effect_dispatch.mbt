///|
pub(all) enum ClientNodeEffectDispatch {
  DispatchAcknowledged(@effect.EffectLedgerEntry)
  DispatchRetained(@effect.EffectLedgerEntry)
}

///|
/// Claim an Effect row in the installed Run's Journal. A recovered COMMIT
/// proves the durable original but supplies no fresh send authority.
#export_name("clientCommitNodeEffectDispatch")
pub fn client_commit_node_effect_dispatch(
  journal : @node_journal.Journal,
  input : ClientNodeEffectResumeAdmissionInput,
  locator : @effect.LogicalItemLocator,
  key : @effect.EffectDispatchKey,
  basis : @effect.EffectLedgerBasis,
  access : ClientNodeEffectJournalAccess,
  clock : () -> Int64,
) -> Result[ClientNodeEffectDispatch, ClientNodeEffectResolutionIssue] {
  commit_node_effect_write_original(
    journal,
    input,
    access,
    IssueDispatch(clock),
    (original, records) => {
      original
      .prepare_dispatch_write(
        locator,
        key,
        basis,
        (namespace_name, key, bound) => {
          records.point(namespace_name, key, bound)
        },
        (bytes, nodes, depth) => access.fund_output(bytes, nodes, depth),
      )
      .map_err(issue => ClientNodeEffectResolutionIssue::Dispatch(issue))
      .map(decision => {
        match decision {
          @publication_host.AppendEffectDispatch(plan, entry) =>
            (DispatchAcknowledged(entry), Some(plan))
          @publication_host.RetainEffectDispatch(entry) =>
            (DispatchRetained(entry), None)
        }
      })
    },
  )
}

///|
pub(all) enum ClientNodeEffectDispatchBatch {
  DispatchBatchAcknowledged(
    FixedArray[@effect.EffectLedgerEntry],
    FixedArray[@effect.EffectRowAction],
  )
  DispatchBatchRetained(FixedArray[@effect.EffectRowAction])
}

///|
#export_name("clientCommitNodeEffectDispatchBatch")
pub fn client_commit_node_effect_dispatch_batch(
  journal : @node_journal.Journal,
  input : ClientNodeEffectResumeAdmissionInput,
  claims : FixedArray[@publication_host.ClientEffectDispatchClaim],
  access : ClientNodeEffectJournalAccess,
  clock : () -> Int64,
) -> Result[ClientNodeEffectDispatchBatch, ClientNodeEffectResolutionIssue] {
  commit_node_effect_write_original(
    journal,
    input,
    access,
    IssueDispatch(clock),
    (original, records) => {
      original
      .prepare_dispatch_batch_write(
        claims,
        (namespace_name, key, bound) => {
          records.point(namespace_name, key, bound)
        },
        (bytes, nodes, depth) => access.fund_output(bytes, nodes, depth),
      )
      .map_err(issue => ClientNodeEffectResolutionIssue::Dispatch(issue))
      .map(decision => {
        match decision {
          @publication_host.AppendEffectDispatchBatch(plan, entries, actions) =>
            (DispatchBatchAcknowledged(entries, actions), Some(plan))
          @publication_host.RetainEffectDispatchBatch(actions) =>
            (DispatchBatchRetained(actions), None)
        }
      })
    },
  )
}

///|
/// The transport supplies the exact acknowledged dispatches and its original
/// response. The Journal loan follows physical custody after the send.
#export_name("clientRecordNodeEffectDispatchBatchResponse")
pub fn client_record_node_effect_dispatch_batch_response(
  journal : @node_journal.Journal,
  input : ClientNodeEffectResumeAdmissionInput,
  dispatches : FixedArray[@effect.EffectLedgerEntry],
  credential_use_cid : String,
  status_code : Int32,
  body : Bytes,
  access : ClientNodeEffectJournalAccess,
) -> Result[Unit, ClientNodeEffectResolutionIssue] {
  commit_node_effect_write_original(journal, input, access, SaveResponse, (
    original,
    records,
  ) => {
    original
    .prepare_dispatch_batch_response(
      dispatches,
      credential_use_cid,
      status_code,
      body,
      (namespace_name, key, bound) => records.point(namespace_name, key, bound),
      (bytes, nodes, depth) => access.fund_output(bytes, nodes, depth),
    )
    .map(plan => ((), plan))
    .map_err(issue => ClientNodeEffectResolutionIssue::Dispatch(issue))
  })
}

///|
#export_name("clientRecordNodeEffectDispatchBatchUnknown")
pub fn client_record_node_effect_dispatch_batch_unknown(
  journal : @node_journal.Journal,
  input : ClientNodeEffectResumeAdmissionInput,
  dispatches : FixedArray[@effect.EffectLedgerEntry],
  access : ClientNodeEffectJournalAccess,
) -> Result[Unit, ClientNodeEffectResolutionIssue] {
  commit_node_effect_write_original(journal, input, access, SaveUnknown, (
    original,
    records,
  ) => {
    original
    .prepare_dispatch_batch_unknown(
      dispatches,
      (namespace_name, key, bound) => records.point(namespace_name, key, bound),
      (bytes, nodes, depth) => access.fund_output(bytes, nodes, depth),
    )
    .map(plan => ((), plan))
    .map_err(issue => ClientNodeEffectResolutionIssue::Dispatch(issue))
  })
}

///|
#export_name("clientRecordNodeEffectDispatchBatchOutcomes")
pub fn client_record_node_effect_dispatch_batch_outcomes(
  journal : @node_journal.Journal,
  input : ClientNodeEffectResumeAdmissionInput,
  preview : @publication.EffectPreviewIdentity,
  outcomes : FixedArray[@publication_host.ClientEffectDispatchOutcome],
  credential_use_cid : String,
  status_code : Int32,
  body : Bytes,
  access : ClientNodeEffectJournalAccess,
) -> Result[
  FixedArray[@effect.EffectLedgerEntry],
  ClientNodeEffectResolutionIssue,
] {
  commit_node_effect_write_original(journal, input, access, SaveOutcome, (
    original,
    records,
  ) => {
    original
    .prepare_dispatch_batch_outcomes(
      preview,
      outcomes,
      credential_use_cid,
      status_code,
      body,
      (namespace_name, key, bound) => records.point(namespace_name, key, bound),
      (bytes, nodes, depth) => access.fund_output(bytes, nodes, depth),
    )
    .map_err(issue => ClientNodeEffectResolutionIssue::Dispatch(issue))
  })
}

///|
#export_name("clientReadNodeEffectDispatchReceiptSet")
pub fn client_read_node_effect_dispatch_receipt_set(
  journal : @node_journal.Journal,
  input : ClientNodeEffectResumeAdmissionInput,
  preview : @publication.EffectPreviewIdentity,
  members : FixedArray[FixedArray[@publication_host.ClientEffectDispatchClaim]],
  access : ClientNodeEffectJournalAccess,
) -> Result[
  @publication_host.ClientEffectDispatchReceiptSet,
  ClientNodeEffectResolutionIssue,
] {
  journal
  .read_snapshot(rows => {
    access.assert_current()
    let loan = rows.record_reader()
    read_node_effect_resume_original(loan, input, access).bind(original => {
      let records = client_bind_node_publication_read(
        loan,
        access.fund_body,
        None,
      )
      original
      .read_dispatch_receipt_set(
        preview,
        members,
        (namespace_name, key, bound) => {
          records.point(namespace_name, key, bound)
        },
        (bytes, nodes, depth) => access.fund_output(bytes, nodes, depth),
      )
      .map_err(issue => Dispatch(issue))
    })
  })
  .map_err(cause => Loan(cause))
  .bind(value => value)
}

///|
pub(all) enum ClientNodeEffectBatchResponse {
  RecordedEffectBatch(FixedArray[@effect.EffectLedgerEntry], JsEffectSendValue)
  RetainedEffectBatch(FixedArray[@effect.EffectRowAction])
}

///|
#export_name("clientUseNodeEffectBatchResponse")
pub fn client_use_node_effect_batch_response(
  response : ClientNodeEffectBatchResponse,
  recorded : (FixedArray[@effect.EffectLedgerEntry], JsEffectSendValue) -> @js_async.Promise[
    Bool,
  ],
  retained : () -> @js_async.Promise[Bool],
) -> @js_async.Promise[Bool] {
  match response {
    RecordedEffectBatch(entries, response) => recorded(entries, response)
    RetainedEffectBatch(_) => retained()
  }
}

///|
/// Admit the same provider projection used by the existing route before
/// handing its outcome to the combined Journal's atomic write.
#export_name("clientNodeEffectProjectionIsTerminal")
pub fn client_node_effect_projection_is_terminal(
  kind : String,
  state : () -> String,
) -> Bool {
  match
    @effect.effect_response_has_terminal_outcome(
      effect_response_projection(kind),
      () => effect_outcome_state(state()),
    ) {
    Ok(terminal) => terminal
    Err(_) => {
      @node_journal.abort_write(
        node_effect_journal_error("InvalidInstalledRowEffectOutcome"),
      )
      panic()
    }
  }
}

///|
extern "js" fn request_node_effect_batch(
  send : () -> @js_async.Promise[JsEffectSendValue],
  fulfilled : (JsEffectSendValue) -> Unit,
  rejected : (@node_journal.HostError) -> Unit,
) -> @js_async.Promise[Unit] =
  #|(send, fulfilled, rejected) => Promise.resolve().then(send).then(fulfilled, rejected)

///|
extern "js" fn JsEffectSendValue::effect_credential_use(self : Self) -> String = "(observation) => observation.useCid"

///|
extern "js" fn JsEffectSendValue::effect_status(self : Self) -> Int32 = "(observation) => observation.statusCode"

///|
extern "js" fn JsEffectSendValue::effect_body(self : Self) -> Bytes = "(observation) => observation.body"

///|
/// Only an acknowledged fresh dispatch can call the provider. Recording the
/// original response or Unknown uses the same Store without a new send permit.
#export_name("clientDriveNodeEffectDispatchBatch")
pub fn client_drive_node_effect_dispatch_batch(
  journal : @node_journal.Journal,
  input : ClientNodeEffectResumeAdmissionInput,
  claims : FixedArray[@publication_host.ClientEffectDispatchClaim],
  dispatch_access : ClientNodeEffectJournalAccess,
  record_access : ClientNodeEffectJournalAccess,
  clock : () -> Int64,
  send : () -> @js_async.Promise[JsEffectSendValue],
) -> @js_async.Promise[
  Result[ClientNodeEffectBatchResponse, ClientNodeEffectResolutionIssue],
] {
  @js_async.Promise::from_async(() => {
    fn unknown(dispatches, cause) {
      // The acknowledged dispatch remains possible if the original Store
      // cannot record its Unknown successor. Keep the provider's own cause.
      let _ = client_record_node_effect_dispatch_batch_unknown(
        journal, input, dispatches, record_access,
      )
      Err(Transport(cause))
    }
    let outcome = @effect.send_effect_once(
      () => {
        client_commit_node_effect_dispatch_batch(
          journal, input, claims, dispatch_access, clock,
        ).map(value => {
          match value {
            DispatchBatchAcknowledged(entries, _) => @effect.Acquired(entries)
            DispatchBatchRetained(actions) => @effect.Retained(actions)
          }
        })
      },
      _ => {
        @node_journal.await_host(
          (fulfilled, rejected) => {
            request_node_effect_batch(send, fulfilled, rejected)
          },
          cause => @effect.PossiblySent(cause),
          @effect.PossiblySent(missing_effect_observation()),
        ) catch {
          _ => Err(@effect.PossiblySent(missing_effect_observation()))
        }
      },
      (dispatches, physical) => {
        match effect_send_observation(physical) {
          Err(cause) => unknown(dispatches, cause)
          Ok(observation) =>
            client_record_node_effect_dispatch_batch_response(
              journal,
              input,
              dispatches,
              observation.effect_credential_use(),
              observation.effect_status(),
              observation.effect_body(),
              record_access,
            ).map(_ => RecordedEffectBatch(dispatches, physical))
        }
      },
      unknown,
      unknown,
    )
    outcome.map(value => {
      match value {
        @effect.Acquired(recorded) => recorded
        @effect.Retained(actions) => RetainedEffectBatch(actions)
      }
    })
  })
}

///|
priv enum ClientNodeEffectJournalWrite {
  IssueDispatch(() -> Int64)
  SaveResponse
  SaveUnknown
  SaveOutcome
}

///|
fn[Reply] commit_node_effect_write_original(
  journal : @node_journal.Journal,
  input : ClientNodeEffectResumeAdmissionInput,
  access : ClientNodeEffectJournalAccess,
  write : ClientNodeEffectJournalWrite,
  prepare : (
    @publication_host.ClientEffectClosedOriginal,
    ClientNodePublicationRead,
  ) -> Result[
    (Reply, @publication_host.ClientJournalPhysicalWritePlan?),
    ClientNodeEffectResolutionIssue,
  ],
) -> Result[Reply, ClientNodeEffectResolutionIssue] {
  let (refusal, unknown) = match write {
    IssueDispatch(_) =>
      ("EffectDispatchOriginalUnavailable", "EffectDispatchCommitUnknown")
    SaveResponse =>
      ("EffectResponseOriginalUnavailable", "EffectResponseCommitUnknown")
    SaveUnknown =>
      ("EffectUnknownOriginalUnavailable", "EffectUnknownCommitUnknown")
    SaveOutcome =>
      ("EffectOutcomeOriginalUnavailable", "EffectOutcomeCommitUnknown")
  }
  let mut proposal = None
  let outcome = journal.commit_run_write(
    rows => {
      let loan = rows.record_reader()
      let result = read_node_effect_resume_original(loan, input, access).bind(original => {
        if write is IssueDispatch(clock) &&
          original.admit_resume(
            input.intent_id,
            input.claim,
            input.resume_binding,
            clock(),
          )
          is Err(issue) {
          return Err(ResumeAdmission(issue))
        }
        prepare(
          original,
          client_bind_node_publication_read(loan, access.fund_body, None),
        )
      })
      proposal = Some(result)
      match result {
        Ok((_, plan)) => plan
        Err(_) => {
          @node_journal.abort_write(node_effect_journal_error(refusal))
          None
        }
      }
    },
    () => access.assert_current(),
  )
  if proposal is Some(Err(issue)) {
    return Err(issue)
  }
  if write is IssueDispatch(_) && outcome is @publication_host.Committed(None) {
    return Err(Commit(node_effect_journal_error(unknown)))
  }
  @node_journal.attempt(() => {
    require_node_effect_journal_commit(outcome, unknown)
  })
  .map_err(cause => ClientNodeEffectResolutionIssue::Commit(cause))
  .bind(_ => {
    match proposal {
      Some(Ok((reply, _))) => Ok(reply)
      _ => Err(Changed)
    }
  })
}
