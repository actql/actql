///|
/// The same live Model Work before dispatch, ready for its original Store
/// and Journal. Neither access nor any acknowledgement is inferred here.
priv struct NativeModelWaitingOriginal {
  scope : @publication.BoundModelInvocationScope
  authorization : @host.ClientEffectCheckpointAuthorization
  input : @infer.DeferredModelInput
  checkpoint : @host.ClientPreparedModelWaitingMaterial
  source_captures : Array[@publication_store.NativeModelWaitingSourceCapture]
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
  file_work : NativeClientRelationFileWork?,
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
    let fixed = match
      @infer.prepare_deferred_model_input(
        active,
        prepared,
        submitted.intent,
        fund,
      ) {
      Ok(value) => value
      Err(issue) => return Err(Model(@infer.Input(@local.RetainedInput(issue))))
    }
    let source_captures = match file_work {
      None => []
      Some(work) =>
        match work.capture_model_waiting_sources(self) {
          Ok(value) => value
          Err(issue) => return Err(issue)
        }
    }
    let cids = source_captures.map(source => source.cid)
    @host.prepare_client_model_waiting_material(
      scope,
      review,
      fixed.continuation_wire,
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
      checkpoint,
      source_captures,
    })
  })
}

///|
/// The accepted submission owns the fixed request bytes even when the Run's
/// caller input identity came from a source-free preparation. Match it to the
/// already observed Run before exporting deferred input or continuation.
fn NativeClientSubmittedIntentRecord::owns_model_waiting_run(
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
  @infer.prepared_input_export_matches(
    active,
    prepared,
    original.input.input_export,
  )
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
