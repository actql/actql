///|
fn persist_unknown(
  journal : @journal.CoordinatorJournal,
  record : @remote.CoordinatorDispatchIntentRecord,
  primary : NativeRemoteClientIssue,
) -> NativeRemoteClientIssue {
  let transition = match @remote.prepare_coordinator_outcome_unknown(record) {
    Ok(value) => value
    Err(issue) => return Protocol(issue)
  }
  match journal.commit_transition(transition) {
    Ok(_) => primary
    Err(issue) => OutcomeUnknownPersistence(issue, primary)
  }
}

///|
fn exchange(
  journal : @journal.CoordinatorJournal,
  client : @http.Client,
  url : String,
  request : @remote.DispatchRequest,
  record : @remote.CoordinatorDispatchIntentRecord,
  kind : @remote.RemoteDispatchResponseKind,
) -> Result[@remote.RemoteDispatchResponse, NativeRemoteClientIssue] {
  let body = match @remote.dispatch_request_json(request) {
    Ok(value) => @utf8.encode(value)
    Err(issue) => return Err(Protocol(issue))
  }
  let physical = match client.post_json(url, body) {
    Ok(value) => value
    Err(issue) => return Err(persist_unknown(journal, record, Http(issue)))
  }
  let response_text = match physical.decode_ok_body() {
    Ok(value) => value
    Err(Rejected(status)) =>
      return Err(persist_unknown(journal, record, HttpStatus(status)))
    Err(_) => return Err(persist_unknown(journal, record, InvalidUtf8))
  }
  let response = match
    @remote.admit_remote_dispatch_response_json(response_text, request, kind) {
    Ok(value) => value
    Err(issue) => return Err(persist_unknown(journal, record, Protocol(issue)))
  }
  let transition = match
    @remote.prepare_coordinator_response_observation(record, response) {
    Ok(value) => value
    Err(issue) => return Err(persist_unknown(journal, record, Protocol(issue)))
  }
  match
    journal.commit_transition(
      transition,
      evidence=@remote.remote_dispatch_response_evidence(response),
      subject=@remote.remote_dispatch_response_subject(response),
      measurement=@remote.remote_dispatch_response_measurement(response),
    ) {
    Ok(_) => Ok(response)
    Err(issue) => Err(Journal(issue))
  }
}

///|
/// Persist the exact Coordinator intent before the first physical send. The
/// Run owner's evaluated authorization is checked first: a deny, pending
/// Checkpoint or decision failure records no intent and sends nothing.
pub fn dispatch(
  journal : @journal.CoordinatorJournal,
  client : @http.Client,
  url : String,
  request : @remote.DispatchRequest,
  authorization : @authorization.RuntimeAction,
) -> Result[@remote.RemoteDispatchResponse, NativeRemoteClientIssue] {
  if !remote_dispatch_authorized(authorization, request) {
    return Err(NotAuthorized)
  }
  let record = match journal.accept(request) {
    Ok((_, value)) => value
    Err(issue) => return Err(Journal(issue))
  }
  exchange(journal, client, url, request, record, @remote.DispatchReply)
}

///|
/// Query an existing intent. It never creates dispatch authority.
pub fn query(
  journal : @journal.CoordinatorJournal,
  client : @http.Client,
  url : String,
  request : @remote.DispatchRequest,
) -> Result[@remote.RemoteDispatchResponse, NativeRemoteClientIssue] {
  let record = match journal.require(request) {
    Ok(value) => value
    Err(issue) => return Err(Journal(issue))
  }
  exchange(journal, client, url, request, record, @remote.StatusReply)
}

///|
/// Request cancellation for an existing intent. A successful HTTP response is
/// only a Site observation; it is not native-stop evidence by itself.
pub fn cancel(
  journal : @journal.CoordinatorJournal,
  client : @http.Client,
  url : String,
  request : @remote.DispatchRequest,
) -> Result[@remote.RemoteDispatchResponse, NativeRemoteClientIssue] {
  let record = match journal.require(request) {
    Ok(value) => value
    Err(issue) => return Err(Journal(issue))
  }
  exchange(journal, client, url, request, record, @remote.DispatchReply)
}

///|
/// Poll an outbound control endpoint. Dispatch delivery and status queries
/// remain distinct operations after canonical admission.
pub fn poll_site_operation(
  client : @http.Client,
  url : String,
) -> Result[@remote.RemoteSitePollOperation?, NativeRemoteClientIssue] {
  let physical = match client.post_json(url, b"{}") {
    Ok(value) => value
    Err(issue) => return Err(Http(issue))
  }
  if physical.status == 204 {
    if physical.body.length() == 0 {
      return Ok(None)
    }
    return Err(Protocol(@remote.InvalidDispatch))
  }
  let response_text = match physical.decode_ok_body() {
    Ok(value) => value
    Err(Rejected(status)) => return Err(HttpStatus(status))
    Err(_) => return Err(InvalidUtf8)
  }
  match @remote.admit_remote_site_poll_operation_json(response_text) {
    Ok(value) => Ok(Some(value))
    Err(issue) => Err(Protocol(issue))
  }
}

