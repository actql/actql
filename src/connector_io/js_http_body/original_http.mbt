///|
#external
pub type JsOriginalHttpTransport

///|
#external
priv type JsOriginalHttpResponse

///|
#external
priv type JsOriginalHttpReader

///|
#external
priv type JsOriginalHttpChunk

///|
#external
priv type JsOriginalHttpRejection

///|
pub type JsPrepareOriginalHttp = (
  String,
  String,
  FixedArray[String],
  FixedArray[String],
  String,
) -> @js_async.Promise[JsOriginalHttpTransport]

///|
pub(all) enum JsOriginalHttpIssue {
  InvalidOriginalHttpRequest
  OriginalHttpTransport(Error)
  OriginalHttpBody(@http.HttpBodyReadIssue[JsHttpBodyIssue])
  OriginalHttpKeyedDeadline
}

///|
pub(all) struct JsOriginalHttpObservation {
  received_body_bytes : Int64
  stopped : Bool
  cleanup_pending : JsOriginalHttpTransport?
  result : Result[@http.Receipt, JsOriginalHttpIssue]
}

///|
extern "js" fn JsOriginalHttpTransport::invoke(
  self : Self,
  rejected : ((JsOriginalHttpRejection) -> Unit)?,
) -> @js_async.Promise[JsOriginalHttpResponse] =
  #| async (port, rejected) => {
  #|   if (rejected === undefined) return port.invoke();
  #|   try { return await port.invoke(); }
  #|   catch (error) { rejected(error); throw error; }
  #| }

///|
extern "js" fn JsOriginalHttpTransport::preparation_failure(
  self : Self,
) -> Error? = "port => port.preparationFailure"

///|
extern "js" fn JsOriginalHttpTransport::cleanup(
  self : Self,
) -> @js_async.Promise[Bool] = "async port => port.cleanup()"

///|
pub async fn JsOriginalHttpTransport::stop(self : Self) -> Bool noraise {
  self.cleanup().wait() catch {
    _ => false
  }
}

///|
/// Request physical retirement without treating the request as an ACK.
pub extern "js" fn JsOriginalHttpTransport::request_stop(self : Self) -> Unit =
  #| port => { void Promise.resolve().then(() => port.cleanup()).catch(() => {}); }

///|
extern "js" fn JsOriginalHttpResponse::status(self : Self) -> Int32 = "response => response.status"

///|
extern "js" fn JsOriginalHttpResponse::header(
  self : Self,
  name : String,
) -> String? = "(response, name) => response.headers.get(name) ?? undefined"

///|
extern "js" fn JsOriginalHttpResponse::combined_headers(self : Self) -> Bool = "response => response.headers.combined === true"

///|
extern "js" fn JsOriginalHttpResponse::header_values(
  self : Self,
  name : String,
) -> FixedArray[String] = "(response, name) => response.headers.raw(name)"

///|
extern "js" fn JsOriginalHttpResponse::reader(
  self : Self,
) -> @js_async.Promise[JsOriginalHttpReader] = "async response => response.body.getReader()"

///|
extern "js" fn JsOriginalHttpReader::read(
  self : Self,
  rejected : ((JsOriginalHttpRejection) -> Unit)?,
) -> @js_async.Promise[JsOriginalHttpChunk] =
  #| async (reader, rejected) => {
  #|   if (rejected === undefined) return reader.read();
  #|   try { return await reader.read(); }
  #|   catch (error) { rejected(error); throw error; }
  #| }

///|
// Observe the original JS rejection before Promise::wait wraps it.
extern "js" fn JsOriginalHttpRejection::is_keyed_deadline(self : Self) -> Bool = "error => error?.code === 'OriginalKeyedSourceDeadline'"

///|
extern "js" fn JsOriginalHttpRejection::is_response_limit(self : Self) -> Bool = "error => error?.code === 'UND_ERR_RES_EXCEEDED_MAX_SIZE'"

///|
extern "js" fn JsOriginalHttpReader::release(
  self : Self,
) -> @js_async.Promise[Unit] = "async reader => reader.releaseLock()"

///|
extern "js" fn JsOriginalHttpChunk::done(self : Self) -> Bool = "chunk => chunk.done === true"

///|
extern "js" fn JsOriginalHttpChunk::bytes(self : Self) -> Bytes? = "chunk => chunk.value instanceof Uint8Array ? chunk.value : undefined"

///|
/// The caller lends the original authorized Request and use only after its
/// send authority and capacity have been confirmed. Node prepares one
/// physical transport from that Request and owns the actual shutdown ACK.
/// The response result is independent of that ACK. Only the original
/// transport is retained when cleanup remains pending.
pub async fn observe_js_original_http(
  request : @http.Request,
  use_cid : String,
  chunk_extent : Int32,
  max_reads : Int32,
  prepare : JsPrepareOriginalHttp,
) -> JsOriginalHttpObservation noraise {
  observe_guarded_js_original_http(
    request,
    use_cid,
    chunk_extent,
    max_reads,
    prepare,
    () => true,
  ).observation
}

///|
/// Physical entry and the received result are independent of cleanup.
pub(all) struct JsGuardedOriginalHttpObservation {
  entered : Bool
  observation : JsOriginalHttpObservation
  response_headers : Array[@http.CredentialObservedHeader]
  interrupted_response : @http.Receipt?
}

