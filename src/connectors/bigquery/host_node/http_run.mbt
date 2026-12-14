///|
priv suberror BigQueryHttpFailure {
  HttpFailure(@node_journal.HostError)
}

///|
type HttpSendResult = Result[Unit, @node_journal.HostError]

///|
priv struct RecordedHttpFailure {
  cause : @node_journal.HostError
}

///|
priv struct BigQueryHttpRun {
  limits : BigQueryHttpLimits
  ports : BigQueryHttpPorts
  progress : @http.HttpReadProgress
  mut read : @bigquery_read.Read?
  mut job : @bigquery_read.JobRead?
  mut processing : Bool
  mut binding_open : Bool
  mut transport_bound : Bool
  mut last_observation : JsBigQueryHttpValue?
  mut last_exchange : JsBigQueryHttpValue?
  mut recording_failure : RecordedHttpFailure?
  mut send_failure : RecordedHttpFailure?
}

///|
fn[T] http_ok(
  result : Result[T, @node_journal.HostError],
) -> T raise BigQueryHttpFailure {
  match result {
    Ok(value) => value
    Err(cause) => raise HttpFailure(cause)
  }
}

///|
fn[T, Issue] provider_ok(
  result : Result[T, Issue],
) -> T raise BigQueryHttpFailure {
  match result {
    Ok(value) => value
    Err(issue) => raise HttpFailure(provider_http_error(issue))
  }
}

///|
fn refuse_http(code : String) -> BigQueryHttpFailure {
  HttpFailure(@node_journal.coded_error(code))
}

///|
async fn BigQueryHttpRun::current(
  self : Self,
) -> Unit raise BigQueryHttpFailure {
  http_ok(await_http_port(self.ports.current))
}

///|
fn[Issue] BigQueryHttpRun::record_failure(self : Self, issue : Issue) -> Unit {
  self.recording_failure = Some({ cause: provider_http_error(issue), })
}

///|
async fn BigQueryHttpRun::send_request(
  self : Self,
  job : @bigquery_read.JobRead,
  request : @bigquery_read.JobRequest,
  authorization : JsBigQueryHttpValue,
) -> Unit raise BigQueryHttpFailure {
  let sequence = @bigquery_read.job_request_sequence(request)
  let http_method = @bigquery_read.job_request_method(request)
  let path = @bigquery_read.job_request_path(request)
  let body = @bigquery_read.job_request_body(request)
  self.current()
  provider_ok(@bigquery_read.attempt_job_request(job, request))
  self.progress.attempt()
  let response = match
    await_http_port(() => {
      (self.ports.send)(
        authorization,
        http_method,
        path,
        body,
        self.limits.max_request_bytes,
        self.limits.query.description.max_bytes,
      )
    }) {
    Ok(response) => response
    Err(cause) => {
      self.progress.lose_response()
      match @bigquery_read.mark_job_response_unknown(job, request) {
        Err(TransportUnknown) | Ok(_) => ()
        Err(issue) => self.record_failure(issue)
      }
      raise HttpFailure(cause)
    }
  }
  self.last_observation = Some(response)
  let wire = response_body(response)
  let ticket = provider_ok(
    @bigquery_read.charge_job_response(
      job,
      request,
      response_status(response),
      wire,
    ),
  )
  self.progress.receive(wire.length())
  self.current()
  let decoded = match
    @node_journal.attempt(() => {
      match @http.http_read_coding(response_encoding(response)) {
        Some(Identity) => wire
        Some(Gzip) =>
          (self.ports.gunzip)(wire, self.limits.query.description.max_bytes)
        None => {
          @node_journal.abort_write(
            @node_journal.coded_error("UnsupportedBigQueryResponseEncoding"),
          )
          panic()
        }
      }
    }) {
    Ok(decoded) => decoded
    Err(cause) => {
      match @bigquery_read.reject_job_response(job, ticket) {
        Err(InvalidResponse) | Ok(_) => ()
        Err(issue) => self.record_failure(issue)
      }
      raise HttpFailure(cause)
    }
  }
  self.progress.decode(decoded.length())
  self.current()
  provider_ok(@bigquery_read.accept_charged_job_response(job, ticket, decoded))
  self.last_exchange = Some(
    make_http_exchange(
      sequence,
      http_method,
      path,
      response,
      (self.ports.sha256)(wire),
      (self.ports.sha256)(decoded),
    ),
  )
}

