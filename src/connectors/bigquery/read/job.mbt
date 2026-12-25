///|
pub(all) enum JobIssue {
  InvalidSettings
  AlreadyBound
  Closed
  PendingRequest
  WrongRequest
  WrongResponse
  AlreadyAttempted
  NotAttempted
  AlreadyObserved
  RequestLimit
  InvalidResponse
  UnrepresentableJob
  ProviderFailed
  HttpRejected(Int32)
  TransportUnknown
  Read(ReadIssue)
}

///|
type JobRequestKind = @http.AsyncQueryPhase[String?]

///|
type JobRequestMaterial = (String, String, String?)

///|
/// Provider request progress for the same already-accounted Read. This does
/// not create a Run, reservation, credential grant or recovery authority.
pub struct JobRead {
  priv read : Read
  priv transport : JobTransport
  priv progress : @http.AsyncQueryJob[
    String?,
    JobRequestMaterial,
    @rows.RowPageCharge,
  ]
  priv mut remote_done : Bool
}

///|
/// Immutable routing and GoogleSQL request for the preselected original Job.
pub struct JobTransport {
  priv material : @catalog.QueryJobMaterial
  priv submit_path : String
  priv status_path : String
  priv results_path : String
  priv max_request_bytes : Int32
}

///|
/// One nominal, one-shot physical request candidate. Its path/body is material;
/// dispatch still requires the existing current credential/Source authority.
pub struct JobRequest {
  priv original : @http.AsyncQueryDispatch[String?, JobRequestMaterial]
}

///|
/// The original physical body has already consumed transfer capacity, before
/// any decompression or provider JSON parsing. This ticket grants no rows or
/// successful completion and can be admitted only by its original session.
pub struct JobResponse {
  priv request : JobRequest
  priv original : @http.AsyncQueryReply[@rows.RowPageCharge]
  priv status_code : Int32
}

///|
/// Bind one original already-accounted acquisition before its first request.
/// The Job ID is supplied before POST, never minted from a lost response.
pub fn prepare_job_read(
  read : Read,
  maximum_bytes_billed : Int64,
  max_results : Int32,
  timeout_ms : Int32,
  max_requests : Int32,
  max_request_bytes : Int32,
) -> Result[JobRead, JobIssue] {
  if !read_available(read) || read.finished || read.pages != 0 {
    return Err(Closed)
  }
  if read.job_bound {
    return Err(AlreadyBound)
  }
  guard max_requests > 0 else { return Err(InvalidSettings) }
  prepare_job_transport(
    read.prepared.projection, read.job, maximum_bytes_billed, max_results,
    timeout_ms, max_request_bytes,
  ).map(transport => {
    read.job_bound = true
    {
      read,
      transport,
      progress: @http.AsyncQueryJob::new(max_requests),
      remote_done: false,
    }
  })
}

///|
pub fn prepare_job_transport(
  projection : @catalog.ReadProjection,
  job : @catalog.QueryJob,
  maximum_bytes_billed : Int64,
  max_results : Int32,
  timeout_ms : Int32,
  max_request_bytes : Int32,
) -> Result[JobTransport, JobIssue] {
  if max_results <= 0 ||
    timeout_ms < 0 ||
    max_request_bytes <= 0 {
    return Err(InvalidSettings)
  }
  let (project, job_id, location) = @catalog.query_job_reference(job)
  // URL implementations normalize dot segments, including percent escapes.
  // Refuse a changed-identity transport candidate without narrowing Catalog DATA.
  if project == "." || project == ".." {
    return Err(UnrepresentableJob)
  }
  let project = match
    @http.encode_async_query_component(project, max_request_bytes) {
    Some(value) => value
    None => return Err(InvalidSettings)
  }
  let location = match
    @http.encode_async_query_component(location, max_request_bytes) {
    Some(value) => value
    None => return Err(InvalidSettings)
  }
  let base = "/bigquery/v2/projects/" + project
  let submit_path = base + "/jobs"
  let status_path = submit_path + "/" + job_id + "?location=" + location
  let results_path = base +
    "/queries/" +
    job_id +
    "?location=" +
    location +
    "&maxResults=" +
    max_results.to_string() +
    "&timeoutMs=" +
    timeout_ms.to_string()
  if submit_path.length() > max_request_bytes ||
    status_path.length() > max_request_bytes ||
    results_path.length() > max_request_bytes {
    return Err(InvalidSettings)
  }
  let material = match
    @catalog.prepare_query_job_material(
      projection,
      job,
      maximum_bytes_billed,
      max_request_bytes,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Read(Page(issue)))
  }
  Ok({
    material,
    submit_path,
    status_path,
    results_path,
    max_request_bytes,
  })
}

///|
fn job_live(value : JobRead) -> Bool {
  read_available(value.read) && !value.progress.is_unknown()
}

