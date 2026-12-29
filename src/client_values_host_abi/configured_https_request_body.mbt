///|
/// The transport feeds bytes into the same bounded Request preparation that
/// the installed Submit consumes. The owner retains partial physical returns.
struct ConfiguredHttpsRequestBody {
  original : InstalledLocalRuntime
  input : InstalledLocalSubmissionInput
  work : InstalledLocalSubmission
  lane : @client.ClientHttpRequestBodyLane
  mut phase : ConfiguredHttpsRequestBodyPhase
}

///|
priv enum ConfiguredHttpsRequestBodyPhase {
  Reading
  Prepared
  Submitted
  Returning
  Closed
}

///|
#export_name("clientBeginConfiguredHttpsRequestBody")
pub fn client_begin_configured_https_request_body(
  original : InstalledLocalRuntime,
  signal : @js_async.AbortSignal,
  operation : String,
) -> @js_async.Promise[
  Result[(ConfiguredHttpsRequestBody, Bool), InstalledLocalRuntimeIssue],
] {
  @js_async.Promise::from_async(
    () => {
      let lane = @client.client_http_request_body_lane(operation, target_read_active=() => {
        original.active_target_checkpoint() is Some(_)
      })
      original
      .admit_configured_https_request_body(lane, operation)
      .map(body => (body, body.lane is Submit))
    },
    abort_signal=signal,
  )
}

///|
async fn InstalledLocalRuntime::acquire_configured_https_body_turn(
  self : Self,
  journal : @installed_host.NativeLocalJournalCapture,
  lane : @client.ClientHttpRequestBodyLane,
  operation : String,
) -> Result[Unit, InstalledLocalRuntimeIssue] {
  let available = () => {
    self.active_run_control_store() is None || self.submission_return_blocked()
  }
  while true {
    self.https_body_turn.acquire()
    if self.installed_read_return_issue(journal) is Some(issue) {
      self.https_body_turn.release()
      return Err(Adoption(issue))
    }
    // A second signed batch needs its own Read. A Model resume can
    // yield the Journal before the physical reply, but cannot lend the
    // active Run's control Read or its Account to another answer.
    let independent_answer = lane is Independent &&
      operation == "resolve" &&
      self.foreground_submission() is Some(work) &&
      work.model.resume_reference is Some(_) &&
      !self.submission_return_blocked()
    if (!(lane is Submit) && !independent_answer) ||
      (!journal.original_read_is_entered() && available()) {
      return Ok(())
    }
    // Leave the turn available to cancellation and other controls.
    self.https_body_turn.release()
    if self.await_installed_original_read_return(journal, available)
      is Err(issue) {
      return Err(issue)
    }
  } nobreak {
    Err(Adoption(Closed))
  }
}

///|
async fn InstalledLocalRuntime::admit_configured_https_request_body(
  self : Self,
  lane : @client.ClientHttpRequestBodyLane,
  operation : String,
) -> Result[ConfiguredHttpsRequestBody, InstalledLocalRuntimeIssue] {
  guard self.journal is Some(journal) else { return Err(Adoption(Closed)) }
  if self.acquire_configured_https_body_turn(journal, lane, operation)
    is Err(issue) {
    return Err(issue)
  }
  let mut opened = false
  let first = self.begin_configured_https_request_body(lane, () => {
    opened = true
    self.open_configured_https_request_body(lane)
  })
  // The body has not acquired a Request or consumed any input. Returning
  // after a failed preparation would require that same body's own cleanup.
  guard !opened &&
    self.configured_https_scope is Some(_) &&
    self.https_body is None &&
    first is Err(Adoption(OriginalReadContended)) else {
    return first
  }
  if self.await_installed_original_read_return(journal, () => true)
    is Err(issue) {
    return Err(issue)
  }
  if self.acquire_configured_https_body_turn(journal, lane, operation)
    is Err(issue) {
    return Err(issue)
  }
  self.begin_configured_https_request_body(lane, () => {
    self.open_configured_https_request_body(lane)
  })
}

///|
fn InstalledLocalRuntime::begin_configured_https_request_body(
  original : InstalledLocalRuntime,
  lane : @client.ClientHttpRequestBodyLane,
  open : () -> Result[ConfiguredHttpsRequestBody, InstalledLocalRuntimeIssue],
) -> Result[ConfiguredHttpsRequestBody, InstalledLocalRuntimeIssue] {
  let active = original.active_run_control_store() is Some(_)
  guard original.configured_https_scope is Some(_) &&
    original.https_body is None &&
    (!active || lane is SourceControl) else {
    original.https_body_turn.release()
    return Err(Adoption(OriginalResourceScopePending))
  }
  if !active &&
    original.journal is Some(journal) &&
    journal.original_read_is_entered() {
    original.https_body_turn.release()
    return Err(
      Adoption(
        journal.original_read_return_issue().unwrap_or(OriginalReadContended),
      ),
    )
  }
  // Acquire the original control Read before retaining a request body. A
  // stopped Work may still own cleanup without an active control Read.
  // The lane belongs to the wire operation. Streaming can yield between
  // preparation and return, so each phase selects the current control Read.
  let prepared = original.prepare_configured_https_in_original_scope(lane, open)
  if prepared is Err(_) {
    match original.https_body {
      Some(body) => ignore(body.close())
      None => original.https_body_turn.release()
    }
  }
  prepared
}

