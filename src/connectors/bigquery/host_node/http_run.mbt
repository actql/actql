///|
priv suberror BigQueryHttpFailure {
  HttpFailure(@node_journal.HostError)
}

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
  lifetime : @query_host.QueryLifetime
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
  let response = http_ok(
    @query_host.send_query_request(
      self.progress,
      () => await_http_port(self.ports.current),
      () => {
        @bigquery_read.attempt_job_request(job, request).map_err(
          provider_http_error,
        )
      },
      () => {
        await_http_port(() => {
          (self.ports.send)(
            authorization,
            http_method,
            path,
            body,
            self.limits.max_request_bytes,
            self.limits.query.description.max_bytes,
          )
        })
      },
      () => {
        match @bigquery_read.mark_job_response_unknown(job, request) {
          Err(TransportUnknown) | Ok(_) => ()
          Err(issue) => self.record_failure(issue)
        }
      },
    ),
  )
  self.last_observation = Some(response)
  let (wire_sha, decoded_sha) = http_ok(
    @query_host.admit_query_response(
      self.progress,
      response_body(response),
      () => response_encoding(response),
      self.limits.query.description.max_bytes,
      "UnsupportedBigQueryResponseEncoding",
      {
        current: () => await_http_port(self.ports.current),
        charge: wire => {
          @bigquery_read.charge_job_response(
            job,
            request,
            response_status(response),
            wire,
          ).map_err(provider_http_error)
        },
        reject: ticket => {
          match @bigquery_read.reject_job_response(job, ticket) {
            Err(InvalidResponse) | Ok(_) => ()
            Err(issue) => self.record_failure(issue)
          }
        },
        accept: (ticket, decoded) => {
          @bigquery_read.accept_charged_job_response(job, ticket, decoded).map_err(
            provider_http_error,
          )
        },
        gunzip: self.ports.gunzip,
        sha256: self.ports.sha256,
      },
    ),
  )
  self.last_exchange = Some(
    make_http_exchange(
      sequence, http_method, path, response, wire_sha, decoded_sha,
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
  let wire = @bigquery_read.job_original_record_wire(record)
  http_ok(
    @query_host.submit_original_query(
      self.progress,
      () => {
        @bigquery_read.job_original_record_matches_request(job, request, record)
      },
      send => (self.ports.original)(job, request, record, wire, send),
      async fn() {
        try {
          self.send_request(job, request, initial)
          Ok(())
        } catch {
          HttpFailure(cause) => Err(cause)
        }
      },
      cause => self.send_failure = Some({ cause, }),
      {
        foreign: "ForeignBigQueryOriginalJob",
        attempted: "BigQueryOriginalJobAlreadyAttempted",
        interrupted: "BigQueryHttpInterrupted",
        unresolved: "BigQueryOriginalJobUnresolved",
      },
    ),
  )
}

///|
async fn BigQueryHttpRun::execute(
  self : Self,
  prepared : @bigquery_read.PreparedRead,
  row_run : @rows.RowRun,
  original_job : @catalog.QueryJob,
) -> JsBigQueryHttpValue raise BigQueryHttpFailure {
  let (initial, read) = http_ok(
    @query_host.open_query(self.lifetime, {
      current: () => await_http_port(self.ports.current),
      initial: () => await_http_port(self.ports.initial),
      open: initial => (self.ports.open)(initial, self.limits.max_secret_bytes),
      borrow: () => {
        @bigquery_read.borrow_accounted_read(
          prepared,
          row_run,
          original_job,
          self.limits.query,
          self.limits.max_pages,
        ).map_err(provider_http_error)
      },
      retain: read => self.read = Some(read),
      bind: (read, stopped) => {
        @bigquery_read.bind_borrowed_read_transport(read, stopped).map_err(
          provider_http_error,
        )
      },
      close: self.ports.close,
    }),
  )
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
  let progression = @http.drive_async_query_job(
    () => @bigquery_read.next_job_request(job).map_err(provider_http_error),
    async fn(request) {
      try {
        self.submit(job, request, record, initial)
        Ok(@http.ProviderReceived)
      } catch {
        HttpFailure(cause) => Err(cause)
      }
    },
    async fn(request) {
      try {
        let sequence = @bigquery_read.job_request_sequence(request)
        let authorization = http_ok(
          await_http_port(() => (self.ports.authorization)(sequence, initial)),
        )
        self.send_request(job, request, authorization)
        Ok(@http.ProviderReceived)
      } catch {
        HttpFailure(cause) => Err(cause)
      }
    },
    AfterFollowUp,
    self.limits.poll_delay_ms,
    milliseconds => {
      await_http_port(() => (self.ports.wait_after_read)(milliseconds))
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
  let failure = match
    self.lifetime.finish(self.progress, execution, {
      interrupt: () => {
        if self.read is Some(read) {
          @bigquery_read.interrupt_result_read(read)
        }
      },
      close: self.ports.close,
      retire: () => if self.read is Some(read) { (self.ports.retire)(read) },
      remote_done: () => {
        self.job is Some(job) && @bigquery_read.job_read_remote_done(job)
      },
      pending: cause => {
        match cause {
          None => @node_journal.coded_error("BigQueryReadCleanupPending")
          Some(cause) => http_cleanup_error(cause)
        }
      },
    }) {
    Ok(success) => return success
    Err(failure) => failure
  }
  let outcome = match failure.outcome {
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
  if failure.cleanup_failure is Some(cause) {
    details.push(make_http_detail("cleanupFailure", cause, false))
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
  make_read_failure(failure.cause, outcome, FixedArray::from_array(details[:]))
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
    lifetime: @query_host.QueryLifetime::new(),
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
