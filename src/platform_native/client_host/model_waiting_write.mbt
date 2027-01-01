///|
/// The retained successors of one waiting Write. The borrowed Store already
/// staged its rows; the complete plan is for lost COMMIT confirmation.
pub struct NativeConfirmedModelWaiting {
  priv projection : @host.ClientCheckpointWaitingProjection
  priv revision : Int64
  priv prior_waiting_revision : Int64?
}

///|
priv struct NativeStagedModelWaiting {
  waiting : NativeConfirmedModelWaiting
  exact_successors : @host.ClientJournalPhysicalWritePlan
}

///|
pub struct NativeModelWaitingWriteAttempt {
  priv database : @sqlite.Database
  priv staged : NativeStagedModelWaiting
}

///|
pub type NativeModelWaitingCommit = @host.ClientModelWaitingReply[
  NativeConfirmedModelWaiting,
  NativeModelWaitingWriteAttempt,
  NativeLocalAdoptionIssue,
]

///|
pub enum NativeModelWaitingSaveIssue {
  WaitingWrite(NativeClientMockModelIssue)
  WaitingConfirmation(NativeLocalAdoptionIssue)
}

///|
/// Preserve a confirmed waiting Run and retain any Read-return issue for the
/// caller's existing cleanup. Only the fenced transaction needs confirmation.
fn NativeClientMockModelWork::save_original_model_waiting(
  self : Self,
  submitted : NativeClientSubmittedIntentRecord,
  store : @publication_store.Store,
  control_connection : String,
  authorities : Array[@checkpoint.ReviewerAuthority],
  installed_limits : @host.ClientModelCheckpointLimits,
  installed_binding : @checkpoint.ResumeBinding,
  previous~ : NativeClaimedModelResume? = None,
) -> Result[
  (NativeConfirmedModelWaiting, NativeLocalAdoptionIssue?),
  NativeModelWaitingSaveIssue,
] {
  self
  .commit_model_waiting_in_original_read(
    submitted,
    store,
    control_connection,
    authorities,
    installed_limits,
    installed_binding,
    previous~,
  )
  .map_err(issue => WaitingWrite(issue))
  .bind(outcome => {
    confirm_native_model_waiting_reply(outcome, store).map_err(issue => {
      WaitingConfirmation(issue)
    })
  })
}