///|
/// Relate this live Job to its original same-runtime RowRun and acquisition.
/// This observation issues no reservation, request authority, journal COMMIT
/// or cleanup acknowledgement; matching routing DATA is not nominal identity.
pub fn job_read_matches_row_run(
  value : JobRead,
  run : @rows.RowRun,
  acquisition : @rows.RowAcquisition,
) -> Bool {
  job_live(value) &&
  physical_equal(value.read.run, run) &&
  physical_equal(value.read.prepared.acquisition, acquisition)
}

///|
fn[T] fail_job(value : JobRead, issue : JobIssue) -> Result[T, JobIssue] {
  interrupt_result_read(value.read)
  value.progress.interrupt()
  Err(issue)
}

///|
fn job_issue(issue : @http.AsyncQueryIssue) -> JobIssue {
  match issue {
    PendingRequest => PendingRequest
    RequestLimit => RequestLimit
    WrongRequest => WrongRequest
    WrongResponse => WrongResponse
    AlreadyAttempted => AlreadyAttempted
    NotAttempted => NotAttempted
    AlreadyObserved => AlreadyObserved
  }
}

///|
pub fn JobTransport::request(
  value : JobTransport,
  kind : JobRequestKind,
) -> Result[JobRequestMaterial, JobIssue] {
  match kind {
    SubmitQuery =>
      Ok(
        (
          "POST",
          value.submit_path,
          Some(@catalog.query_job_material_body(value.material)),
        ),
      )
    PollQuery => Ok(("GET", value.status_path, None))
    ReadQueryPage(token) => {
      let path = match token {
        None => value.results_path
        Some(token) => {
          let encoded = match
            @http.encode_async_query_component(token, value.max_request_bytes) {
            Some(encoded) => encoded
            None => return Err(InvalidSettings)
          }
          value.results_path + "&pageToken=" + encoded
        }
      }
      if path.length() > value.max_request_bytes {
        return Err(InvalidSettings)
      }
      Ok(("GET", path, None))
    }
  }
}

///|
/// The submitted Job ID, table, SQL and scan cap all belong to this material.
pub fn JobTransport::observation(
  self : JobTransport,
  body : Bytes,
  limits : @catalog.QueryLimits,
) -> Result[(Bool, Bool), JobIssue] {
  @catalog.project_query_job_observation(self.material, body, limits)
  .map_err(issue => JobIssue::Read(Page(issue)))
  .bind(value => {
    match @catalog.query_job_observation_state(value, self.material) {
      Some(state) => Ok(state)
      None => Err(InvalidResponse)
    }
  })
}

///|
pub fn next_job_request(value : JobRead) -> Result[JobRequest?, JobIssue] {
  if !job_live(value) {
    return Err(Closed)
  }
  match value.progress.select(phase => value.transport.request(phase)) {
    Ok(original) => Ok(original.map(original => { original, }))
    Err(Admission(RequestLimit)) => fail_job(value, RequestLimit)
    Err(Admission(issue)) => Err(job_issue(issue))
    Err(Operation(issue)) => fail_job(value, issue)
  }
}

///|
/// This marks the one-shot dispatch attempt, not physical send or execution.
/// Failure after this point must retain the original and cannot repeat POST.
pub fn attempt_job_request(
  value : JobRead,
  request : JobRequest,
) -> Result[Unit, JobIssue] {
  if !job_live(value) {
    return Err(Closed)
  }
  value.progress.attempt(request.original).map_err(job_issue)
}

///|
pub fn job_request_method(request : JobRequest) -> String {
  let (_, _, (http_method, _, _)) = request.original.details()
  http_method
}

///|
pub fn job_request_path(request : JobRequest) -> String {
  let (_, _, (_, path, _)) = request.original.details()
  path
}

///|
pub fn job_request_body(request : JobRequest) -> String? {
  let (_, _, (_, _, body)) = request.original.details()
  body
}

///|
pub fn job_request_sequence(request : JobRequest) -> Int32 {
  let (_, sequence, _) = request.original.details()
  sequence
}

///|
/// Charge the exact physical body before its decoder allocates or parses the
/// provider representation. A lost/malformed decode never permits resending
/// the request, nor does receipt settle its socket or source responsibility.
pub fn charge_job_response(
  value : JobRead,
  request : JobRequest,
  status_code : Int32,
  wire_body : Bytes,
) -> Result[JobResponse, JobIssue] {
  if !job_live(value) {
    return Err(Closed)
  }
  match
    value.progress.observe(request.original, () => {
      @rows.charge_row_run_page(value.read.run, wire_body)
    }) {
    Ok(original) => Ok({ request, original, status_code, })
    Err(Admission(issue)) => Err(job_issue(issue))
    Err(Operation(issue)) => fail_job(value, Read(Host(issue)))
  }
}

