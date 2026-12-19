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
  Result[ConfiguredHttpsRequestBody, InstalledLocalRuntimeIssue],
] {
  @js_async.Promise::from_async(
    () => {
      original.https_body_turn.acquire()
      original.begin_configured_https_request_body(
        @client.client_http_request_body_lane(operation),
      )
    },
    abort_signal=signal,
  )
}

///|
fn InstalledLocalRuntime::begin_configured_https_request_body(
  original : InstalledLocalRuntime,
  requested : @client.ClientHttpRequestBodyLane,
) -> Result[ConfiguredHttpsRequestBody, InstalledLocalRuntimeIssue] {
  let lane = if original.submission is Some(_) {
    requested
  } else {
    @client.Independent
  }
  guard original.configured_https_scope is Some(_) &&
    original.https_body is None &&
    (original.submission is None || lane is SourceControl) &&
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
  let body = { original, input, work, lane, phase: Reading, }
  original.https_body = Some(body)
  let prepared = body.prepare_in_original_scope(() => {
    work
    .begin_request_preparation(
      input,
      @client.client_local_resource_policy(),
      original.request_limits,
      grow_window=lane is SourceControl ||
        original.retained_carrier_cleanup is Some(_),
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
  guard self.phase is Reading &&
    !self.work.entered &&
    self.work.parent is Some(parent) else {
    return Err(Adoption(Closed))
  }
  self.prepare_in_original_scope(() => {
    self.work
    .with_request_scope(() => action(parent))
    .map_err(issue => Submission(issue))
    .bind(value => value.map_err(issue => Submission(Request(issue))))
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
    self.lane is Independent &&
    original.submission is None else {
    return Err(Adoption(Closed))
  }
  self.phase = Submitted
  original.https_body = None
  original.submission = Some(self.work)
  original.https_body_turn.release()
  Ok(())
}

///|
fn ConfiguredHttpsRequestBody::close(
  self : Self,
) -> Result[Unit, InstalledLocalRuntimeIssue] {
  match self.phase {
    Submitted | Closed => Ok(())
    Returning => self.prepare_in_original_scope(() => self.close_preparation())
    Reading | Prepared => {
      self.phase = Returning
      defer self.original.https_body_turn.release()
      self.prepare_in_original_scope(() => self.close_preparation())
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
  if self.lane is SourceControl && self.original.submission is Some(_) {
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