///|
/// Retain the waiting projection after COMMIT. A failed Read return leaves
/// cleanup with the existing owner. An uncertain transaction keeps the exact
/// successors for reconciliation on the fenced Store.
fn NativeClientMockModelWork::commit_model_waiting_in_original_read(
  self : Self,
  submitted : NativeClientSubmittedIntentRecord,
  store : @publication_store.Store,
  control_connection : String,
  authorities : Array[@checkpoint.ReviewerAuthority],
  installed_limits : @host.ClientModelCheckpointLimits,
  installed_binding : @checkpoint.ResumeBinding,
  previous~ : NativeClaimedModelResume? = None,
) -> Result[NativeModelWaitingCommit, NativeClientMockModelIssue] {
  let fund = (bytes, nodes, depth) => {
    self.capture.prepare_model_entry_construction(
      Some(bytes),
      nodes~,
      depth~,
      retain_output=true,
    )
    is Ok(_)
  }
  let limits = @checkpoint.installed_checkpoint_wire_limits()
  let fund_checkpoint = () => {
    fund(limits.max_wire_bytes, limits.max_nodes, limits.max_depth)
  }
  let fund_physical = bytes => {
    self.capture.fund_model_captured_input_store(bytes)
  }
  let original = match
    self.prepare_waiting_in_original_read(
      submitted, authorities, installed_limits, fund,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let mut attempted = None
  let mut acknowledged = None
  let mut uncertain = None
  let result = self.capture.with_original_journal_entries(
    (_, _) => Err(OriginalResourceScopePending),
    (host, queries, borrowed) => {
      let material = match
        self.capture.current_original_adoption_material(host, queries) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      let current = () => {
        self.owns_waiting_original(original) &&
        self.capture.operation_scope(
          host,
          material,
          self.principal,
          control_connection,
        )
        is Ok(scope) &&
        scope == @host.client_request_authority_scope_cid(self.request) &&
        self.capture.operation_account(host, material, {
          principal: self.principal,
          connection: control_connection,
          resource: "run",
          operation: "submit",
        })
        is Ok(@authorization.Allow(_))
      }
      let reads = queries.access()
      if !current() {
        return Err(NativeLocalAdoptionIssue::Journal(AuthorizationDenied))
      }
      if host.journal.check_transaction_context(reads=Some(reads)) is Err(issue) {
        return Err(NativeLocalAdoptionIssue::Journal(issue))
      }
      if store.recover_model_evidence_before_journal_write(
          borrowed.rows,
          fund_physical,
        )
        is Err(issue) {
        return Err(
          NativeLocalAdoptionIssue::Journal(PublicationObservation(issue)),
        )
      }
      match
        host.journal.with_model_clocked_write(Some(self.current_time), reads, observed_at => {
          guard observed_at is Some(at) else { return Err(CustodyLost) }
          self
          .stage_model_waiting_in_original_write(
            original, store, queries, borrowed, installed_binding, at, current, fund,
            fund_checkpoint, fund_physical, previous,
          )
          .map(staged => {
            attempted = Some({ database: host.database, staged, })
            staged.waiting
          })
        }) {
        Ok(projection) => {
          acknowledged = Some(projection)
          Ok(projection)
        }
        Err(issue) => {
          if native_saved_result_commit_observation(issue) is Some(observation) &&
            !(observation.result is Err({ reply: @sqlite.SqlNotIssued, .. })) {
            uncertain = attempted.map(write => {
              (write, NativeLocalAdoptionIssue::Journal(issue))
            })
          }
          Err(NativeLocalAdoptionIssue::Journal(issue))
        }
      }
    },
  )
  @host.finish_client_model_waiting_reply(result, acknowledged, uncertain).map_err(issue => {
      Original(issue)
    },
  )
}

///|
pub fn confirm_native_model_waiting_reply(
  original : NativeModelWaitingCommit,
  store : @publication_store.Store,
) -> Result[
  (NativeConfirmedModelWaiting, NativeLocalAdoptionIssue?),
  NativeLocalAdoptionIssue,
] {
  original
  .confirm_after_return(attempt => attempt.confirm(store))
  .map(confirmed => {
    let (projection, read_return_issue) = confirmed
    (projection, read_return_issue)
  })
}

///|
// The Store quotes its actual binary construction before reading, sealing or
// copying. Only the metered wire remains live from the preceding constructors.
fn NativeLocalJournalCapture::fund_model_captured_input_store(
  self : Self,
  bytes : Int64,
) -> Bool {
  guard bytes >= 0L &&
    self.original_resources is Some(original) &&
    original.read.physical_copy_buffer_extent(bytes) is Some(block) else {
    return false
  }
  self.prepare_private_store_layouts_construction(
    0,
    _ => None,
    additional_retained=original.metadata_retained(),
    initial_workspace=bytes,
    initial_block=block,
  )
  is Ok(_)
}

///|
pub fn NativeModelWaitingWriteAttempt::confirm(
  self : Self,
  store : @publication_store.Store,
) -> Result[NativeConfirmedModelWaiting?, NativeClientMockModelIssue] {
  store
  .observe_journal_plan_commit(self.database, self.staged.exact_successors)
  .map_err(issue => NativeClientMockModelIssue::Store(issue))
  .map(confirmed => if confirmed { Some(self.staged.waiting) } else { None })
}

///|
/// Borrow the caller's already entered transaction. Stage fixed input, Review,
/// continuation, the existing scope locator, and the Run waiting transition in
/// that one Write. Returning staged facts does not acknowledge COMMIT.
fn NativeClientMockModelWork::stage_model_waiting_in_original_write(
  self : Self,
  original : NativeModelWaitingOriginal,
  store : @publication_store.Store,
  queries : NativeLocalJournalReadQueries,
  borrowed : NativeClientBorrowedJournalWrite,
  installed_binding : @checkpoint.ResumeBinding,
  at : String,
  current : () -> Bool,
  fund : (Int32, Int32, Int32) -> Bool,
  fund_checkpoint : () -> Bool,
  fund_physical : (Int64) -> Bool,
  previous : NativeClaimedModelResume?,
) -> Result[NativeStagedModelWaiting, NativeClientRunJournalIssue] {
  guard queries.write_host is Some(host) &&
    host.journal.transaction_active &&
    current() else {
    return Err(AuthorizationDenied)
  }
  let reads = queries.access()
  let run_key = @host.client_request_scope_cid(self.request)
  let predecessor = match
    (reads.read_bounded)(
      "client_runs",
      run_key,
      @host.CLIENT_RUN_JOURNAL_BODY_BYTES.to_int64(),
    ) {
    Ok(row) => row
    Err(issue) => return Err(Physical(issue))
  }
  guard run_decode_construction(host.database, Some(reads)) is Some(fund_decode) else {
    return Err(CapacityExceeded)
  }
  let operations = queries.operation_access()
  guard operations.construction is OriginalConstruction(fund_encode) else {
    return Err(CapacityExceeded)
  }
  let before : @host.ClientJournalPhysicalRow = {
    key: run_key,
    revision: predecessor.revision,
    body: predecessor.body,
  }
  guard @host.decode_native_client_run_journal_row_with_checkpoint_companion(
      predecessor.body,
      Some((self.request, self.definition)),
      before_construction=Some(fund_decode),
    )
    is Ok((run, _, _, _, _)) &&
    run.source_progress == Some(original.source_progress) else {
    return Err(CustodyLost)
  }
  let source_handoff = self.first_start.bind(first => {
    first.pending_source_handoff().map(pair => (first, pair.0, pair.1))
  })
  let (projection, guards, successors, prior_waiting_revision) = if previous
    is Some(claim) {
    let (projection, plan, prior_waiting_revision) = match
      self.plan_replacement_model_waiting(
        original, before, reads, store, claim, installed_binding, at, fund, fund_decode,
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    (
      projection,
      plan.guards,
      Array::from_iter(plan.mutations.iter()),
      Some(prior_waiting_revision),
    )
  } else if source_handoff is Some((first, claim, pending)) {
    let binding = match
      run_observation_store_binding(store, self.namespace_id) {
      Ok(binding) => binding
      Err(issue) => return Err(issue)
    }
    let (locator, _) = match
      self.capture.target_resume_in_write(
        host,
        queries,
        self.namespace_id,
        binding,
        first,
        claim,
        replacing=true,
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    let now = (claim.clock)()
    guard @values.epoch_milliseconds_timestamp(now) is Some(at) &&
      @checkpoint.bind_model_checkpoint(
        original.checkpoint.artifact,
        original.scope,
        original.checkpoint.review,
      )
      is Ok(_) else {
      return Err(CustodyLost)
    }
    let next_binding = @host.client_model_checkpoint_resume_binding(
      self.compiled,
      installed_binding,
    )
    let replacement = match
      @host.prepare_client_checkpoint_replacement(
        before,
        locator,
        claim.lease.claim,
        claim.review.resume_binding(),
        binding,
        now,
        original.checkpoint.artifact,
        at,
        fund,
        fund_decode,
        effect_authorization=Some(original.authorization),
        next_binding=Some(next_binding),
        source_update=Some(pending.update),
      ) {
      Ok(value) => value
      Err(ReplacementCapacityExceeded) => return Err(CapacityExceeded)
      Err(ReplacementLeaseEnded) => return Err(Checkpoint(Expired))
      Err(_) => return Err(CustodyLost)
    }
    guard replacement.write_plan((claim.clock)()) is Ok(plan) else {
      return Err(Checkpoint(Expired))
    }
    (
      @host.client_checkpoint_waiting_projection(replacement.next),
      plan.guards,
      Array::from_iter(plan.mutations.iter()),
      Some(replacement.prior_waiting_revision),
    )
  } else {
    let waiting = match
      self.plan_model_waiting_write(
        original, before, installed_binding, at, current, fund_decode, fund, fund_checkpoint,
        fund_encode,
      ) {
      Ok(value) => value
      Err(NotCurrent) => return Err(AuthorizationDenied)
      Err(Waiting(@host.Expired)) => return Err(Checkpoint(Expired))
      Err(_) => return Err(CustodyLost)
    }
    let (run_guard, successors) = @host.client_model_waiting_checkpoint_storage(
      waiting,
    )
    (waiting.projection(), [run_guard], successors, None)
  }
  guard successors
    .iter()
    .find_first(mutation => {
      mutation.target.namespace_name == "client_runs" &&
      mutation.target.key == run_key
    })
    is Some(run_successor) else {
    return Err(CustodyLost)
  }
  if queries.match_journal_plan_guards(guards) is Err(issue) {
    return Err(native_model_waiting_stage_issue(issue))
  }
  let receipt = original.input.receipt
  let scope_index = match
    prepare_native_model_captured_input_scope_index(
      reads,
      receipt,
      @publication.model_invocation_scope_cid(original.scope),
      fund_physical,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let key = match self.capture.read_saved_model_evidence_key(host, reads) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if !current() {
    return Err(AuthorizationDenied)
  }
  let input = match
    store.stage_model_captured_input_in_journal_write(
      borrowed.rows,
      receipt,
      original.input.body,
      self.capture.crypto,
      key,
      fund_physical,
    ) {
    Ok(value) => value
    Err(issue) => return Err(PublicationObservation(issue))
  }
  let checkpoint = original.checkpoint
  let holdings = match
    store.stage_invocation_waiting_holdings_in_journal_write(
      borrowed.rows,
      checkpoint.artifact,
      checkpoint.review,
      checkpoint.continuation,
      self.capture.crypto,
      key,
      fund_physical,
    ) {
    Ok(value) => value
    Err(issue) => return Err(PublicationObservation(issue))
  }
  successors.push(scope_index)
  let journal_plan : @host.ClientJournalPhysicalWritePlan = {
    guards: [],
    mutations: FixedArray::from_array(successors),
    exact_replacement: None,
  }
  if !current() {
    return Err(AuthorizationDenied)
  }
  queries
  .stage_journal_write_plan(journal_plan)
  .map_err(native_model_waiting_stage_issue)
  .bind(_ => {
    if previous is None && source_handoff is Some((_, claim, _)) {
      claim.require_current_replacement((claim.clock)())
    } else {
      Ok(())
    }
  })
  .map(_ => {
    successors.push(input)
    for holding in holdings {
      successors.push(holding)
    }
    {
      waiting: {
        projection,
        revision: run_successor.successor_revision(),
        prior_waiting_revision,
      },
      exact_successors: {
        guards,
        mutations: FixedArray::from_array(successors),
        exact_replacement: None,
      },
    }
  })
}

///|
fn NativeClientMockModelWork::plan_replacement_model_waiting(
  self : Self,
  original : NativeModelWaitingOriginal,
  before : @host.ClientJournalPhysicalRow,
  reads : NativeClientJournalReadAccess,
  store : @publication_store.Store,
  previous : NativeClaimedModelResume,
  installed_binding : @checkpoint.ResumeBinding,
  at : String,
  fund : (Int32, Int32, Int32) -> Bool,
  fund_decode : (@host.ClientRunJournalConstruction) -> Result[
    Unit,
    @host.ClientJournalDecodingIssue,
  ],
) -> Result[
  (
    @host.ClientCheckpointWaitingProjection,
    @host.ClientJournalPhysicalWritePlan,
    Int64,
  ),
  NativeClientRunJournalIssue,
] {
  let binding = @host.client_model_checkpoint_resume_binding(
    self.compiled,
    installed_binding,
  )
  let artifact = original.checkpoint.artifact
  guard previous.permits_entry &&
    @values.timestamp_epoch_milliseconds(at) is Some(now) &&
    @checkpoint.bind_model_checkpoint(
      artifact,
      original.scope,
      original.checkpoint.review,
    )
    is Ok(_) else {
    return Err(CustodyLost)
  }
  let locator_key = @host.client_checkpoint_locator_key(
    @host.client_request_authority_scope_cid(self.request),
    previous.selected.checkpoint_id(),
  )
  let row = match
    (reads.read_bounded)(
      "client_checkpoint_id_index",
      locator_key,
      @host.CLIENT_CHECKPOINT_LOCATOR_BYTES.to_int64(),
    ) {
    Ok(value) => value
    Err(issue) => return Err(Physical(issue))
  }
  let store_binding = match
    run_observation_store_binding(store, self.namespace_id) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let replacement = match
    @host.prepare_client_checkpoint_replacement(
      before,
      { key: locator_key, revision: row.revision, body: row.body, },
      previous.lease.claim,
      binding,
      store_binding,
      now,
      artifact,
      at,
      fund,
      fund_decode,
      effect_authorization=Some(original.authorization),
      model_lease=Some(previous.lease),
      source_update=None,
    ) {
    Ok(value) => value
    Err(ReplacementCapacityExceeded) => return Err(CapacityExceeded)
    Err(ReplacementLeaseEnded) => return Err(Checkpoint(Expired))
    Err(_) => return Err(CustodyLost)
  }
  replacement
  .write_plan(now)
  .map_err(_ => {
    NativeClientRunJournalIssue::Checkpoint(
      NativeClientCheckpointIssue::Expired,
    )
  })
  .map(plan => {
    (
      @host.client_checkpoint_waiting_projection(replacement.next),
      plan,
      replacement.prior_waiting_revision,
    )
  })
}

///|
fn native_model_waiting_stage_issue(
  issue : NativeJournalStageIssue,
) -> NativeClientRunJournalIssue {
  match issue {
    JournalStageConflict(cause) | JournalStageFailed(cause) => cause
  }
}

///|
fn prepare_native_model_captured_input_scope_index(
  rows : NativeClientJournalReadAccess,
  receipt : @host.ClientModelCapturedInputReceipt,
  scope_cid : String,
  fund : (Int64) -> Bool,
) -> Result[@host.ClientJournalPhysicalMutation, NativeClientRunJournalIssue] {
  let target : @host.ClientJournalPhysicalKey = {
    namespace_name: "client_model_call_scopes",
    key: receipt.run_definition_cid,
  }
  read_native_model_captured_input_scope_index(
    rows.read_bounded,
    receipt.run_definition_cid,
    (bytes, nodes, depth) => {
      fund_native_saved_model_parse(rows, bytes, nodes, depth)
    },
  ).bind(before => {
    match
      @model.prepare_model_scope_index_append(
        before.map(row => row.1).unwrap_or([]),
        { scope_cid, input_cid: receipt.cid, },
        fund,
      ) {
      Ok(Some(body)) =>
        Ok({ target, expected_revision: before.map(row => row.0), body, })
      Err(@model.Limit) => Err(CapacityExceeded)
      _ => Err(CustodyLost)
    }
  })
}

///|
// Observe one bounded row and admit its charged contents in that same Read.
fn read_native_model_captured_input_scope_index(
  read : (String, String, Int64) -> Result[
    @sqlite.NativeJournalValue,
    @sqlite.NativeSqliteIssue,
  ],
  definition_cid : String,
  fund : (Int32, Int32, Int32) -> Result[Unit, NativeClientRunJournalIssue],
) -> Result[
  (Int64, Array[@model.ModelScopeIndexLocation])?,
  NativeClientRunJournalIssue,
] {
  match
    read(
      "client_model_call_scopes",
      definition_cid,
      @model.MODEL_SCOPE_INDEX_MAX_BYTES.to_int64(),
    ) {
    Ok(row) =>
      @model.read_model_scope_index(row.revision, row.body, fund, CustodyLost).map(locations => {
          Some((row.revision, locations))
        },
      )
    Err(@sqlite.NotFound) => Ok(None)
    Err(@sqlite.BodyTooLarge) => Err(CustodyLost)
    Err(issue) => Err(Physical(issue))
  }
}
