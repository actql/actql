///|
/// The same live Model Work before dispatch, ready for its original Store
/// and Journal. Neither access nor any acknowledgement is inferred here.
priv struct NativeModelWaitingOriginal {
  scope : @publication.BoundModelInvocationScope
  authorization : @host.ClientEffectCheckpointAuthorization
  input : @infer.CapturedModelInput
  submitted : NativeClientSubmittedIntentRecord
  checkpoint : @host.ClientPreparedModelWaitingMaterial
  source_progress : String
}

///|
/// The configured caller has a durable wait port. Mock/Effect callers keep
/// their existing activation path.
pub fn NativeClientMockModelWork::enable_model_waiting(self : Self) -> Bool {
  guard !self.model_waiting_enabled &&
    !self.open_attempted &&
    !self.closing &&
    !self.closed &&
    self.provider_role is PortableHttp(_) else {
    return false
  }
  self.model_waiting_enabled = true
  true
}

///|
pub fn NativeClientMockModelWork::awaiting_model_approval(self : Self) -> Bool {
  self.model_waiting_enabled &&
  !self.closing &&
  !self.closed &&
  self.scope is Some(_) &&
  self.prepared is Some(_) &&
  self.admission is None &&
  self.entry is None
}

///|
fn NativeClientMockModelWork::prepare_waiting_in_original_read(
  self : Self,
  submitted : NativeClientSubmittedIntentRecord,
  authorities : Array[@checkpoint.ReviewerAuthority],
  installed_limits : @host.ClientModelCheckpointLimits,
  fund : (Int32, Int32, Int32) -> Bool,

) -> Result[NativeModelWaitingOriginal, NativeClientMockModelIssue] {
  if !self.awaiting_model_approval() {
    return Err(ForeignOriginal)
  }
  self
  .observe_model_step_in_original_read(
    physical=false,
    waiting_submission=Some(submitted),
  )
  .bind(_ => {
    defer self.release_observed_step()
    guard self.awaiting_model_approval() &&
      self.active is Some(active) &&
      self.prepared is Some(prepared) &&
      self.scope is Some(scope) &&
      self.account is Some(account) &&
      self.observation_time is Some(at) &&
      @host.client_model_checkpoint_deadline(at, installed_limits)
      is Some(expires_at) else {
      return Err(ForeignOriginal)
    }
    let authorization = match
      @host.prepare_model_waiting_authorization(scope, account, authorities) {
      Ok(value) => value
      Err(_) => return Err(ForeignOriginal)
    }
    let limits = @checkpoint.installed_checkpoint_wire_limits()
    let review = match
      @publication.project_model_invocation_review(
        scope,
        limits.max_wire_bytes,
        limits.max_nodes,
        limits.max_depth,
        fund=Some(fund),
      ) {
      Ok(value) => value
      Err(issue) => return Err(Evidence(issue))
    }
    let fixed = match self.seal_model_input_in_original_read(submitted) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    self.captured_input = Some(Sealed(fixed))
    let continuation = match
      fixed.continuation(active, prepared, submitted.intent, fund) {
      Ok(value) => value
      Err(issue) => return Err(model_captured_input_issue(issue))
    }
    let (wire, cids) = match
      self.capture.with_original_journal_queries((host, queries) => {
        let reads = queries.access()
        host.journal
        .retained(self.request, reads=Some(reads), observe_fresh_run=true)
        .map_err(issue => NativeLocalAdoptionIssue::Journal(issue))
        .bind(run => {
          guard run is Some(run) &&
            !run.cancellation_requested() &&
            self.matches_original_model_journal_run(run) &&
            submitted.owns_model_run(run) &&
            run.source_progress is Some(wire) &&
            @host.client_infer_occurrence_source_receipts(self.graph.occurrence)
            is Ok(required) else {
            return Err(Journal(CustodyLost))
          }
          @host.read_client_run_source_progress_from_graph(
            wire,
            @host.prepared_client_graph(self.compiled.owner),
            @host.CLIENT_RUN_JOURNAL_BODY_BYTES,
            @host.CLIENT_RUN_JOURNAL_BODY_BYTES,
            fund,
          )
          .bind(progress => {
            progress
            .verify_receipts(required)
            .bind(_ => {
              progress.checkpoint_source_captures(run.revision, run.revision)
            })
          })
          .map_err(issue => {
            NativeLocalAdoptionIssue::Journal(
              native_source_progress_issue(issue),
            )
          })
          .map(sources => (wire, sources))
        })
      }) {
      Ok(value) => value
      Err(issue) => return Err(Original(issue))
    }
    @host.prepare_client_model_waiting_material(
      scope,
      review,
      continuation,
      at,
      expires_at,
      installed_limits.max_review_bytes(),
      fund,
      source_captures=cids[:],
    )
    .map_err(_ => NativeClientMockModelIssue::ForeignOriginal)
    .map(checkpoint => {
      scope,
      authorization,
      input: fixed,
      submitted,
      checkpoint,
      source_progress: wire,
    })
  })
}

///|
/// The accepted submission owns the fixed request bytes even when the Run's
/// caller input identity came from a source-free preparation. Match it to the
/// already observed Run before exporting deferred input or continuation.
fn NativeClientSubmittedIntentRecord::owns_model_run(
  self : Self,
  run : NativeClientRunRecord,
) -> Bool {
  self.run_admission is Some(admission) &&
  @host.validate_client_submitted_retained_run(
    self.reference.original,
    (admission.request, admission.run_definition_cid, admission.revision),
    run.request,
    run.definition,
    run.revision,
  )
  is Ok(_)
}

///|
/// Store acknowledgement must still refer to this same live input export.
fn NativeClientMockModelWork::owns_waiting_original(
  self : Self,
  original : NativeModelWaitingOriginal,
) -> Bool {
  guard self.awaiting_model_approval() &&
    self.scope is Some(scope) &&
    physical_equal(scope, original.scope) &&
    self.active is Some(active) &&
    self.prepared is Some(prepared) else {
    return false
  }
  original.input.matches(active, prepared, original.submitted.intent)
}

///|
/// Plan the exact Run successor under the caller's borrowed Journal Write.
/// The same Write must stage the private holdings before returning waiting.
fn NativeClientMockModelWork::plan_model_waiting_write(
  self : Self,
  original : NativeModelWaitingOriginal,
  before : @host.ClientJournalPhysicalRow,
  installed_binding : @checkpoint.ResumeBinding,
  at : String,
  current : () -> Bool,
  fund_decode : (@host.ClientRunJournalConstruction) -> Result[
    Unit,
    @host.ClientJournalDecodingIssue,
  ],
  fund : (Int32, Int32, Int32) -> Bool,
  fund_checkpoint : () -> Bool,
  fund_encode : (Int32, Int32, Int32) -> Result[
    Unit,
    @host.ClientJournalEncodingIssue,
  ],
) -> Result[
  @host.ClientModelWaitingCheckpointWrite,
  @host.ClientModelWaitingCheckpointIssue,
] {
  @host.prepare_client_model_waiting_checkpoint_write(
    self.request,
    self.compiled,
    self.definition,
    before,
    original.checkpoint.artifact,
    original.scope,
    original.checkpoint.review,
    @host.client_model_checkpoint_resume_binding(
      self.compiled,
      installed_binding,
    ),
    at,
    current,
    fund_decode,
    fund,
    fund_checkpoint,
    fund_encode,
    authorization=Some(original.authorization),
    require_recovery_materials=true,
  )
}