///|
/// Recheck the original caller's authority after transport preparation and
/// before invoking the physical operation. Both entry points share the same
/// bounded response reader and return the original cleanup handle.
pub async fn observe_guarded_js_original_http(
  request : @http.Request,
  use_cid : String,
  chunk_extent : Int32,
  max_reads : Int32,
  prepare : JsPrepareOriginalHttp,
  current : () -> Bool,
  counted_headers~ : @http.CredentialResponseHeaderNames? = None,
  capture_interrupted~ : Bool = false,
  prepared~ : (JsOriginalHttpTransport) -> Unit = _ => (),
  recognize_keyed_deadline~ : Bool = false,
  recognize_response_limit~ : Bool = false,
) -> JsGuardedOriginalHttpObservation noraise {
  let invalid = {
    received_body_bytes: 0L,
    stopped: true,
    cleanup_pending: None,
    result: Err(InvalidOriginalHttpRequest),
  }
  let before_entry = {
    entered: false,
    observation: invalid,
    response_headers: [],
    interrupted_response: None,
  }
  if request.body.length() > request.max_request_bytes ||
    request.max_response_bytes < 1 ||
    chunk_extent < 1 ||
    max_reads < 1 {
    return before_entry
  }
  let body = @utf8.decode(request.body) catch { _ => return before_entry }
  let names = FixedArray::from_array(request.headers.map(header => header.0))
  let values = FixedArray::from_array(request.headers.map(header => header.1))
  let transport = prepare(
    request.verb.name(),
    request.path,
    names,
    values,
    body,
  ).wait() catch {
    cause =>
      return {
        ..before_entry,
        observation: { ..invalid, result: Err(OriginalHttpTransport(cause)), },
      }
  }
  prepared(transport)
  if transport.preparation_failure() is Some(cause) {
    let stopped = transport.stop()
    return {
      ..before_entry,
      observation: {
        ..invalid,
        stopped,
        result: Err(OriginalHttpTransport(cause)),
        cleanup_pending: if stopped {
          None
        } else {
          Some(transport)
        },
      },
    }
  }
  if !current() {
    let stopped = transport.stop()
    return {
      ..before_entry,
      observation: {
        ..invalid,
        stopped,
        cleanup_pending: if stopped {
          None
        } else {
          Some(transport)
        },
      },
    }
  }
  let mut counted : Array[@http.CredentialObservedHeader] = []
  let mut received_body_bytes = 0L
  let mut interrupted_response : @http.Receipt? = None
  let rejection : Ref[JsOriginalHttpIssue?] = Ref(None)
  let rejected = if recognize_keyed_deadline || recognize_response_limit {
    Some((error : JsOriginalHttpRejection) => {
      if recognize_keyed_deadline && error.is_keyed_deadline() {
        rejection.val = Some(OriginalHttpKeyedDeadline)
      } else if recognize_response_limit && error.is_response_limit() {
        rejection.val = Some(OriginalHttpBody(BodyByteLimit))
      }
    })
  } else {
    None
  }
  let result : Result[@http.Receipt, JsOriginalHttpIssue] = try {
    let response = transport.invoke(rejected).wait()
    let reader = response.reader().wait()
    let observed = @http.observe_http_body(
      _ => {
        let chunk = reader.read(rejected).wait() catch {
            cause => return Err(JsHttpBodyTransport(cause))
          }
        if chunk.done() {
          Ok(None)
        } else if chunk.bytes() is Some(bytes) {
          Ok(Some(bytes))
        } else {
          Err(JsHttpBodyInvalidChunk)
        }
      },
      request.max_response_bytes,
      chunk_extent,
      max_reads,
      fixed_chunks=true,
      capture_interrupted~,
    )
    received_body_bytes = observed.received_body_bytes
    interrupted_response = observed.interrupted_body.map(body => {
      let status = response.status()
      {
        use_cid,
        response: {
          accepted: @http.http_status_succeeded(status),
          status,
          headers: [],
          body,
        },
      }
    })
    reader.release().wait()
    match observed.result {
      Err(_) if rejection.val is Some(issue) => {
        if issue is OriginalHttpBody(BodyByteLimit) {
          interrupted_response = None
        }
        Err(issue)
      }
      Err(issue) => Err(OriginalHttpBody(issue))
      Ok(body) => {
        let status = response.status()
        let headers = match counted_headers {
          Some(declaration) => {
            let values : Array[(String, String)] = []
            let combined = response.combined_headers()
            for name in declaration.names() {
              if combined {
                if response.header(name) is Some(value) {
                  values.push((name, value))
                }
              } else {
                for value in response.header_values(name) {
                  values.push((name, value))
                }
              }
            }
            guard declaration.observe_fields(values, combined~) is Some(items) else {
              raise Failure::Failure(
                "original response headers could not be admitted",
              )
            }
            counted = items
            items.map(item => (item.name, item.value))
          }
          None =>
            request.response_headers
            .iter()
            .filter_map(name => {
              response.header(name).map(value => (name, value))
            })
            .collect()
        }
        Ok({
          use_cid,
          response: {
            accepted: @http.http_status_succeeded(status),
            status,
            headers,
            body,
          },
        })
      }
    }
  } catch {
    _ if rejection.val is Some(issue) => Err(issue)
    cause => Err(OriginalHttpTransport(cause))
  }
  let stopped = transport.stop()
  {
    entered: true,
    response_headers: counted,
    interrupted_response,
    observation: {
      received_body_bytes,
      stopped,
      cleanup_pending: if stopped {
        None
      } else {
        Some(transport)
      },
      result,
    },
  }
}
