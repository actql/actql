///|
/// The transport feeds bytes into the same bounded Request preparation that
/// the installed Submit consumes. The owner retains partial physical returns.
struct ConfiguredHttpsRequestBody {
  original : InstalledLocalRuntime
  input : InstalledLocalSubmissionInput
  work : InstalledLocalSubmission
  control : Bool
  mut ready : Bool
  mut transferred : Bool
  mut owns_turn : Bool
}

///|
#export_name("clientBeginConfiguredHttpsRequestBody")
pub fn client_begin_configured_https_request_body(
  original : InstalledLocalRuntime,
  signal : @js_async.AbortSignal,
  operation : String,
) -> @js_async.Promise[
  Result[ConfiguredHttpsRequestBody, InstalledLocalRuntimeIssue],
] {
  @js_async.Promise::from_async(
    () => {
      original.https_body_turn.acquire()
      original.begin_configured_https_request_body(operation)
    },
    abort_signal=signal,
  )
}

///|
fn InstalledLocalRuntime::begin_configured_https_request_body(
  original : InstalledLocalRuntime,
  operation : String,
) -> Result[ConfiguredHttpsRequestBody, InstalledLocalRuntimeIssue] {
  let control = original.submission is Some(_) &&
    (
      operation == "lookup-submission" ||
      operation == "attach" ||
      operation == "status" ||
      operation == "wait" ||
      operation == "cancel" ||
      operation == "lookup-cancellation"
    )
  guard original.configured_https_scope is Some(_) &&
    original.https_body is None &&
    (original.submission is None || control) &&
    original.connections.connect() is Some(lease) else {
    original.https_body_turn.release()
    return Err(Adoption(OriginalResourceScopePending))
  }
  let input : InstalledLocalSubmissionInput = { admitted_intent: None, }
  guard original.read.prepare_local_request_scope(input) is Some(scope) else {
    lease.seal()
    lease.release()
    original.https_body_turn.release()
    return Err(Adoption(Closed))
  }
  let work = new_installed_local_submission(lease, scope)
  let body = {
    original,
    input,
    work,
    control,
    ready: false,
    transferred: false,
    owns_turn: true,
  }
  original.https_body = Some(body)
  let prepared = body.prepare_in_original_scope(() => {
    work
    .begin_request_preparation(
      input,
      @client.client_local_resource_policy(),
      original.request_limits,
      grow_window=control,
    )
    .map_err(issue => Submission(issue))
  })
  if prepared is Err(_) {
    ignore(body.close())
  }
  prepared.map(_ => body)
}

///|
fn ConfiguredHttpsRequestBody::with_preparation(
  self : Self,
  action : (@client.ClientRequestPreparation[InstalledLocalSubmissionInput]) -> Result[
    Unit,
    @client.ClientRequestPreparationIssue,
  ],
) -> Result[Unit, InstalledLocalRuntimeIssue] {
  guard self.original.https_body is Some(original) &&
    physical_equal(self, original) &&
    !self.ready &&
    !self.work.entered &&
    self.work.parent is Some(parent) else {
    return Err(Adoption(Closed))
  }
  self.prepare_in_original_scope(() => {
    self.work.scope
    .enter()
    .map_err(issue => Submission(RequestScope(issue)))
    .bind(_ => {
      self.work.entered = true
      let observed = action(parent).map_err(issue => Submission(Request(issue)))
      self.work.scope
      .leave()
      .map_err(issue => Submission(RequestScope(issue)))
      .bind(_ => {
        self.work.entered = false
        observed
      })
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
  .map(_ => body.ready = true)
}

///|
fn ConfiguredHttpsRequestBody::take(
  self : Self,
  original : InstalledLocalRuntime,
) -> Result[Unit, InstalledLocalRuntimeIssue] {
  guard original.https_body is Some(owner) &&
    physical_equal(self, owner) &&
    self.ready &&
    !self.control &&
    original.submission is None else {
    return Err(Adoption(Closed))
  }
  original.https_body = None
  original.submission = Some(self.work)
  self.release_turn()
  self.transferred = true
  Ok(())
}

///|
fn ConfiguredHttpsRequestBody::close(
  self : Self,
) -> Result[Unit, InstalledLocalRuntimeIssue] {
  if self.transferred ||
    !(self.original.https_body is Some(owner) && physical_equal(self, owner)) {
    return Ok(())
  }
  defer self.release_turn()
  self.prepare_in_original_scope(() => self.close_preparation())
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
  })
}

///|
fn ConfiguredHttpsRequestBody::release_turn(self : Self) -> Unit {
  if self.owns_turn {
    self.owns_turn = false
    self.original.https_body_turn.release()
  }
}

///|
#export_name("clientCloseConfiguredHttpsRequestBody")
pub fn client_close_configured_https_request_body(
  body : ConfiguredHttpsRequestBody,
) -> Result[Unit, InstalledLocalRuntimeIssue] {
  body.close()
}

///|
fn[T] InstalledLocalRuntime::with_configured_https_control_read(
  self : Self,
  observe : (@installed_host.NativeLocalJournalCapture) -> T,
) -> Result[T, @installed_host.NativeLocalAdoptionIssue] {
  guard self.journal is Some(journal) else { return Err(Closed) }
  match self.submission {
    None => journal.with_original_read(_ => observe(journal))
    Some(submission) => {
      guard submission.publication_store.operation is Some(operation) else {
        return Err(OriginalResourceScopePending)
      }
      operation.with_original_source_control_read(observe)
    }
  }
}

///|
fn[T] ConfiguredHttpsRequestBody::prepare_in_original_scope(
  self : Self,
  prepare : () -> Result[T, InstalledLocalRuntimeIssue],
) -> Result[T, InstalledLocalRuntimeIssue] {
  if self.control && self.original.submission is Some(_) {
    self.original
    .with_configured_https_control_read(journal => {
      journal.outside_original_read(prepare)
    })
    .bind(value => value)
    .map_err(issue => Adoption(issue))
    .bind(value => value)
  } else {
    prepare()
  }
}