///|
/// Compatibility boundary for Run-only consumers. Pre-Run custody is never
/// reinterpreted as a dispatch, status query or release.
pub fn poll_operation(
  client : @http.Client,
  url : String,
) -> Result[@remote.RemotePollOperation?, NativeRemoteClientIssue] {
  match poll_site_operation(client, url) {
    Ok(None) => Ok(None)
    Ok(Some(@remote.Run(operation))) => Ok(Some(operation))
    Ok(Some(@remote.BundleCustody(_) | @remote.SiteAdmission(_))) =>
      Err(Protocol(@remote.InvalidDispatch))
    Err(issue) => Err(issue)
  }
}

///|
/// Durably accept a polled dispatch before acknowledging it to the
/// Coordinator. Repeating this operation reconciles the same Site record.
pub fn acknowledge_acceptance(
  journal : @journal.Journal,
  client : @http.Client,
  url : String,
  request : @remote.DispatchRequest,
) -> Result[@remote.DispatchRecord, NativeRemoteClientIssue] {
  let record = match journal.accept(request) {
    Ok((_, value)) => value
    Err(issue) => return Err(Journal(issue))
  }
  let body = match @remote.remote_dispatch_reply_json(record) {
    Ok(value) => @utf8.encode(value)
    Err(issue) => return Err(Protocol(issue))
  }
  match client.post_json(url, body) {
    Ok(value) if value.status == 200 => Ok(record)
    Ok(value) => Err(HttpStatus(value.status))
    Err(issue) => Err(Http(issue))
  }
}

///|
/// Reply to an outbound status query from an existing durable Site record.
/// A query never admits a new dispatch or starts physical execution.
pub fn acknowledge_status(
  journal : @journal.Journal,
  client : @http.Client,
  url : String,
  request : @remote.DispatchRequest,
) -> Result[@remote.DispatchRecord?, NativeRemoteClientIssue] {
  let found = journal.observation(request)
  let (record, body) = match found {
    Ok(observation) => {
      let record = @journal.recovered_site_dispatch_record(observation)
      let body = match
        @remote.remote_dispatch_status_json(
          record,
          @journal.recovered_site_dispatch_evidence(observation),
          @journal.recovered_site_dispatch_subject(observation),
          @journal.recovered_site_dispatch_measurement(observation),
          source_observation=@journal.recovered_site_dispatch_source_observation(
            observation,
          ),
        ) {
        Ok(value) => value
        Err(issue) => return Err(Protocol(issue))
      }
      (Some(record), body)
    }
    Err(@journal.MissingDispatch) => {
      let body = match @remote.remote_poll_not_seen_json(request) {
        Ok(value) => value
        Err(issue) => return Err(Protocol(issue))
      }
      (None, body)
    }
    Err(issue) => return Err(Journal(issue))
  }
  match client.post_json(url, @utf8.encode(body)) {
    Ok(value) if value.status == 200 => Ok(record)
    Ok(value) => Err(HttpStatus(value.status))
    Err(issue) => Err(Http(issue))
  }
}

///|
/// Post one canonical retained-output result. The physical payload and
/// Transfer records are already durable. Only a checked, report-bound
/// response acknowledges this observation; a bare HTTP 200 is not an ACK.
pub fn acknowledge_output_result(
  client : @http.Client,
  url : String,
  result : @remote.RemoteOutputResult,
) -> Result[Unit, NativeRemoteClientIssue] {
  let body = match @remote.remote_output_result_json(result) {
    Ok(value) => @utf8.encode(value)
    Err(issue) => return Err(Protocol(issue))
  }
  let response = match client.post_json(url, body) {
    Ok(value) => value
    Err(issue) => return Err(Http(issue))
  }
  let text = @utf8.decode(response.body) catch { _ => return Err(InvalidUtf8) }
  match @remote.admit_remote_output_report_reply_json(text, result) {
    Ok(@remote.RemoteOutputReportReply::Accepted) if response.status == 200 =>
      Ok(())
    Ok(@remote.RemoteOutputReportReply::Refused(reason)) if response.status ==
      409 => Err(OutputReportRefused(reason))
    Ok(@remote.RemoteOutputReportReply::Retry(_)) =>
      Err(Protocol(@remote.InvalidDispatch))
    _ if response.status != 200 => Err(HttpStatus(response.status))
    _ => Err(Protocol(@remote.InvalidDispatch))
  }
}

