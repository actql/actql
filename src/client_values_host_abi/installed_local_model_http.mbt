///|
/// Physical connector inputs. Authority, original credential custody and
/// admission of the response belong to the Model Work.
pub type InstalledLocalModelHttpPrepare = (
  Bytes?,
  Int32?,
  Int32,
  Int32,
  Int32,
  Int32,
  Int32,
  Int32,
  FixedArray[String],
  String,
  String,
  FixedArray[String],
  FixedArray[String],
  String,
) -> @js_async.Promise[@js_http.JsOriginalHttpTransport]

///|
fn InstalledLocalRuntime::install_model_http(
  owner : InstalledLocalRuntime,
  prepare : InstalledLocalModelHttpPrepare,
) -> Bool {
  guard owner.journal is Some(_) &&
    owner.runtime is Some(runtime) &&
    owner.submissions.is_empty() else {
    return false
  }
  runtime.install_model_http_transport(bind_installed_local_model_http(prepare))
}

///|
fn bind_installed_local_model_http(
  prepare : InstalledLocalModelHttpPrepare,
) -> @installed_host.NativeModelCooperativeHttp {
  async fn(physical, credential, policy, ca, current, prepared) noraise {
    let refused : @installed_host.NativeModelCooperativeHttpObservation = {
      start: HttpRefused(CredentialUnavailable),
      receipt: None,
      transport_eof: false,
      stop_pending: None,
    }
    let reader = match credential.open_reader_with_custody() {
      Ok(reader) => reader
      Err(failure) =>
        return match failure.retry_cleanup() {
          Ok(_) => refused
          Err(_) =>
            {
              ..refused,
              stop_pending: Some(() => failure.retry_cleanup() is Ok(_)),
            }
        }
    }
    let token = read_installed_model_credential(credential, reader)
    if reader.close() is Err(_) {
      return { ..refused, stop_pending: Some(() => reader.close() is Ok(_)), }
    }
    guard token is Ok(value) else { return refused }
    let request = physical.request
    let header = physical.credential_prefix + value
    guard installed_model_http_headers_fit(
      request.headers,
      (physical.credential_header, header),
      physical.max_header_bytes,
    ) else {
      return { ..refused, start: HttpRefused(PreparationUnavailable), }
    }
    let mut authorization_refused = false
    let observed = @js_http.observe_guarded_js_original_http(
      request,
      physical.use_cid,
      physical.chunk_extent,
      physical.chunk_count,
      (verb, endpoint, names, values, body) => {
        let names = Array::from_fixed_array(names)
        let values = Array::from_fixed_array(values)
        names.push(physical.credential_header)
        values.push(header)
        prepare(
          ca,
          policy.connect_timeout_ms,
          policy.operation_timeout_ms,
          request.max_request_bytes,
          request.max_response_bytes,
          physical.chunk_extent,
          physical.chunk_count,
          physical.max_header_bytes,
          FixedArray::from_array(request.response_headers),
          verb,
          endpoint,
          FixedArray::from_array(names),
          FixedArray::from_array(values),
          body,
        )
      },
      () => {
        let allowed = current()
        authorization_refused = !allowed
        allowed
      },
      capture_interrupted=true,
      prepared=transport => prepared(() => transport.request_stop()),
    )
    let (receipt, transport_eof) = match observed.observation.result {
      Ok(original) => (Some(original), true)
      Err(_) => (observed.interrupted_response, false)
    }
    {
      start: if observed.entered {
        HttpEntered
      } else if authorization_refused {
        HttpRefused(AuthorizationRefused)
      } else {
        HttpRefused(PreparationUnavailable)
      },
      receipt,
      transport_eof,
      stop_pending: observed.observation.cleanup_pending.map(transport => {
        async fn() noraise { transport.stop() }
      }),
    }
  }
}

///|
/// Admit the public headers and the one credential header in the same
/// request budget. Keep the credential outside the original public Request.
fn installed_model_http_headers_fit(
  public_headers : Array[(String, String)],
  credential : (String, String),
  maximum : Int32,
) -> Bool {
  if public_headers.length() >= 32 {
    return false
  }
  guard @decode_scalar.utf8_length_within(credential.0, maximum)
    is Some(name_bytes) &&
    @decode_scalar.utf8_length_within(credential.1, maximum - name_bytes)
    is Some(value_bytes) else {
    return false
  }
  let mut remaining = maximum - name_bytes - value_bytes
  for header in public_headers {
    guard @decode_scalar.utf8_length_within(header.0, remaining)
      is Some(name_bytes) &&
      @decode_scalar.utf8_length_within(header.1, remaining - name_bytes)
      is Some(value_bytes) else {
      return false
    }
    remaining = remaining - name_bytes - value_bytes
  }
  true
}

///|
fn read_installed_model_credential(
  projection : @local_filesystem.PrivateFileProjection,
  reader : @local_filesystem.Reader,
) -> Result[String, @local_filesystem.NativeFilesystemIssue] {
  // Same raw credential ceiling as the adopted native HTTP implementation.
  let maximum = 4096
  let bytes : Array[Byte] = []
  while true {
    match reader.next(maximum + 1 - bytes.length()) {
      Err(issue) => return Err(issue)
      Ok(chunk) if chunk.eof => break
      Ok(chunk) =>
        for byte in chunk.bytes {
          bytes.push(byte)
        }
    }
    if bytes.length() > maximum {
      return Err(CapacityExceeded)
    }
  }
  projection
  .check_reader(reader)
  .bind(_ => {
    if bytes.last() is Some(b'\n') {
      ignore(bytes.pop())
    }
    let mut content = 0
    while content < bytes.length() &&
          model_http_bearer_token_byte(bytes[content]) {
      content += 1
    }
    guard content > 0 && bytes[content:].iter().all(byte => byte == b'=') else {
      return Err(Read("Invalid model credential"))
    }
    let token = @utf8.decode(Bytes::from_array(bytes)) catch {
      _ => return Err(Read("Invalid model credential"))
    }
    Ok(token)
  })
}

///|
fn model_http_bearer_token_byte(value : Byte) -> Bool {
  (value >= b'A' && value <= b'Z') ||
  (value >= b'a' && value <= b'z') ||
  (value >= b'0' && value <= b'9') ||
  value is (b'-' | b'.' | b'_' | b'~' | b'+' | b'/')
}