///|
fn consume_job_response(
  value : JobRead,
  response : JobResponse,
) -> Result[@rows.RowPageCharge, JobIssue] {
  if !job_live(value) {
    return Err(Closed)
  }
  value.progress.consume(response.original).map_err(job_issue)
}

///|
/// A bounded decoder failure abandons only this original response. It is not
/// a response-loss retry, a new request, provider cancellation or close ACK.
pub fn reject_job_response(
  value : JobRead,
  response : JobResponse,
) -> Result[Unit, JobIssue] {
  match consume_job_response(value, response) {
    Ok(_) => fail_job(value, InvalidResponse)
    Err(issue) => Err(issue)
  }
}

///|
fn advance_job(
  value : JobRead,
  request : JobRequest,
  progress : @http.AsyncQueryProgress[String?],
) -> Result[Unit, JobIssue] {
  if value.progress.advance(request.original, progress) {
    Ok(())
  } else {
    fail_job(value, InvalidResponse)
  }
}

///|
/// The selected physical decoder must preserve the original wire/decoded
/// correspondence. This typed admission is not itself a gzip execution or a
/// proof of current authority, physical allocation or socket retirement.
pub fn accept_charged_job_response(
  value : JobRead,
  response : JobResponse,
  decoded_body : Bytes,
) -> Result[Unit, JobIssue] {
  let charge = match consume_job_response(value, response) {
    Ok(charge) => charge
    Err(issue) => return Err(issue)
  }
  let read = value.read
  let request = response.request
  let (kind, _, _) = request.original.details()
  if response.status_code != 200 {
    return fail_job(value, HttpRejected(response.status_code))
  }
  match kind {
    SubmitQuery | PollQuery => {
      let (done, failed) = match value.transport.observation(decoded_body, read.limits) {
        Ok(state) => state
        Err(issue) => return fail_job(value, issue)
      }
      match @rows.consume_row_run_observation_charge(read.run, charge) {
        Ok(_) => ()
        Err(issue) => return fail_job(value, Read(Host(issue)))
      }
      value.remote_done = done
      if failed {
        return fail_job(value, ProviderFailed)
      }
      advance_job(
        value,
        request,
        if done {
          FirstPageReady(None)
        } else {
          JobRunning
        },
      )
    }
    ReadQueryPage(token) => {
      let page = match
        @catalog.project_query_page(
          read.prepared.projection,
          read.job,
          decoded_body,
          read.limits,
        ) {
        Ok(page) => page
        Err(@catalog.QueryPending) => {
          match @rows.consume_row_run_observation_charge(read.run, charge) {
            Ok(_) => ()
            Err(issue) => return fail_job(value, Read(Host(issue)))
          }
          return advance_job(value, request, PagePending)
        }
        Err(issue) => return fail_job(value, Read(Page(issue)))
      }
      match accept_projected_query_page(read, charge, token, page) {
        Ok(_) => ()
        Err(issue) => return fail_job(value, Read(issue))
      }
      if result_read_complete(read) {
        match read.custody {
          Original(_) =>
            match finish_result_read(read) {
              Ok(_) => ()
              Err(issue) => return fail_job(value, Read(issue))
            }
          InstalledBorrow(_) => read.finished = true
        }
        advance_job(value, request, PageAccepted(None))
      } else {
        advance_job(value, request, PageAccepted(Some(read.next)))
      }
    }
  }
}

///|
/// Convenience for an already bounded identity decoder. Compressed transports
/// must use charge_job_response before decoding, then the same response
/// ticket with accept_charged_job_response.
pub fn accept_job_response(
  value : JobRead,
  request : JobRequest,
  status_code : Int32,
  wire_body : Bytes,
  decoded_body : Bytes,
) -> Result[Unit, JobIssue] {
  match charge_job_response(value, request, status_code, wire_body) {
    Ok(response) => accept_charged_job_response(value, response, decoded_body)
    Err(issue) => Err(issue)
  }
}

///|
/// Lost response is not absence, a fresh attempt, provider cancellation, a
/// settled transport or permission to reissue the original request.
pub fn mark_job_response_unknown(
  value : JobRead,
  request : JobRequest,
) -> Result[Unit, JobIssue] {
  match value.progress.lose_response(request.original) {
    Ok(_) => fail_job(value, TransportUnknown)
    Err(issue) => Err(job_issue(issue))
  }
}

///|
pub fn job_read_complete(value : JobRead) -> Bool {
  job_live(value) && value.read.finished && value.progress.is_idle()
}

///|
/// The original routing DATA survives interruption and local reader retirement.
/// It is not launch, retry, stop or settlement authority.
pub fn job_read_original(value : JobRead) -> @catalog.QueryJob {
  value.read.job
}

///|
/// Only a matching provider DONE observation establishes this fact. A socket
/// close, local cleanup or later HTTP refusal cannot establish remote stop.
pub fn job_read_remote_done(value : JobRead) -> Bool {
  value.remote_done
}