///|
/// Replay the exact saved report. The journal independently tracks physical
/// cleanup and checked acknowledgement; no runtime or Transfer is reopened.
pub fn acknowledge_retained_output_report(
  journal : @journal.Journal,
  client : @http.Client,
  url : String,
  key : String,
  checkpoint~ : (String) -> Unit = fn(_) {  },
) -> Result[Unit, NativeRemoteClientIssue] {
  let (custody, reply) = match journal.output_report(key) {
    Ok(value) => value
    Err(issue) => return Err(Journal(issue))
  }
  match reply {
    Some(@remote.RemoteOutputReportReply::Accepted) => return Ok(())
    Some(@remote.RemoteOutputReportReply::Refused(reason)) =>
      return Err(OutputReportRefused(reason))
    Some(@remote.RemoteOutputReportReply::Retry(_)) => ()
    None => ()
  }
  // This validates the current Site binding even after physical release.
  // Reusing the existing durable original is idempotent, not new execution.
  match journal.retain_output_report(custody) {
    Ok(_) => ()
    Err(issue) => return Err(Journal(issue))
  }
  let result = @remote.remote_output_report_custody_result(custody)
  let body = match @remote.remote_output_result_json(result) {
    Ok(value) => value
    Err(issue) => return Err(Protocol(issue))
  }
  let response = match client.post_json(url, @utf8.encode(body)) {
    Ok(value) => value
    Err(issue) => return Err(Http(issue))
  }
  let text = @utf8.decode(response.body) catch { _ => return Err(InvalidUtf8) }
  let admitted = match
    @remote.admit_remote_output_report_reply_json(text, result) {
    Ok(value) => value
    Err(issue) =>
      return if response.status == 200 {
        Err(Protocol(issue))
      } else {
        Err(HttpStatus(response.status))
      }
  }
  if admitted is @remote.RemoteOutputReportReply::Accepted &&
    response.status != 200 {
    return Err(HttpStatus(response.status))
  }
  if admitted is @remote.RemoteOutputReportReply::Refused(_) &&
    response.status != 409 {
    return Err(HttpStatus(response.status))
  }
  checkpoint("before-ack-save")
  match journal.record_output_report_reply(key, text) {
    Ok(_) => ()
    Err(issue) => return Err(Journal(issue))
  }
  checkpoint("after-ack-save")
  match admitted {
    @remote.RemoteOutputReportReply::Accepted => Ok(())
    @remote.RemoteOutputReportReply::Refused(reason) =>
      Err(OutputReportRefused(reason))
    @remote.RemoteOutputReportReply::Retry(_) =>
      Err(Protocol(@remote.InvalidDispatch))
  }
}

///|
/// Post one side-effect-free output plan derived from immutable Site facts.
pub fn acknowledge_output_plan(
  client : @http.Client,
  url : String,
  plan : @remote.RemoteOutputPlan,
) -> Result[Unit, NativeRemoteClientIssue] {
  let body = match @remote.remote_output_plan_json(plan) {
    Ok(value) => @utf8.encode(value)
    Err(issue) => return Err(Protocol(issue))
  }
  match client.post_json(url, body) {
    Ok(value) if value.status == 200 => Ok(())
    Ok(value) => Err(HttpStatus(value.status))
    Err(issue) => Err(Http(issue))
  }
}

///|
/// Report the exact internal-producer plan, never a public Output plan. This
/// transport acknowledgement is not a receiver commit or execution claim.
pub fn acknowledge_retained_input_plan(
  client : @http.Client,
  url : String,
  plan : @remote.RemoteRetainedInputPlan,
) -> Result[Unit, NativeRemoteClientIssue] {
  match
    client.post_json(
      url,
      @utf8.encode(@remote.remote_retained_input_plan_json(plan)),
    ) {
    Ok(value) if value.status == 200 => Ok(())
    Ok(value) => Err(HttpStatus(value.status))
    Err(issue) => Err(Http(issue))
  }
}

///|
/// Transport acknowledgment only. It does not release receiver custody or
/// authorize consumer execution; retry posts the exact same result bytes.
pub fn acknowledge_retained_input_result(
  client : @http.Client,
  url : String,
  result : @remote.RemoteRetainedInputResult,
) -> Result[Unit, NativeRemoteClientIssue] {
  match
    client.post_json(
      url,
      @utf8.encode(@remote.remote_retained_input_result_json(result)),
    ) {
    Ok(value) if value.status == 200 => Ok(())
    Ok(value) => Err(HttpStatus(value.status))
    Err(issue) => Err(Http(issue))
  }
}