///|
async fn BigQueryHttpRun::submit(
  self : Self,
  job : @bigquery_read.JobRead,
  request : @bigquery_read.JobRequest,
  record : @bigquery_read.JobOriginalRecord,
  initial : JsBigQueryHttpValue,
) -> Unit raise BigQueryHttpFailure {
  if !@bigquery_read.job_original_record_matches_request(job, request, record) {
    raise refuse_http("ForeignBigQueryOriginalJob")
  }
  if !self.progress.open_original() {
    raise refuse_http("BigQueryOriginalJobAlreadyAttempted")
  }
  let pending : Ref[@js_async.Promise[HttpSendResult]?] = Ref(None)
  let start_send = fn() {
    if !self.progress.claim_original() {
      @node_journal.abort_write(
        @node_journal.coded_error("BigQueryOriginalJobAlreadyAttempted"),
      )
    }
    if !@bigquery_read.job_original_record_matches_request(job, request, record) {
      @node_journal.abort_write(
        @node_journal.coded_error("ForeignBigQueryOriginalJob"),
      )
    }
    let send : @js_async.Promise[HttpSendResult] = @js_async.Promise::from_async(() => {
        try {
          self.send_request(job, request, initial)
          Ok(())
        } catch {
          HttpFailure(cause) => Err(cause)
        }
      },
    )
    pending.val = Some(send)
    original_send_handle(send, result => {
      match result {
        Ok(_) => ()
        Err(cause) => @node_journal.abort_write(cause)
      }
    })
  }
  let wire = @bigquery_read.job_original_record_wire(record)
  let original_outcome : Result[JsBigQueryHttpValue, @node_journal.HostError] = @node_journal.await_host(
    (accept, refuse) => {
      settle_original_port(
        () => (self.ports.original)(job, request, record, wire, start_send),
        () => ignore(self.progress.close_original()),
        accept,
        refuse,
      )
    },
    cause => cause,
    @node_journal.coded_error("BigQueryHttpInterrupted"),
  ) catch {
    _ => Err(@node_journal.coded_error("BigQueryHttpInterrupted"))
  }
  let sent = self.progress.close_original()
  // Drain the original physical send even when its caller returned or threw.
  // The callback's error is primary; an unawaited send still retains its error.
  if pending.val is Some(send) {
    let result = send.wait() catch {
      _ => Err(@node_journal.coded_error("BigQueryHttpInterrupted"))
    }
    if result is Err(cause) {
      self.send_failure = Some({ cause, })
      if original_outcome is Ok(_) {
        raise HttpFailure(cause)
      }
    }
  }
  ignore(http_ok(original_outcome))
  if !sent {
    raise refuse_http("BigQueryOriginalJobUnresolved")
  }
}

///|
async fn BigQueryHttpRun::execute(
  self : Self,
  prepared : @bigquery_read.PreparedRead,
  row_run : @rows.RowRun,
  original_job : @catalog.QueryJob,
) -> JsBigQueryHttpValue raise BigQueryHttpFailure {
  self.current()
  let initial = http_ok(await_http_port(self.ports.initial))
  self.current()
  http_ok(
    @node_journal.attempt(() => {
      (self.ports.open)(initial, self.limits.max_secret_bytes)
    }),
  )
  self.binding_open = true
  let read = provider_ok(
    @bigquery_read.borrow_accounted_read(
      prepared,
      row_run,
      original_job,
      self.limits.query,
      self.limits.max_pages,
    ),
  )
  self.read = Some(read)
  provider_ok(
    @bigquery_read.bind_borrowed_read_transport(read, () => {
      (self.ports.close)() && !self.processing
    }),
  )
  self.transport_bound = true
  let job = provider_ok(
    @bigquery_read.prepare_job_read(
      read,
      self.limits.maximum_bytes_billed,
      self.limits.max_results,
      self.limits.timeout_ms,
      self.limits.max_requests,
      self.limits.max_request_bytes,
    ),
  )
  self.job = Some(job)
  let record = provider_ok(
    @bigquery_read.job_original_record(job, {
      max_bytes: self.limits.max_request_bytes,
      max_nodes: self.limits.query.description.max_nodes,
      max_depth: self.limits.query.description.max_depth,
      max_job_bytes: self.limits.query.max_job_bytes,
      max_material_bytes: self.limits.max_request_bytes,
    }),
  )
  let progression = @http.drive_http_pages(
    _ => @bigquery_read.next_job_request(job).map_err(provider_http_error),
    async fn(request, _) {
      try {
        let sequence = @bigquery_read.job_request_sequence(request)
        if sequence == 0 {
          self.submit(job, request, record, initial)
        } else {
          let authorization = http_ok(
            await_http_port(() => (self.ports.authorization)(sequence, initial)),
          )
          self.send_request(job, request, authorization)
          if @http.http_read_poll_delay(
              FollowUpReceived,
              self.limits.poll_delay_ms,
            )
            is Some(milliseconds) {
            http_ok(
              await_http_port(() => (self.ports.wait_after_read)(milliseconds)),
            )
          }
        }
        Ok(())
      } catch {
        HttpFailure(cause) => Err(cause)
      }
    },
  ) catch {
    _ => Err(@node_journal.coded_error("BigQueryHttpInterrupted"))
  }
  http_ok(progression)
  if !@bigquery_read.job_read_complete(job) {
    raise refuse_http("BigQueryReadIncomplete")
  }
  let (project, job_id, location) = @catalog.query_job_reference(
    @bigquery_read.job_read_original(job),
  )
  let (pages, rows) = @bigquery_read.result_read_usage(read)
  let (exchanges, wire_bytes, decoded_bytes) = self.progress.usage()
  make_read_success(
    project,
    job_id,
    location,
    pages,
    rows,
    exchanges,
    wire_bytes,
    decoded_bytes,
    match self.last_exchange {
      Some(exchange) => exchange
      None => no_http_exchange()
    },
  )
}

