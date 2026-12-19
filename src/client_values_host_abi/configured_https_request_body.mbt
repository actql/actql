///|
/// The transport feeds bytes into the same bounded Request preparation that
/// the installed Submit consumes. The owner retains partial physical returns.
struct ConfiguredHttpsRequestBody {
  original : InstalledLocalRuntime
  input : InstalledLocalSubmissionInput
  work : InstalledLocalSubmission
  mut ready : Bool
  mut transferred : Bool
  mut owns_turn : Bool
}

///|
#export_name("clientBeginConfiguredHttpsRequestBody")
pub fn client_begin_configured_https_request_body(
  original : InstalledLocalRuntime,
  signal : @js_async.AbortSignal,
) -> @js_async.Promise[
  Result[ConfiguredHttpsRequestBody, InstalledLocalRuntimeIssue],
] {
  @js_async.Promise::from_async(
    () => {
      original.https_body_turn.acquire()
      original.begin_configured_https_request_body()
    },
    abort_signal=signal,
  )
}

///|
fn InstalledLocalRuntime::begin_configured_https_request_body(
  original : InstalledLocalRuntime,
) -> Result[ConfiguredHttpsRequestBody, InstalledLocalRuntimeIssue] {
  guard original.configured_https_scope is Some(_) &&
    original.https_body is None &&
    original.submission is None &&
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
    ready: false,
    transferred: false,
    owns_turn: true,
  }
  original.https_body = Some(body)
  work
  .begin_request_preparation(
    input,
    @client.client_local_resource_policy(),
    original.request_limits,
  )
  .map(_ => body)
  .map_err(issue => {
    ignore(body.close())
    InstalledLocalRuntimeIssue::Submission(issue)
  })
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