///|
/// A transport ACK does not extend the lifetime of this current observation.
pub fn acknowledge_retained_input_current(
  client : @http.Client,
  url : String,
  reply : @remote.RemoteRetainedCurrentReply,
) -> Result[Unit, NativeRemoteClientIssue] {
  match
    client.post_json(
      url,
      @utf8.encode(@remote.remote_retained_input_current_reply_json(reply)),
    ) {
    Ok(value) if value.status == 200 => Ok(())
    Ok(value) => Err(HttpStatus(value.status))
    Err(issue) => Err(Http(issue))
  }
}

///|
/// Report only an opaque reply issued by the existing current-observation
/// Owner. HTTP success acknowledges transport, not Effect success, a new send
/// permit, report custody, or cleanup. Failure never retries execution.
pub fn acknowledge_effect_current(
  client : @http.Client,
  url : String,
  reply : @remote.RemoteEffectCurrentReply,
) -> Result[Unit, NativeRemoteClientIssue] {
  match
    client.post_json(
      url,
      @utf8.encode(@remote.remote_effect_current_reply_json(reply)),
    ) {
    Ok(value) if value.status == 200 => Ok(())
    Ok(value) => Err(HttpStatus(value.status))
    Err(issue) => Err(Http(issue))
  }
}

///|
/// Send only a previously committed original report. HTTP failure or receipt
/// persistence failure leaves that same journal responsibility pending. This
/// function never re-executes work or infers acceptance from a bare 2xx.
pub fn acknowledge_retained_effect_checkpoint(
  journal : @journal.Journal,
  client : @http.Client,
  url : String,
  request : @remote.DispatchRequest,
  limits : @checkpoint.WireLimits,
  checkpoint~ : (String) -> Unit = fn(_) {  },
) -> Result[Unit, NativeRemoteClientIssue] {
  let (report, saved) = match
    journal.effect_checkpoint_report(request, limits) {
    Ok(value) => value
    Err(issue) => return Err(Journal(issue))
  }
  match saved {
    Some(@remote.RemoteEffectCheckpointReply::Accepted) => return Ok(())
    Some(@remote.RemoteEffectCheckpointReply::Refused(reason)) =>
      return Err(EffectCheckpointRefused(reason))
    None => ()
  }
  // Fence replay against the current durable Site binding before any HTTP I/O.
  match journal.retain_effect_checkpoint_report(report) {
    Ok(_) => ()
    Err(issue) => return Err(Journal(issue))
  }
  let response = match
    client.post_json(
      url,
      @utf8.encode(@remote.remote_effect_checkpoint_report_json(report)),
    ) {
    Ok(value) => value
    Err(issue) => return Err(Http(issue))
  }
  let body = @utf8.decode(response.body) catch { _ => return Err(InvalidUtf8) }
  let reply = match
    @remote.admit_remote_effect_checkpoint_reply_json(body, report) {
    Ok(value) => value
    Err(issue) =>
      return if response.status == 200 {
        Err(Protocol(issue))
      } else {
        Err(HttpStatus(response.status))
      }
  }
  match reply {
    @remote.RemoteEffectCheckpointReply::Accepted if response.status != 200 =>
      return Err(HttpStatus(response.status))
    @remote.RemoteEffectCheckpointReply::Refused(_) if response.status != 409 =>
      return Err(HttpStatus(response.status))
    _ => ()
  }
  checkpoint("before-checkpoint-ack-save")
  match journal.record_effect_checkpoint_reply(request, body, limits) {
    Ok(_) => ()
    Err(issue) => return Err(Journal(issue))
  }
  checkpoint("after-checkpoint-ack-save")
  match reply {
    @remote.RemoteEffectCheckpointReply::Accepted => Ok(())
    @remote.RemoteEffectCheckpointReply::Refused(reason) =>
      Err(EffectCheckpointRefused(reason))
  }
}

///|
/// Send only the original Store response. A retry repeats these exact common
/// bytes and member CAS revision; it never calls the Store again.
pub fn report_bundle_custody(
  client : @http.Client,
  url : String,
  delivery : @remote.RemotePollBundleCustody,
  response : @bundle.RemoteBundleCustodyResponse,
) -> Result[
  @remote.RemoteBundleCustodyObservationReply,
  NativeRemoteClientIssue,
] {
  let request = @remote.remote_poll_bundle_custody_request(delivery)
  let revision = @remote.remote_poll_bundle_custody_delivery_revision(delivery)
  let body = match
    @remote.remote_bundle_custody_observation_json(request, response, revision) {
    Ok(value) => @utf8.encode(value)
    Err(issue) => return Err(Protocol(issue))
  }
  let physical = match client.post_json(url, body) {
    Ok(value) => value
    Err(issue) => return Err(Http(issue))
  }
  let text = @utf8.decode(physical.body) catch { _ => return Err(InvalidUtf8) }
  admit_bundle_custody_report_reply(physical.status, text, delivery, response)
}
