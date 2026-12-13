///|
pub(all) enum ClientNodeEffectDispatchBatch {
  DispatchBatchAcknowledged(
    FixedArray[@effect.EffectLedgerEntry],
    FixedArray[@effect.EffectRowAction],
  )
  DispatchBatchRetained(FixedArray[@effect.EffectRowAction])
}

///|
#export_name("clientNodeEffectDispatchResumeClaimStale")
pub fn client_node_effect_dispatch_resume_claim_stale(
  issue : ClientNodeEffectResolutionIssue,
) -> Bool {
  issue is ResumeAdmission(@publication_host.ResumeClaimStale)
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
    (original, records, fund_output, _) => {
      original
      .prepare_dispatch_batch_write(
        claims,
        (namespace_name, key, bound) => {
          records.point(namespace_name, key, bound)
        },
        fund_output,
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
    fund_output,
    _,
  ) => {
    original
    .prepare_dispatch_batch_response(
      dispatches,
      credential_use_cid,
      status_code,
      body,
      (namespace_name, key, bound) => records.point(namespace_name, key, bound),
      fund_output,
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
    fund_output,
    _,
  ) => {
    original
    .prepare_dispatch_batch_unknown(
      dispatches,
      (namespace_name, key, bound) => records.point(namespace_name, key, bound),
      fund_output,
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
    fund_output,
    scratch,
  ) => {
    original
    .prepare_dispatch_batch_outcomes(
      preview,
      outcomes,
      credential_use_cid,
      status_code,
      body,
      (namespace_name, key, bound) => records.point(namespace_name, key, bound),
      fund_output,
      before_receipt_encode=(bytes, nodes, depth) => {
        scratch.fund_output(bytes, nodes, depth)
      },
    )
    .map_err(issue => ClientNodeEffectResolutionIssue::Dispatch(issue))
  })
}

///|
pub(all) struct ClientNodeEffectResponseObservation {
  credential_use_cid : String
  status_code : Int32
  body : Bytes
}

///|
fn ClientNodeRecordedEffectOriginal::advance(
  self : Self,
  plan : @publication_host.ClientJournalPhysicalWritePlan?,
) -> ClientNodeRecordedEffectOriginal {
  guard plan is Some(plan) else { return self }
  for mutation in plan.mutations {
    if mutation.target.namespace_name == "client_runs" &&
      mutation.target.key == self.run.key &&
      mutation.expected_revision == Some(self.run.revision) {
      return {
        ..self,
        run: {
          key: self.run.key,
          body: mutation.body,
          revision: mutation.successor_revision(),
        },
      }
    }
  }
  self
}

///|
#export_name("clientSaveNodeCatalogEffectResponse")
pub fn client_save_node_catalog_effect_response(
  journal : @node_journal.Journal,
  opened : ClientNodeRecordedEffectOriginal,
  dispatch : @effect.EffectLedgerEntry,
  response : ClientNodeEffectResponseObservation,
  access : ClientNodeEffectJournalAccess,
) -> Result[ClientNodeRecordedEffectOriginal, ClientNodeEffectResolutionIssue] {
  commit_node_effect_write(
    journal,
    access,
    SaveResponse,
    (loan, funding) => read_node_catalog_effect_original(loan, opened, funding),
    (original, records, fund_output, _) => {
      original
      .prepare_dispatch_batch_response(
        [dispatch],
        response.credential_use_cid,
        response.status_code,
        response.body,
        (table, key, bound) => records.point(table, key, bound),
        fund_output,
      )
      .map(plan => (opened.advance(plan), plan))
      .map_err(issue => Dispatch(issue))
    },
  )
}

///|
#export_name("clientSaveNodeRecordedEffectOutcome")
pub fn client_save_node_recorded_effect_outcome(
  journal : @node_journal.Journal,
  opened : ClientNodeRecordedEffectOriginal,
  preview : @publication.EffectPreviewIdentity,
  outcome : @publication_host.ClientEffectDispatchOutcome,
  response : ClientNodeEffectResponseObservation,
  access : ClientNodeEffectJournalAccess,
) -> Result[
  (ClientNodeRecordedEffectOriginal, FixedArray[@effect.EffectLedgerEntry]),
  ClientNodeEffectResolutionIssue,
] {
  if opened.owner is RecordedDirectEffect(ledger, capture) {
    return commit_node_effect_write(
      journal,
      access,
      SaveOutcome,
      (loan, _) => select_recorded_direct_effect(loan, ledger, capture),
      (original, records, fund_output, scratch) => {
        original
        .prepare_outcome(
          preview,
          outcome,
          response.credential_use_cid,
          response.status_code,
          response.body,
          (table, key, bound) => records.point(table, key, bound),
          fund_output,
          (bytes, nodes, depth) => scratch.fund_output(bytes, nodes, depth),
        )
        .map(result => {
          let (entries, next) = result
          match next {
            Some((next, plan)) =>
              (
                (
                  {
                    ..opened,
                    owner: RecordedDirectEffect(next, capture),
                    ledger: next.entries,
                  },
                  entries,
                ),
                Some({
                  ..plan,
                  guards: FixedArray::from_array(
                    plan.guards.iter().collect() + [capture],
                  ),
                }),
              )
            None => ((opened, entries), None)
          }
        })
        .map_err(issue => Dispatch(issue))
      },
    )
  }
  commit_node_effect_write(
    journal,
    access,
    SaveOutcome,
    (loan, funding) => read_node_catalog_effect_original(loan, opened, funding),
    (original, records, fund_output, scratch) => {
      original
      .prepare_dispatch_batch_outcomes(
        preview,
        [outcome],
        response.credential_use_cid,
        response.status_code,
        response.body,
        (table, key, bound) => records.point(table, key, bound),
        fund_output,
        before_receipt_encode=(bytes, nodes, depth) => {
          scratch.fund_output(bytes, nodes, depth)
        },
      )
      .map(result => {
        let (entries, plan) = result
        match original.hold_final_catalog_outcome(entries, plan) {
          Some(outcome) =>
            (({ ..opened, final_outcome: Some(outcome), }, entries), None)
          None => ((opened.advance(plan), entries), plan)
        }
      })
      .map_err(issue => Dispatch(issue))
    },
  )
}

///|
fn select_recorded_direct_effect(
  loan : @node_sqlite.SqliteRecordLoan,
  ledger : @publication_host.ClientRecordedDirectEffect,
  capture : @publication_host.ClientJournalPhysicalExactRow,
) -> Result[
  @publication_host.ClientRecordedDirectEffect,
  ClientNodeEffectResolutionIssue,
] {
  let matches = (expected : @publication_host.ClientJournalPhysicalExactRow) => {
    let { namespace_name, row, } = expected
    loan.matches(
      namespace_name,
      row.key,
      Some({ revision: row.revision, body: row.body, }),
    )
  }
  guard ledger.guards().iter().all(matches) && matches(capture) else {
    return Err(Changed)
  }
  Ok(ledger)
}

///|
pub(all) struct ClientNodeUnsettledEffectResponse {
  member_index : Int32
  row_index : Int32
  dispatch : @effect.EffectLedgerEntry
  response : ClientNodeEffectResponseObservation?
}

///|
/// Return pending responses once. Only a current continuation that has a
/// Catalog lookup may also borrow already dispatched attempts without a reply.
#export_name("clientReadNodeUnsettledEffectResponses")
pub fn client_read_node_unsettled_effect_responses(
  journal : @node_journal.Journal,
  input : ClientNodeEffectResumeAdmissionInput,
  members : FixedArray[FixedArray[@publication_host.ClientEffectDispatchClaim]],
  access : ClientNodeEffectJournalAccess,
  include_unanswered : Bool,
  authorized : FixedArray[@publication_host.ClientEffectSavedResponseRead],
) -> Result[
  FixedArray[ClientNodeUnsettledEffectResponse],
  ClientNodeEffectResolutionIssue,
] {
  with_node_resume_response_original(
    journal,
    input,
    access,
    include_unanswered,
    (original, loan) => {
      read_node_effect_observed_responses(
        original, loan, members, access, include_unanswered, authorized,
      )
    },
  )
}

///|
#export_name("clientSelectNodeUnsettledEffectResponseReads")
pub fn client_select_node_unsettled_effect_response_reads(
  journal : @node_journal.Journal,
  input : ClientNodeEffectResumeAdmissionInput,
  members : FixedArray[FixedArray[@publication_host.ClientEffectDispatchClaim]],
  access : ClientNodeEffectJournalAccess,
  include_unanswered : Bool,
) -> Result[
  FixedArray[@publication_host.ClientEffectSavedResponseRead],
  ClientNodeEffectResolutionIssue,
] {
  with_node_resume_response_original(
    journal,
    input,
    access,
    include_unanswered,
    (original, loan) => {
      select_node_effect_response_reads(original, loan, members, access)
    },
  )
}

///|
fn[A] with_node_resume_response_original(
  journal : @node_journal.Journal,
  input : ClientNodeEffectResumeAdmissionInput,
  access : ClientNodeEffectJournalAccess,
  include_unanswered : Bool,
  visit : (
    @publication_host.ClientEffectClosedOriginal,
    @node_sqlite.SqliteRecordLoan,
  ) -> Result[A, ClientNodeEffectResolutionIssue],
) -> Result[A, ClientNodeEffectResolutionIssue] {
  journal
  .read_snapshot(rows => {
    access.assert_current()
    let loan = rows.record_reader()
    read_node_effect_resume_original(loan, input, access).bind(original => {
      guard !include_unanswered ||
        original.owns_resume_claim(input.intent_id, input.claim) else {
        return Err(ResumeAdmission(@publication_host.ResumeClaimStale))
      }
      visit(original, loan)
    })
  })
  .map_err(cause => Loan(cause))
  .bind(value => value)
}

///|
fn select_node_effect_response_reads(
  original : @publication_host.ClientEffectClosedOriginal,
  loan : @node_sqlite.SqliteRecordLoan,
  members : FixedArray[FixedArray[@publication_host.ClientEffectDispatchClaim]],
  access : ClientNodeEffectJournalAccess,
) -> Result[
  FixedArray[@publication_host.ClientEffectSavedResponseRead],
  ClientNodeEffectResolutionIssue,
] {
  let records = client_bind_node_publication_read(loan, access.fund_body, None)
  original
  .select_saved_response_reads(members, (table, key, bound) => {
    records.point(table, key, bound)
  })
  .map_err(issue => ClientNodeEffectResolutionIssue::Dispatch(issue))
}

///|
fn read_node_effect_observed_responses(
  original : @publication_host.ClientEffectClosedOriginal,
  loan : @node_sqlite.SqliteRecordLoan,
  members : FixedArray[FixedArray[@publication_host.ClientEffectDispatchClaim]],
  access : ClientNodeEffectJournalAccess,
  include_unanswered : Bool,
  authorized : FixedArray[@publication_host.ClientEffectSavedResponseRead],
) -> Result[
  FixedArray[ClientNodeUnsettledEffectResponse],
  ClientNodeEffectResolutionIssue,
] {
  let records = client_bind_node_publication_read(loan, access.fund_body, None)
  original
  .read_unsettled_dispatches(
    members,
    (table, key, bound) => records.point(table, key, bound),
    authorized~,
  )
  .map_err(issue => ClientNodeEffectResolutionIssue::Dispatch(issue))
  .map(entries => project_node_effect_responses(entries, include_unanswered))
}

///|
fn project_node_effect_responses(
  entries : FixedArray[@publication_host.ClientEffectUnsettledDispatch],
  include_unanswered : Bool,
) -> FixedArray[ClientNodeUnsettledEffectResponse] {
  FixedArray::from_array(
    entries
    .iter()
    .filter_map(entry => {
      let response = match entry.response {
        Some(original) =>
          match original.protocol {
            @publication_host.HttpOriginal(credential_use_cid, status_code) =>
              Some({ credential_use_cid, status_code, body: original.body, })
            _ => return None
          }
        None => {
          guard include_unanswered else { return None }
          None
        }
      }
      Some({
        member_index: entry.member_index,
        row_index: entry.row_index,
        dispatch: entry.dispatch,
        response,
      })
    })
    .collect(),
  )
}

///|
#export_name("clientReadNodeRecordedEffectResponses")
pub fn client_read_node_recorded_effect_responses(
  journal : @node_journal.Journal,
  opened : ClientNodeRecordedEffectOriginal,
  members : FixedArray[FixedArray[@publication_host.ClientEffectDispatchClaim]],
  access : ClientNodeEffectJournalAccess,
  authorized : FixedArray[@publication_host.ClientEffectSavedResponseRead],
) -> Result[
  FixedArray[ClientNodeUnsettledEffectResponse],
  ClientNodeEffectResolutionIssue,
] {
  with_node_recorded_response_original(
    journal,
    opened,
    access,
    (original, loan) => {
      read_node_effect_observed_responses(
        original,
        loan,
        members,
        access,
        opened.table_catalog,
        authorized,
      )
    },
    (original, loan) => {
      let records = client_bind_node_publication_read(
        loan,
        access.fund_body,
        None,
      )
      original
      .read_unsettled_dispatches(
        members,
        (table, key, bound) => records.point(table, key, bound),
        authorized~,
      )
      .map_err(issue => ClientNodeEffectResolutionIssue::Dispatch(issue))
      .map(entries => project_node_effect_responses(entries, false))
    },
  )
}

///|
#export_name("clientSelectNodeRecordedEffectResponseReads")
pub fn client_select_node_recorded_effect_response_reads(
  journal : @node_journal.Journal,
  opened : ClientNodeRecordedEffectOriginal,
  members : FixedArray[FixedArray[@publication_host.ClientEffectDispatchClaim]],
  access : ClientNodeEffectJournalAccess,
) -> Result[
  FixedArray[@publication_host.ClientEffectSavedResponseRead],
  ClientNodeEffectResolutionIssue,
] {
  with_node_recorded_response_original(
    journal,
    opened,
    access,
    (original, loan) => {
      select_node_effect_response_reads(original, loan, members, access)
    },
    (original, loan) => {
      let records = client_bind_node_publication_read(
        loan,
        access.fund_body,
        None,
      )
      original
      .select_saved_response_reads(members, (table, key, bound) => {
        records.point(table, key, bound)
      })
      .map_err(issue => ClientNodeEffectResolutionIssue::Dispatch(issue))
    },
  )
}

///|
fn[A] with_node_recorded_response_original(
  journal : @node_journal.Journal,
  opened : ClientNodeRecordedEffectOriginal,
  access : ClientNodeEffectJournalAccess,
  visit_checkpoint : (
    @publication_host.ClientEffectClosedOriginal,
    @node_sqlite.SqliteRecordLoan,
  ) -> Result[A, ClientNodeEffectResolutionIssue],
  visit_direct : (
    @publication_host.ClientRecordedDirectEffect,
    @node_sqlite.SqliteRecordLoan,
  ) -> Result[A, ClientNodeEffectResolutionIssue],
) -> Result[A, ClientNodeEffectResolutionIssue] {
  journal
  .read_snapshot(rows => {
    access.assert_current()
    let loan = rows.record_reader()
    if opened.owner is RecordedDirectEffect(ledger, capture) {
      return select_recorded_direct_effect(loan, ledger, capture).bind(original => {
        visit_direct(original, loan)
      })
    }
    read_node_catalog_effect_original(loan, opened, access).bind(original => {
      visit_checkpoint(original, loan)
    })
  })
  .map_err(cause => Loan(cause))
  .bind(value => value)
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
  read_node_effect_dispatch_receipt_set(journal, preview, members, access, loan => {
    read_node_effect_resume_original(loan, input, access)
  })
}

///|

///|
pub enum ClientNodeRecordedEffectReceipts {
  RecordedCheckpointReceipts(@publication_host.ClientEffectDispatchReceiptSet)
  RecordedDirectReceipts(@publication_host.ClientDirectEffectReceipts)
}

///|
fn ClientNodeRecordedEffectReceipts::outcomes(
  self : Self,
) -> @publication.EffectSetApplyReceiptEvidence {
  match self {
    RecordedCheckpointReceipts(value) => value.outcomes
    RecordedDirectReceipts(value) => value.outcomes
  }
}

///|
#export_name("clientReadNodeRecordedEffectReceipts")
pub fn client_read_node_recorded_effect_receipts(
  journal : @node_journal.Journal,
  opened : ClientNodeRecordedEffectOriginal,
  preview : @publication.EffectPreviewIdentity,
  members : FixedArray[FixedArray[@publication_host.ClientEffectDispatchClaim]],
  access : ClientNodeEffectJournalAccess,
) -> Result[ClientNodeRecordedEffectReceipts, ClientNodeEffectResolutionIssue] {
  if opened.owner is RecordedDirectEffect(ledger, capture) {
    return journal
      .read_snapshot(rows => {
        access.assert_current()
        let loan = rows.record_reader()
        let records = client_bind_node_publication_read(
          loan,
          access.fund_body,
          None,
        )
        select_recorded_direct_effect(loan, ledger, capture).bind(original => {
          original
          .read_receipts(
            preview,
            members,
            (table, key, bound) => records.point(table, key, bound),
            (bytes, nodes, depth) => access.fund_output(bytes, nodes, depth),
          )
          .map(value => RecordedDirectReceipts(value))
          .map_err(issue => Dispatch(issue))
        })
      })
      .map_err(cause => Loan(cause))
      .bind(value => value)
  }
  read_node_effect_dispatch_receipt_set(
    journal,
    preview,
    members,
    access,
    loan => read_node_catalog_effect_original(loan, opened, access),
    staged=opened.final_outcome,
  ).map(value => RecordedCheckpointReceipts(value))
}

///|
fn read_node_effect_dispatch_receipt_set(
  journal : @node_journal.Journal,
  preview : @publication.EffectPreviewIdentity,
  members : FixedArray[FixedArray[@publication_host.ClientEffectDispatchClaim]],
  access : ClientNodeEffectJournalAccess,
  select : (@node_sqlite.SqliteRecordLoan) -> Result[
    @publication_host.ClientEffectClosedOriginal,
    ClientNodeEffectResolutionIssue,
  ],
  staged~ : @publication_host.ClientCatalogEffectFinalOutcome? = None,
) -> Result[
  @publication_host.ClientEffectDispatchReceiptSet,
  ClientNodeEffectResolutionIssue,
] {
  journal
  .read_snapshot(rows => {
    access.assert_current()
    let loan = rows.record_reader()
    select(loan).bind(original => {
      let records = client_bind_node_publication_read(
        loan,
        access.fund_body,
        None,
      )
      original
      .read_catalog_dispatch_receipt_set(
        preview,
        members,
        staged,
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
pub(all) struct ClientNodeRecoveredEffectClaim {
  scope : @effect.LogicalRequestScope
  locator : @effect.LogicalItemLocator
  key : @effect.EffectDispatchKey
  basis : @effect.EffectLedgerBasis
  intentFingerprintCid : String
  canonicalRequestCid : String
}

///|
pub(all) struct ClientNodeRecoveredEffectMember {
  claims : FixedArray[ClientNodeRecoveredEffectClaim]
}

///|
pub(all) struct ClientNodeRecoveredEffectProgress {
  members : FixedArray[ClientNodeRecoveredEffectMember]
  has_saved_dispatches : Bool
  frontier : (Int32) -> Result[
    @effect.EffectSetFrontier,
    @effect.EffectSetProgressIssue,
  ]
  target_guards : (Int32) -> Result[
    @effect.RecoveredEffectTargetGuards,
    @effect.EffectSetProgressIssue,
  ]
  recorded : (FixedArray[@effect.EffectLedgerEntry]) -> Unit
}

///|
/// Recover ordered claims from the original admitted checkpoint. During this
/// dispatch the frontier advances only on receipts returned by its Journal.
#export_name("clientRecoverNodeEffectProgress")
pub fn client_recover_node_effect_progress(
  opened : ClientNodeEffectOpenedResume,
  preview : @publication.EffectPreviewIdentity,
  program_id : String,
  node_id : String,
  keys : FixedArray[FixedArray[@effect.EffectDispatchKey]],
  max_rows : Int32,
  max_work : Int32,
) -> Result[
  ClientNodeRecoveredEffectProgress,
  @effect.EffectRecoveredClaimIssue,
] {
  let { admission, original, ledger, .. } = opened.material
  recover_node_effect_progress(
    original.request,
    ledger,
    admission.checkpoint.checkpoint.required_artifact_cid,
    preview,
    program_id,
    node_id,
    keys,
    max_rows,
    max_work,
  )
}

///|
#export_name("clientRecoverNodeRecordedEffectProgress")
pub fn client_recover_node_recorded_effect_progress(
  opened : ClientNodeRecordedEffectOriginal,
  preview : @publication.EffectPreviewIdentity,
  program_id : String,
  node_id : String,
  keys : FixedArray[FixedArray[@effect.EffectDispatchKey]],
  max_rows : Int32,
  max_work : Int32,
) -> Result[
  ClientNodeRecoveredEffectProgress,
  @effect.EffectRecoveredClaimIssue,
] {
  recover_node_effect_progress(
    opened.original.request,
    opened.ledger,
    opened.preview_cid,
    preview,
    program_id,
    node_id,
    keys,
    max_rows,
    max_work,
  )
}

///|
fn recover_node_effect_progress(
  request : @publication_host.ClientRequestIdentity,
  ledger : FixedArray[@effect.EffectLedgerEntry],
  preview_cid : String,
  preview : @publication.EffectPreviewIdentity,
  program_id : String,
  node_id : String,
  keys : FixedArray[FixedArray[@effect.EffectDispatchKey]],
  max_rows : Int32,
  max_work : Int32,
) -> Result[
  ClientNodeRecoveredEffectProgress,
  @effect.EffectRecoveredClaimIssue,
] {
  guard @publication.effect_preview_semantic_identity(preview) == preview_cid else {
    return Err(@effect.InvalidLimits)
  }
  let scope = @publication_host.client_request_logical_scope(request)
  @effect.prepare_effect_recovery_bindings_from_keys(
    preview,
    scope,
    program_id,
    node_id,
    keys.iter().map(rows => rows.iter().collect()).collect(),
    max_rows,
    max_work,
  ).bind(bindings => {
    let heads = Map([])
    for entry in ledger {
      heads[@effect.effect_ledger_entry_locator_cid(entry)] = entry
    }
    let locators = bindings.map(rows => {
      rows.map(@effect.effect_recovery_binding_locator_cid)
    })
    fn select_heads() {
      locators.map(rows => rows.map(locator => heads.get(locator)))
    }
    @effect.recover_effect_claims_from_heads(bindings, select_heads(), max_rows).map(recovered => {
        let members = FixedArray::from_array(
          recovered.map(rows => {
            let claims = FixedArray::from_array(
              rows.map(claim => {
                scope: @effect.effect_recovered_claim_scope(claim),
                locator: @effect.effect_recovered_claim_locator(claim),
                key: @effect.effect_recovered_claim_key(claim),
                basis: @effect.effect_recovered_claim_basis(claim),
                intentFingerprintCid: @effect.effect_recovered_claim_intent_fingerprint_cid(
                  claim,
                ),
                canonicalRequestCid: @effect.effect_recovered_claim_canonical_request_cid(
                  claim,
                ),
              }),
            )
            { claims, }
          }),
        )
        let scopes = recovered.map(rows => {
          rows.map(@effect.effect_recovered_claim_scope)
        })
        let positions = recovered.map(rows => {
          rows.map(@effect.effect_recovered_claim_locator)
        })
        let dispatch_keys = recovered.map(rows => {
          rows.map(@effect.effect_recovered_claim_key)
        })
        let bases = recovered.map(rows => {
          rows.map(@effect.effect_recovered_claim_basis)
        })
        let active = recovered.map(rows => Array::make(rows.length(), false))
        let count = recovered.length()
        {
          members,
          has_saved_dispatches: heads
          .iter()
          .any(pair => pair.1.state is (@effect.Dispatching | @effect.Unknown)),
          frontier: work => {
            @effect.effect_set_frontier_from_preview_ledger_entries(
              preview,
              scopes,
              positions,
              dispatch_keys,
              bases,
              select_heads(),
              active,
              count,
              max_rows,
              work,
            )
          },
          target_guards: work => {
            @effect.recover_effect_target_guards(
              preview,
              scopes,
              positions,
              dispatch_keys,
              bases,
              select_heads(),
              active,
              count,
              max_rows,
              work,
            )
          },
          recorded: entries => {
            for entry in entries {
              let locator = @effect.effect_ledger_entry_locator_cid(entry)
              heads[locator] = entry
            }
          },
        }
      },
    )
  })
}

///|
pub(all) struct ClientNodeEffectPayloadGeneration {
  directory_name : String
  directory : @payload.PublicationPayloadOwnership
  file_name : String
  file : @payload.PublicationPayloadGeneration
  digest : String
}

///|
fn[Binding] node_effect_payload_generation(
  payload : @client_local_run.LocalSDKObservedPayload[Binding],
  digest : String,
) -> ClientNodeEffectPayloadGeneration {
  let (file_name, file) = payload.physical_original()
  {
    directory_name: @payload.publication_payload_allocation_name(
      payload.allocation,
    ),
    directory: payload.directory,
    file_name,
    file,
    digest,
  }
}

///|
priv struct NodeEffectSourceReadSlot {
  source : @publication.CapturedEffectSourceArtifact
  mut custody : NodeEffectSourceCustodyOriginal?
  mut payload : (
    @client_local_run.LocalSDKObservedPayload[String],
    ClientNodeEffectPayloadGeneration,
  )?
  mut share_marker_verified : Bool
}

///|
pub(all) struct ClientNodeEffectDependencyPayload {
  artifact_cid : String
  physical_cid : String
  byte_count : Int64
}

///|
pub(all) struct ClientNodeEffectRecoveryGenerations {
  files : FixedArray[ClientNodeEffectPayloadGeneration]
  sources : FixedArray[ClientNodeEffectSourceGeneration]
}

///|
pub(all) struct ClientNodeEffectSourceGeneration {
  holding_cid : String
  generation : ClientNodeEffectPayloadGeneration
}

///|
/// Select the saved Effect capture's sealed payloads in one Journal Read.
/// The physical reader owns opening and verifying the selected files.
#export_name("clientReadNodeEffectCaptureGenerations")
pub fn client_read_node_effect_capture_generations(
  journal : @node_journal.Journal,
  opened : ClientNodeEffectOpenedResume,
  sources : FixedArray[@publication.CapturedEffectSourceArtifact],
  capture : ClientNodeEffectPublicationCapture,
  dependencies : FixedArray[ClientNodeEffectDependencyPayload],
  authority : String,
  max_record_bytes : Int32,
  access : ClientNodeEffectJournalAccess,
  include_sources : Bool,
) -> Result[
  ClientNodeEffectRecoveryGenerations,
  ClientNodeEffectResolutionIssue,
] {
  read_node_effect_source_generations(
    journal,
    opened.material.original.definition,
    sources,
    authority,
    max_record_bytes,
    access,
    include_sources,
    capture~,
    dependencies~,
  )
}

///|
#export_name("clientReadNodeCatalogEffectSourceGenerations")
pub fn client_read_node_catalog_effect_source_generations(
  journal : @node_journal.Journal,
  opened : ClientNodeRecordedEffectOriginal,
  sources : FixedArray[@publication.CapturedEffectSourceArtifact],
  authority : String,
  max_record_bytes : Int32,
  access : ClientNodeEffectJournalAccess,
) -> Result[
  FixedArray[ClientNodeEffectSourceGeneration],
  ClientNodeEffectResolutionIssue,
] {
  read_node_effect_source_generations(
    journal,
    opened.original.definition,
    sources,
    authority,
    max_record_bytes,
    access,
    true,
  ).map(original => original.sources)
}

///|
fn read_node_effect_source_generations(
  journal : @node_journal.Journal,
  definition : @publication.PublicationContract,
  sources : FixedArray[@publication.CapturedEffectSourceArtifact],
  authority : String,
  max_record_bytes : Int32,
  access : ClientNodeEffectJournalAccess,
  include_sources : Bool,
  capture? : ClientNodeEffectPublicationCapture,
  dependencies~ : FixedArray[ClientNodeEffectDependencyPayload] = [],
) -> Result[
  ClientNodeEffectRecoveryGenerations,
  ClientNodeEffectResolutionIssue,
] {
  journal
  .read_snapshot(rows => {
    access.assert_current()
    let records = client_bind_node_publication_read(
      rows.record_reader(),
      access.fund_body,
      None,
    )
    fn read(namespace_name : String, key : String, bound : Int32) {
      records.point(namespace_name, key, bound.to_int64())
    }
    let generations : Array[ClientNodeEffectPayloadGeneration] = Array(
      capacity=sources.length(),
    )
    let source_generations : Array[ClientNodeEffectSourceGeneration] = []
    let holdings : Map[String, NodeEffectSourceReadSlot] = Map([])
    for source in sources {
      let key = @publication.captured_effect_source_holding_cid(source)
      if holdings.contains(key) {
        return Err(Changed)
      }
      holdings[key] = {
        source,
        custody: None,
        payload: None,
        share_marker_verified: false,
      }
    }
    fn read_custody(
      key : String,
      slot : NodeEffectSourceReadSlot,
    ) -> Result[
      NodeEffectSourceCustodyOriginal,
      ClientNodeEffectResolutionIssue,
    ] {
      if slot.custody is Some(custody) {
        return Ok(custody)
      }
      let row = match
        read(NODE_EFFECT_CUSTODY_NAMESPACE, key, max_record_bytes) {
        Ok(Some(row)) if row.key == key => row
        Ok(_) => return Err(Changed)
        Err(issue) => return Err(Read(issue))
      }
      guard admit_node_effect_source_custody_original(
          row, key, authority, max_record_bytes,
        )
        is Ok(custody) else {
        return Err(Changed)
      }
      slot.custody = Some(custody)
      Ok(custody)
    }
    for source in sources {
      let key = @publication.captured_effect_source_holding_cid(source)
      guard holdings.get(key) is Some(slot) else { return Err(Changed) }
      let custody = match read_custody(key, slot) {
        Ok(custody) => custody
        Err(issue) => return Err(issue)
      }
      // Equal Artifact CIDs can have independently retained payloads.
      let material = @payload.publication_payload_material_identity(
        custody.request,
      )
      guard holdings.get(material) is Some(original) else {
        return Err(Changed)
      }
      let (payload, generation) = match original.payload {
        Some(selected) => selected
        None => {
          let original_custody = match read_custody(material, original) {
            Ok(custody) => custody
            Err(issue) => return Err(issue)
          }
          guard @payload.publication_payload_material_identity(
              original_custody.request,
            ) ==
            material else {
            return Err(Changed)
          }
          match
            @client_local_run.observe_local_sdk_effect_source_payload(
              definition,
              original.source,
              authority,
              max_record_bytes,
              (namespace_name, requested_key, bound) => {
                if namespace_name == NODE_EFFECT_CUSTODY_NAMESPACE &&
                  requested_key == material {
                  Ok(Some(original_custody.row))
                } else {
                  read(namespace_name, requested_key, bound)
                }
              },
            ) {
            Ok(payload) => {
              let selected = (
                payload,
                node_effect_payload_generation(payload, payload.binding),
              )
              original.payload = Some(selected)
              selected
            }
            Err(@client_local_run.PayloadObservation(issue)) =>
              return Err(Read(issue))
            Err(_) => return Err(Changed)
          }
        }
      }
      if material == key {
        generations.push(generation)
      } else {
        guard @client_local_run.local_sdk_effect_source_share_body(
            definition,
            original.source,
            source,
            payload,
            authority,
            max_record_bytes,
          )
          is Some(body) &&
          custody.row.body == body else {
          return Err(Changed)
        }
        if !original.share_marker_verified {
          let shared = @publication.effect_source_custody_share_index_key(
            material,
          )
          let marker_body = @utf8.encode(material)
          match
            read(NODE_EFFECT_CUSTODY_NAMESPACE, shared, marker_body.length()) {
            Ok(Some(row)) if row.key == shared && row.body == marker_body =>
              original.share_marker_verified = true
            Ok(_) => return Err(Changed)
            Err(issue) => return Err(Read(issue))
          }
        }
      }
      // A shared material yields one physical check, but the Table reader
      // needs the matched original for each authored Source occurrence.
      if include_sources {
        source_generations.push({ holding_cid: key, generation, })
      }
    }
    let digests : Map[String, Int64] = Map([])
    for generation in generations {
      digests[generation.digest] = generation.file.size
    }
    fn select_capture_payload(
      material : String,
      digest : String,
      bytes : Int64,
    ) {
      match digests.get(digest) {
        Some(size) => if size == bytes { Ok(()) } else { Err(Changed) }
        None =>
          match
            @client_local_run.observe_local_sdk_effect_capture_payload(
              material, digest, bytes, authority, read,
            ) {
            Ok(payload) => {
              generations.push(node_effect_payload_generation(payload, digest))
              digests[digest] = bytes
              Ok(())
            }
            Err(@client_local_run.PayloadObservation(issue)) => Err(Read(issue))
            Err(_) => Err(Changed)
          }
      }
    }
    // The original physical holding was content-addressed. One verified
    // generation suffices when several captured artifacts name the same bytes.
    for dependency in dependencies {
      if select_capture_payload(
          dependency.artifact_cid,
          dependency.physical_cid,
          dependency.byte_count,
        )
        is Err(issue) {
        return Err(issue)
      }
    }
    if capture is Some(original) {
      for binding in original.durable_bindings {
        guard @publication.durable_result_binding_capture_payload(
            binding, definition, authority,
          )
          is Ok((material, digest, bytes)) else {
          return Err(Changed)
        }
        if select_capture_payload(material, digest, bytes) is Err(issue) {
          return Err(issue)
        }
      }
    }
    Ok({
      files: FixedArray::from_array(generations),
      sources: FixedArray::from_array(source_generations),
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
fn effect_outcome_state(state : String) -> @effect.EffectRowState? {
  match state {
    "applied" => Some(@effect.Applied)
    "failed" => Some(@effect.Failed)
    _ => None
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
  mock_source : Bool,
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
      // The Mock file owner records an uncertain replacement. A missing
      // remote reply leaves the dispatch claim itself as the only evidence.
      // Neither permits a second send after reopening the Run.
      (dispatches, cause) => {
        if mock_source {
          unknown(dispatches, cause)
        } else {
          Err(Transport(cause))
        }
      },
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
#export_name("clientCloseNodeEffectUnpublishedResume")
pub fn client_close_node_effect_unpublished_resume(
  journal : @node_journal.Journal,
  input : ClientNodeEffectResumeAdmissionInput,
  receipts : @publication_host.ClientEffectDispatchReceiptSet,
  record : ClientNodeEffectJournalAccess,
  clock : () -> Int64,
) -> Result[String?, ClientNodeEffectResolutionIssue] {
  close_node_effect_unpublished(
    journal,
    @publication_host.ResumedEffect(
      input.intent_id,
      input.claim,
      input.resume_binding,
    ),
    receipts,
    record,
    clock,
  )
}

///|
#export_name("clientCloseNodeRecordedEffectUnpublished")
pub fn client_close_node_recorded_effect_unpublished(
  journal : @node_journal.Journal,
  opened : ClientNodeRecordedEffectOriginal,
  receipts : ClientNodeRecordedEffectReceipts,
  record : ClientNodeEffectJournalAccess,
  clock : () -> Int64,
) -> Result[String?, ClientNodeEffectResolutionIssue] {
  match (opened.owner, receipts) {
    (
      RecordedCheckpointEffect(_, _, checkpoint_cid),
      RecordedCheckpointReceipts(original),
    ) =>
      close_node_effect_unpublished(
        journal,
        @publication_host.CatalogEffectReconciliation(
          checkpoint_cid,
          opened.run,
        ),
        original,
        record,
        clock,
      )
    (RecordedDirectEffect(ledger, capture), RecordedDirectReceipts(original)) =>
      commit_node_effect_write(
        journal,
        record,
        SaveOutcome,
        (loan, _) => select_recorded_direct_effect(loan, ledger, capture),
        (ledger, _, _, scratch) => {
          ledger
          .prepare_unpublished_run(original, clock(), (retained, working) => {
            retained <= working && scratch.fund_saved_task(working) is Ok(_)
          })
          .map(plan => {
            let guarded = plan.map(plan => {
              ..plan,
              guards: FixedArray::from_array(
                Array::from_iter(plan.guards.iter()) +
                [ledger.witness_guard(), capture],
              ),
            })
            (guarded.map(_ => "failed"), guarded)
          })
          .map_err(_ => Changed)
        },
      )
    _ => Err(Changed)
  }
}

///|
#export_name("clientNodeRecordedEffectCanPublish")
pub fn client_node_recorded_effect_can_publish(
  receipts : ClientNodeRecordedEffectReceipts,
) -> Bool {
  @publication.effect_set_apply_receipt_disposition(receipts.outcomes()) == 0
}

///|
fn close_node_effect_unpublished(
  journal : @node_journal.Journal,
  owner : @publication_host.ClientEffectTerminalOwner,
  receipts : @publication_host.ClientEffectDispatchReceiptSet,
  record : ClientNodeEffectJournalAccess,
  clock : () -> Int64,
) -> Result[String?, ClientNodeEffectResolutionIssue] {
  let mut proposal = None
  let outcome = journal.commit_run_write(
    _ => {
      let result = receipts.prepare_unpublished_run_with_owner(owner, clock(), (
        bytes,
        nodes,
        depth,
      ) => record.fund_output(bytes, nodes, depth))
      proposal = Some(result)
      match result {
        Ok(plan) => plan
        Err(_) => {
          @node_journal.abort_write(
            node_effect_journal_error("EffectTerminalOriginalUnavailable"),
          )
          None
        }
      }
    },
    () => record.assert_current(),
  )
  if proposal is Some(Err(issue)) {
    return Err(Resolution(issue))
  }
  @node_journal.attempt(() => {
    require_node_effect_journal_commit(outcome, "EffectTerminalCommitUnknown")
    if proposal is Some(Ok(Some(_))) {
      Some(@publication.effect_set_apply_receipt_run_status(receipts.outcomes))
    } else {
      None
    }
  }).map_err(cause => Commit(cause))
}

///|
#export_name("clientRenewNodeEffectResume")
pub fn client_renew_node_effect_resume(
  journal : @node_journal.Journal,
  input : ClientNodeEffectResumeAdmissionInput,
  clock : () -> Int64,
  lease_ms : Int64,
  access : ClientNodeEffectJournalAccess,
) -> Result[Int64, ClientNodeEffectResolutionIssue] {
  commit_node_effect_write(
    journal,
    access,
    RenewLease,
    (loan, funding) => read_node_effect_resume_original(loan, input, funding),
    (original, _, fund_output, _) => {
      original
      .renew_effect_resume(
        input.intent_id,
        input.claim,
        input.resume_binding,
        clock(),
        lease_ms,
        fund_output,
      )
      .map_err(issue => ClientNodeEffectResolutionIssue::Resolution(issue))
    },
  )
}

///|
priv enum ClientNodeEffectJournalWrite {
  IssueDispatch(() -> Int64)
  RenewLease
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
    (Int32, Int32, Int32) -> Result[
      Unit,
      @publication_host.ClientJournalEncodingIssue,
    ],
    ClientNodeEffectJournalAccess,
  ) -> Result[
    (Reply, @publication_host.ClientJournalPhysicalWritePlan?),
    ClientNodeEffectResolutionIssue,
  ],
) -> Result[Reply, ClientNodeEffectResolutionIssue] {
  commit_node_effect_write(
    journal,
    access,
    write,
    (loan, funding) => {
      read_node_effect_resume_original(loan, input, funding).bind(original => {
        match write {
          IssueDispatch(clock) =>
            if original.admit_resume(
                input.intent_id,
                input.claim,
                input.resume_binding,
                clock(),
              )
              is Err(issue) {
              return Err(ResumeAdmission(issue))
            }
          _ =>
            if !original.owns_resume_claim(input.intent_id, input.claim) {
              return Err(ResumeAdmission(@publication_host.ResumeClaimStale))
            }
        }
        Ok(original)
      })
    },
    prepare,
  )
}

///|
fn[Reply, Original] commit_node_effect_write(
  journal : @node_journal.Journal,
  access : ClientNodeEffectJournalAccess,
  write : ClientNodeEffectJournalWrite,
  select : (@node_sqlite.SqliteRecordLoan, ClientNodeEffectJournalAccess) -> Result[
    Original,
    ClientNodeEffectResolutionIssue,
  ],
  prepare : (
    Original,
    ClientNodePublicationRead,
    (Int32, Int32, Int32) -> Result[
      Unit,
      @publication_host.ClientJournalEncodingIssue,
    ],
    ClientNodeEffectJournalAccess,
  ) -> Result[
    (Reply, @publication_host.ClientJournalPhysicalWritePlan?),
    ClientNodeEffectResolutionIssue,
  ],
) -> Result[Reply, ClientNodeEffectResolutionIssue] {
  let (refusal, unknown) = match write {
    IssueDispatch(_) =>
      ("EffectDispatchOriginalUnavailable", "EffectDispatchCommitUnknown")
    RenewLease => ("ResumeClaimStale", "CheckpointResumeCommitUnknown")
    SaveResponse =>
      ("EffectResponseOriginalUnavailable", "EffectResponseCommitUnknown")
    SaveUnknown =>
      ("EffectUnknownOriginalUnavailable", "EffectUnknownCommitUnknown")
    SaveOutcome =>
      ("EffectOutcomeOriginalUnavailable", "EffectOutcomeCommitUnknown")
  }
  let mut proposal = None
  let commit = (fund_original : (() -> Bool) -> Bool) => {
    journal.commit_run_write(
      rows => {
        let loan = rows.record_reader()
        let funding = {
          ..access,
          fund_body: bytes => fund_original(() => (access.fund_body)(bytes)),
          fund_construction: access.fund_construction.map(fund => {
            bytes => fund_original(() => fund(bytes))
          }),
          fund_run: (phase, bytes, low, high, nodes, depth) => {
            fund_original(() => {
              (access.fund_run)(phase, bytes, low, high, nodes, depth)
            })
          },
          fund_submission: access.fund_submission.map(fund => {
            (phase, bytes, low, high, nodes, depth) => {
              fund_original(() => fund(phase, bytes, low, high, nodes, depth))
            }
          }),
          fund_nested: (bytes, nodes, depth) => {
            fund_original(() => (access.fund_nested)(bytes, nodes, depth))
          },
        }
        let result = select(loan, funding).bind(original => {
          // A response-only Write gives no owned output back to the
          // caller. Its encoder and transaction buffers end with the Write.
          let output = match write {
            RenewLease | SaveResponse | SaveUnknown => funding
            IssueDispatch(_) | SaveOutcome => access
          }
          prepare(
            original,
            client_bind_node_publication_read(loan, funding.fund_body, None),
            (bytes, nodes, depth) => output.fund_output(bytes, nodes, depth),
            funding,
          )
        })
        match result {
          Ok((reply, plan)) => {
            proposal = Some(Ok((reply, plan is Some(_))))
            plan
          }
          Err(issue) => {
            proposal = Some(Err(issue))
            @node_journal.abort_write(node_effect_journal_error(refusal))
            None
          }
        }
      },
      () => access.assert_current(),
    )
  }
  let outcome = match access.with_dispatch_original {
    None => commit(reserve => reserve())
    Some(with_original) => {
      let mut completed = None
      with_original(fund_original => completed = Some(commit(fund_original)))
      guard completed is Some(outcome) else { return Err(Changed) }
      outcome
    }
  }
  if proposal is Some(Err(issue)) {
    return Err(issue)
  }
  if write is IssueDispatch(_) &&
    proposal is Some(Ok((_, true))) &&
    outcome is @publication_host.Committed(None) {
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

///|
/// A direct permit may call the existing provider only after the same live
/// owner's write is acknowledged. A transport loss keeps its Dispatching
/// fact and never manufactures another ticket from saved evidence.
#export_name("clientDriveNodeDirectEffectBatch")
pub fn client_drive_node_direct_effect_batch(
  prepared : ClientNodeDirectEffectPrepared,
  claims : FixedArray[@publication_host.ClientEffectDispatchClaim],
  dispatch_access : ClientNodeEffectJournalAccess,
  record_access : ClientNodeEffectJournalAccess,
  mock_source : Bool,
  cancellation_requested : () -> Bool,
  observe_uncertain_cancellation : () -> Unit,
  send : () -> @js_async.Promise[JsEffectSendValue],
) -> @js_async.Promise[
  Result[ClientNodeEffectBatchResponse, ClientNodeEffectResolutionIssue],
] {
  @js_async.Promise::from_async(() => {
    fn unknown(dispatches, cause) {
      if cancellation_requested() {
        observe_uncertain_cancellation()
      }
      let _ = client_record_node_direct_effect_unknown(
        prepared, dispatches, record_access,
      )
      Err(Transport(cause))
    }
    let outcome = @effect.send_effect_once(
      () => {
        client_commit_node_direct_effect_dispatch(
          prepared,
          claims,
          (bytes, nodes, depth) => {
            (dispatch_access.fund_nested)(bytes, nodes, depth)
          },
          () => dispatch_access.assert_current(),
        )
        .map_err(error => ClientNodeEffectResolutionIssue::Commit(error))
        .map(value => {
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
            client_record_node_direct_effect_response(
              prepared,
              dispatches,
              observation.effect_credential_use(),
              observation.effect_status(),
              observation.effect_body(),
              record_access,
            )
            .map_err(cause => ClientNodeEffectResolutionIssue::Commit(cause))
            .map(_ => RecordedEffectBatch(dispatches, physical))
        }
      },
      unknown,
      (dispatches, cause) => {
        if mock_source || cancellation_requested() {
          unknown(dispatches, cause)
        } else {
          Err(Transport(cause))
        }
      },
    )
    outcome.map(value => {
      match value {
        @effect.Acquired(recorded) => recorded
        @effect.Retained(actions) => RetainedEffectBatch(actions)
      }
    })
  })
}