///|

///|
fn BigQueryHttpRun::finish(
  self : Self,
  execution : Result[JsBigQueryHttpValue, @node_journal.HostError],
) -> JsBigQueryHttpValue {
  if execution is Err(_) && self.read is Some(read) {
    @bigquery_read.interrupt_result_read(read)
  }
  self.processing = false
  let mut stopped = !self.binding_open
  let cleanup = @node_journal.attempt(() => {
    if self.transport_bound {
      (self.ports.retire)(self.read.unwrap())
      stopped = true
    } else {
      if self.binding_open {
        stopped = (self.ports.close)()
      }
      if self.read is Some(read) {
        (self.ports.retire)(read)
      }
    }
  })
  let cause = match execution {
    Err(cause) => cause
    Ok(success) =>
      match cleanup {
        Ok(_) if stopped => return success
        Ok(_) => @node_journal.coded_error("BigQueryReadCleanupPending")
        Err(cause) => http_cleanup_error(cause)
      }
  }
  let done = self.job is Some(job) && @bigquery_read.job_read_remote_done(job)
  let outcome = match self.progress.end(stopped, done) {
    NotStarted => "not_started"
    Stopped => "stopped"
    Unknown => "unknown"
  }
  let details = []
  if self.last_observation is Some(response) {
    details.push(make_http_detail("observation", response, false))
  }
  if self.recording_failure is Some(failure) {
    details.push(make_http_detail("recordingFailure", failure.cause, false))
  }
  if self.send_failure is Some(failure) {
    details.push(make_http_detail("sendFailure", failure.cause, false))
  }
  if cleanup is Err(failure) {
    details.push(make_http_detail("cleanupFailure", failure, false))
  }
  if self.job is Some(job) {
    let (project, job_id, location) = @catalog.query_job_reference(
      @bigquery_read.job_read_original(job),
    )
    details.push(
      make_http_detail(
        "originalJob",
        make_original_job(project, job_id, location),
        true,
      ),
    )
  }
  make_read_failure(cause, outcome, FixedArray::from_array(details[:]))
}

///|
pub fn run_http(
  prepared : @bigquery_read.PreparedRead,
  row_run : @rows.RowRun,
  original_job : @catalog.QueryJob,
  bounds : JsBigQueryHttpValue,
  physical_ports : JsBigQueryHttpValue,
) -> @js_async.Promise[JsBigQueryHttpValue] {
  let limits = read_http_limits(bounds) catch {
    HttpFailure(cause) => return reject_http_run(cause)
  }
  let run : BigQueryHttpRun = {
    limits,
    ports: http_ports(physical_ports),
    progress: @http.HttpReadProgress::new(),
    read: None,
    job: None,
    processing: true,
    binding_open: false,
    transport_bound: false,
    last_observation: None,
    last_exchange: None,
    recording_failure: None,
    send_failure: None,
  }
  @js_async.Promise::from_async(() => {
    let result = Ok(run.execute(prepared, row_run, original_job)) catch {
      HttpFailure(cause) => Err(cause)
    }
    run.finish(result)
  })
}