///|
fn InstalledLocalRuntime::open_configured_https_request_body(
  original : InstalledLocalRuntime,
  lane : @client.ClientHttpRequestBodyLane,
) -> Result[ConfiguredHttpsRequestBody, InstalledLocalRuntimeIssue] {
  guard original.connections.connect() is Some(lease) else {
    return Err(Adoption(OriginalResourceScopePending))
  }
  let input : InstalledLocalSubmissionInput = { admitted_intent: None, }
  guard original.read.prepare_local_request_scope(input) is Some(scope) else {
    lease.seal()
    lease.release()
    return Err(Adoption(Closed))
  }
  let work = new_installed_local_submission(lease, scope)
  let body = { original, input, work, lane, phase: Reading, }
  original.https_body = Some(body)
  work
  .begin_request_preparation(
    input,
    @client.client_local_resource_policy(),
    original.request_limits,
    grow_window=(
        lane is SourceControl && original.active_run_control_store() is Some(_)
      ) ||
      original.has_yielded_submission(),
  )
  .map_err(issue => Submission(issue))
  .bind(_ => body.park_request().map(_ => body))
}

///|
fn ConfiguredHttpsRequestBody::park_request(
  self : Self,
) -> Result[Unit, InstalledLocalRuntimeIssue] {
  guard self.work.scope.original_execution() is Some((host, execution)) else {
    return Err(Adoption(OriginalResourceScopePending))
  }
  host
  .resize_retained_request_waiting_holdings(execution, true)
  .map_err(issue => Submission(RequestScope(@installed_arena.Execution(issue))))
}

///|
fn ConfiguredHttpsRequestBody::with_preparation(
  self : Self,
  action : (@client.ClientRequestPreparation[InstalledLocalSubmissionInput]) -> Result[
    Unit,
    @client.ClientRequestPreparationIssue,
  ],
) -> Result[Unit, InstalledLocalRuntimeIssue] {
  guard self.phase is Reading &&
    !self.work.entered &&
    self.work.parent is Some(parent) else {
    return Err(Adoption(Closed))
  }
  self.original.prepare_configured_https_in_original_scope(self.lane, () => {
    self.work
    .with_request_scope(() => action(parent))
    .map_err(issue => Submission(issue))
    .bind(value => {
      value
      .map_err(issue => Submission(Request(issue)))
      .bind(_ => self.park_request())
    })
  })
}

///|
#export_name("clientReserveConfiguredHttpsRequestBody")
pub fn client_reserve_configured_https_request_body(
  body : ConfiguredHttpsRequestBody,
  bytes : Int32,
  chunks : Int32,
  quantum : Int32,
  wire_limit : Int32,
) -> Result[Unit, InstalledLocalRuntimeIssue] {
  body.with_preparation(parent => {
    @client.reserve_request_http_input(
      parent,
      body.input,
      bytes,
      chunks,
      quantum,
      wire_limit,
    )
  })
}

///|
#export_name("clientPrepareConfiguredHttpsRequestBody")
pub fn client_prepare_configured_https_request_body(
  body : ConfiguredHttpsRequestBody,
  wire : String,
) -> Result[Unit, InstalledLocalRuntimeIssue] {
  body
  .with_preparation(parent => {
    @client.prepare_request_http_json(parent, body.input, wire)
  })
  .map(_ => body.phase = Prepared)
}

///|
fn ConfiguredHttpsRequestBody::take(
  self : Self,
) -> Result[Unit, InstalledLocalRuntimeIssue] {
  let original = self.original
  guard self.phase is Prepared &&
    self.lane is Submit &&
    original.foreground_submission() is None else {
    return Err(Adoption(Closed))
  }
  self.phase = Submitted
  original.https_body = None
  ignore(original.retain_submission(self.work))
  original.https_body_turn.release()
  Ok(())
}

///|
fn ConfiguredHttpsRequestBody::close(
  self : Self,
) -> Result[Unit, InstalledLocalRuntimeIssue] {
  match self.phase {
    Submitted | Closed => Ok(())
    Returning =>
      self.original.prepare_configured_https_in_original_scope(self.lane, () => {
        self.close_preparation()
      })
    Reading | Prepared => {
      self.phase = Returning
      defer self.original.https_body_turn.release()
      self.original.prepare_configured_https_in_original_scope(self.lane, () => {
        self.close_preparation()
      })
    }
  }
}

///|
fn ConfiguredHttpsRequestBody::close_preparation(
  self : Self,
) -> Result[Unit, InstalledLocalRuntimeIssue] {
  let work = self.work
  if work.parent is Some(_) && !work.entered {
    match work.scope.enter() {
      Err(issue) => return Err(Submission(RequestScope(issue)))
      Ok(_) => work.entered = true
    }
  }
  work
  .close()
  .map_err(issue => Submission(issue))
  .map(_ => {
    work.connection.seal()
    work.connection.release()
    self.original.https_body = None
    if self.original.journal is Some(journal) {
      journal.notify_original_read_return()
    }
    self.phase = Closed
  })
}

///|
#export_name("clientCloseConfiguredHttpsRequestBody")
pub fn client_close_configured_https_request_body(
  body : ConfiguredHttpsRequestBody,
) -> Result[Unit, InstalledLocalRuntimeIssue] {
  body.close()
}

///|
fn[T] InstalledLocalRuntime::prepare_configured_https_in_original_scope(
  self : Self,
  lane : @client.ClientHttpRequestBodyLane,
  prepare : () -> Result[T, InstalledLocalRuntimeIssue],
) -> Result[T, InstalledLocalRuntimeIssue] {
  if lane is SourceControl && self.active_run_control_store() is Some(_) {
    self
    .with_installed_source_control_read(journal => {
      journal.outside_original_read(prepare)
    })
    .bind(value => value)
    .map_err(issue => Adoption(issue))
    .bind(value => value)
  } else {
    prepare()
  }
}
