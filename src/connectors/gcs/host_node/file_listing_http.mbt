///|
#external
pub type JsGcsListingValue

///|
extern "js" fn listing_object(value : JsGcsListingValue) -> Bool = "value => value !== null && typeof value === 'object' && !Array.isArray(value)"

///|
extern "js" fn listing_string(value : JsGcsListingValue) -> Bool = "value => typeof value === 'string'"

///|
extern "js" fn listing_callback(value : JsGcsListingValue) -> Bool = "value => typeof value === 'function'"

///|
extern "js" fn listing_field(
  value : JsGcsListingValue,
  name : String,
) -> JsGcsListingValue = "(value, name) => value?.[name]"

///|
extern "js" fn listing_to_string(value : JsGcsListingValue) -> String = "value => value"

///|
extern "js" fn listing_to_number(value : JsGcsListingValue) -> Double = "value => value"

///|
extern "js" fn listing_integer(value : Double) -> Bool = "Number.isSafeInteger"

///|
extern "js" fn listing_truthy(value : JsGcsListingValue) -> Bool = "Boolean"

///|
extern "js" fn listing_missing(value : JsGcsListingValue) -> Bool = "value => value == null"

///|
extern "js" fn listing_error(code : String) -> JsGcsListingValue = "code => Object.assign(new Error(code), {code})"

///|
extern "js" fn listing_reject(error : JsGcsListingValue) -> JsGcsListingValue = "error => Promise.reject(error)"

///|
extern "js" fn listing_done() -> JsGcsListingValue = "() => undefined"

///|
extern "js" fn settle_file_listing(
  action : () -> @js_async.Promise[JsGcsListingValue],
  fulfilled : (JsGcsListingValue) -> Unit,
  rejected : (JsGcsListingValue) -> Unit,
) -> @js_async.Promise[Unit] = "(action, fulfilled, rejected) => Promise.resolve().then(action).then(fulfilled, rejected)"

///|
async fn await_file_listing(
  action : () -> @js_async.Promise[JsGcsListingValue],
) -> Result[JsGcsListingValue, JsGcsListingValue] noraise {
  let result = Ref(Err(listing_error("GcsFileListingInterrupted")))
  settle_file_listing(action, value => result.val = Ok(value), error => {
    result.val = Err(error)
  }).wait() catch {
    _ => ()
  }
  result.val
}

///|
extern "js" fn run_file_listing_port(
  action : () -> Unit,
  reject : (JsGcsListingValue) -> Unit,
) -> Unit = "(action, reject) => { try { action(); } catch (error) { reject(error); } }"

///|
fn[T] check_file_listing_port(action : () -> T) -> Result[T, JsGcsListingValue] {
  let result = Ref(None)
  run_file_listing_port(() => result.val = Some(Ok(action())), error => {
    result.val = Some(Err(error))
  })
  result.val.unwrap()
}

///|
priv struct GcsFileListingLimits {
  page_bytes : Double
  page_items : Double
  request_bytes : Double
  time_ms : Double
}

///|
fn file_listing_limits(original : JsGcsListingValue) -> GcsFileListingLimits {
  {
    page_bytes: listing_to_number(listing_field(original, "maxPageBytes")),
    page_items: listing_to_number(listing_field(original, "maxPageItems")),
    request_bytes: listing_to_number(listing_field(original, "maxRequestBytes")),
    time_ms: listing_to_number(listing_field(original, "maxTimeMs")),
  }
}

///|
pub(all) struct GcsFileListingPorts {
  abort : () -> Unit
  begin : (String?) -> @js_async.Promise[JsGcsListingValue]
  authorize : (Int32) -> @js_async.Promise[JsGcsListingValue]
  bindings_match : (JsGcsListingValue, JsGcsListingValue) -> Bool
  send : (JsGcsListingValue, String, FixedArray[JsGcsListingValue]) -> @js_async.Promise[
    JsGcsListingValue,
  ]
  charge : (Bytes) -> @js_async.Promise[JsGcsListingValue]
  resource : (String, String) -> JsGcsListingValue
  yield_turn : () -> @js_async.Promise[JsGcsListingValue]
  consume : (Bytes, JsGcsListingValue) -> @js_async.Promise[JsGcsListingValue]
}

///|
fn positive_listing_limit(value : Double) -> Bool {
  listing_integer(value) && value > 0.0
}

///|
fn file_listing_input(
  input : JsGcsListingValue,
) -> Result[(String, String, GcsFileListingLimits, Bool), JsGcsListingValue] {
  let target = listing_field(input, "target")
  let bucket = listing_field(target, "bucket")
  let prefix = listing_field(target, "prefix")
  let credential = listing_field(input, "credential")
  let raw_limits = listing_field(input, "limits")
  let limits = file_listing_limits(raw_limits)
  let listing = listing_field(input, "listing")
  let runtime = listing_field(input, "moon")
  let normalize_timestamps = !absent_listing_field(runtime)
  let call_resource = listing_field(input, "callResource")
  if !listing_object(target) ||
    !listing_string(bucket) ||
    !listing_string(prefix) ||
    !file_listing_target_valid(
      listing_to_string(bucket),
      listing_to_string(prefix),
    ) ||
    !listing_object(raw_limits) ||
    !listing_object(credential) ||
    !positive_listing_limit(limits.page_bytes) ||
    !positive_listing_limit(limits.page_items) ||
    limits.page_items > 1000.0 ||
    !positive_listing_limit(limits.request_bytes) ||
    !positive_listing_limit(limits.time_ms) ||
    limits.time_ms > 2147483647.0 ||
    ![
      listing_field(listing, "beginRequest"),
      listing_field(listing, "consumePage"),
      listing_field(input, "authorizationFor"),
      listing_field(input, "chargePage"),
      listing_field(input, "resourceFor"),
    ]
    .iter()
    .all(listing_callback) ||
    (!absent_listing_field(call_resource) && !listing_callback(call_resource)) ||
    (
      normalize_timestamps &&
      !listing_callback(listing_field(runtime, "gcsObjectTimestamp"))
    ) {
    return Err(listing_error("InvalidGcsFileListing"))
  }
  Ok(
    (
      listing_to_string(bucket),
      listing_to_string(prefix),
      limits,
      normalize_timestamps,
    ),
  )
}

///|
extern "js" fn encode_file_listing_bucket(value : String) -> String =
  #|value => encodeURIComponent(value).replace(/[!'()*]/gu, unit => "%" + unit.charCodeAt(0).toString(16).toUpperCase())

///|
extern "js" fn listing_query_pair(
  name : String,
  value : String,
) -> JsGcsListingValue = "(name, value) => [name, value]"

///|
fn file_listing_query(
  prefix : String,
  max_items : Int32,
  requested : String?,
) -> FixedArray[JsGcsListingValue] {
  let query = [
    listing_query_pair("prefix", prefix),
    listing_query_pair("maxResults", max_items.to_string()),
    listing_query_pair("projection", "noAcl"),
  ]
  if requested is Some(token) {
    query.push(listing_query_pair("pageToken", token))
  }
  FixedArray::from_array(query[:])
}

///|
extern "js" fn listing_response_body(response : JsGcsListingValue) -> Bytes? =
  #|response => Buffer.isBuffer(response.body) ? response.body : undefined

///|
extern "js" fn listing_status_accepted(response : JsGcsListingValue) -> Bool = "response => response.accepted"

///|
extern "js" fn listing_array(value : JsGcsListingValue) -> Bool = "Array.isArray"

///|
extern "js" fn listing_array_length(value : JsGcsListingValue) -> Int32 = "value => value.length"

///|
extern "js" fn listing_array_item(
  value : JsGcsListingValue,
  index : Int32,
) -> JsGcsListingValue = "(value, index) => value[index]"

///|
fn listing_identity_header(headers : JsGcsListingValue) -> Bool {
  if !listing_array(headers) || listing_array_length(headers) > 1 {
    return false
  }
  if listing_array_length(headers) == 0 {
    return true
  }
  let pair = listing_array_item(headers, 0)
  listing_array(pair) &&
  listing_array_length(pair) == 2 &&
  listing_to_string(listing_array_item(pair, 0)) == "content-encoding" &&
  listing_to_string(listing_array_item(pair, 1)) == "identity"
}

///|
extern "js" fn listing_row(
  resource : JsGcsListingValue,
  name : String,
  version : String,
  size_bytes : Double,
  media_type : String?,
  updated : String?,
) -> JsGcsListingValue =
  #|(resource, name, version, size_bytes, media, updated) => ({resource, name, path: name, version, media_type: media ?? null, size_bytes, modified_at: updated ?? null})

///|
extern "js" fn listing_envelope(
  items : FixedArray[JsGcsListingValue],
  requested : String?,
  following : String?,
) -> Bytes =
  #|(items, requested, following) => Buffer.from(JSON.stringify({items, request_token: requested ?? null, next_token: following ?? null}))

///|
fn file_listing_issue(issue : FileListingPageIssue) -> JsGcsListingValue {
  listing_error(
    match issue {
      Malformed => "InvalidGcsFileListingPage"
      ItemLimit => "GcsFileListingPageItemsExceeded"
      MetadataMismatch => "GcsFileListingMetadataMismatch"
    },
  )
}

///|
async fn assemble_gcs_listing_rows(
  page : FileListingPage,
  bucket : String,
  ports : GcsFileListingPorts,
) -> Result[FixedArray[JsGcsListingValue], JsGcsListingValue] noraise {
  let rows = []
  for index, item in page.items {
    if check_file_listing_port(ports.abort) is Err(error) {
      return Err(error)
    }
    let resource = match
      check_file_listing_port(() => (ports.resource)(bucket, item.name)) {
      Ok(value) => value
      Err(error) => return Err(error)
    }
    if !listing_object(resource) {
      return Err(listing_error("GcsFileListingResourceUnavailable"))
    }
    rows.push(
      listing_row(
        resource,
        item.name,
        item.generation,
        item.size.to_double(),
        item.media_type,
        item.updated,
      ),
    )
    if (index + 1) % 64 == 0 &&
      await_file_listing(ports.yield_turn) is Err(error) {
      return Err(error)
    }
  }
  Ok(FixedArray::from_array(rows[:]))
}

///|
async fn receive_gcs_listing_page(
  response : JsGcsListingValue,
  bucket : String,
  prefix : String,
  requested : String?,
  limits : GcsFileListingLimits,
  normalize_timestamps : Bool,
  ports : GcsFileListingPorts,
) -> Result[String?, JsGcsListingValue] noraise {
  guard listing_response_body(response) is Some(body) else {
    return Err(listing_error("InvalidGcsFileListingPage"))
  }
  let charge = match await_file_listing(() => (ports.charge)(body)) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  if check_file_listing_port(ports.abort) is Err(error) {
    return Err(error)
  }
  if listing_missing(charge) {
    return Err(listing_error("GcsFileListingChargeMissing"))
  }
  if body.length().to_double() > limits.page_bytes {
    return Err(listing_error("GcsFileListingPageBytesExceeded"))
  }
  if !@http.accepted_credential_http_status(
      listing_status_accepted(response),
      () => listing_to_number(listing_field(response, "statusCode")),
      false,
    ) {
    return Err(listing_error("GcsFileListingRejected"))
  }
  if !listing_identity_header(listing_field(response, "headers")) {
    return Err(listing_error("GcsFileListingRepresentationUnsupported"))
  }
  let page = match
    admit_file_listing_page(
      body,
      bucket,
      prefix,
      limits.page_items.to_int(),
      normalize_timestamps,
    ) {
    Ok(value) => value
    Err(issue) => return Err(file_listing_issue(issue))
  }
  let items = match assemble_gcs_listing_rows(page, bucket, ports) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  let envelope = listing_envelope(items, requested, page.next_token)
  if envelope.length().to_double() > limits.page_bytes {
    return Err(listing_error("GcsFileListingEnvelopeBytesExceeded"))
  }
  if await_file_listing(() => (ports.consume)(envelope, charge)) is Err(error) {
    return Err(error)
  }
  check_file_listing_port(ports.abort).map(_ => page.next_token)
}

///|
fn check_gcs_file_listing_scope(
  authorization : JsGcsListingValue,
  first_scope : JsGcsListingValue?,
  ports : GcsFileListingPorts,
) -> Result[JsGcsListingValue, JsGcsListingValue] {
  let scope = listing_field(authorization, "scope")
  let operation = listing_to_string(listing_field(scope, "operation"))
  let origin = listing_to_string(listing_field(scope, "resourceOrigin"))
  let generation = listing_to_number(listing_field(scope, "siteGeneration"))
  if !listing_truthy(listing_field(authorization, "grant")) ||
    operation != "gcs:file:list" ||
    origin != "https://storage.googleapis.com" ||
    !listing_integer(generation) ||
    generation < 0.0 {
    return Err(listing_error("InvalidGcsFileListingAuthorization"))
  }
  if first_scope is Some(first) {
    match check_file_listing_port(() => (ports.bindings_match)(scope, first)) {
      Err(error) => return Err(error)
      Ok(false) =>
        return Err(listing_error("InvalidGcsFileListingAuthorization"))
      Ok(true) => ()
    }
  }
  Ok(scope)
}

///|
#export_name("gcsRunFileListing")
pub fn gcs_run_file_listing(
  input : JsGcsListingValue,
  bind_ports : (JsGcsListingValue) -> GcsFileListingPorts,
) -> @js_async.Promise[JsGcsListingValue] {
  @js_async.Promise::from_async(() => {
    let (bucket, prefix, limits, normalize_timestamps) = match
      file_listing_input(input) {
      Ok(value) => value
      Err(error) => return listing_reject(error)
    }
    let ports = match check_file_listing_port(() => bind_ports(input)) {
      Ok(value) => value
      Err(error) => return listing_reject(error)
    }
    let path = "/storage/v1/b/" + encode_file_listing_bucket(bucket) + "/o"
    let next = Ref(None)
    let first_scope = Ref(None)
    let result = @http.drive_http_pages_noraise(
      index => {
        Ok(
          if index == 0 || next.val is Some(_) {
            Some(next.val)
          } else {
            None
          },
        )
      },
      async fn(requested, index) noraise {
        if check_file_listing_port(ports.abort) is Err(error) {
          return Err(error)
        }
        if await_file_listing(() => (ports.begin)(requested)) is Err(error) {
          return Err(error)
        }
        let authorization = match
          await_file_listing(() => (ports.authorize)(index)) {
          Ok(value) => value
          Err(error) => return Err(error)
        }
        match
          check_gcs_file_listing_scope(authorization, first_scope.val, ports) {
          Ok(value) =>
            if first_scope.val is None {
              first_scope.val = Some(value)
            }
          Err(error) => return Err(error)
        }
        if check_file_listing_port(ports.abort) is Err(error) {
          return Err(error)
        }
        let response = match
          await_file_listing(() => {
            (ports.send)(
              authorization,
              path,
              file_listing_query(prefix, limits.page_items.to_int(), requested),
            )
          }) {
          Ok(value) => value
          Err(error) => return Err(error)
        }
        receive_gcs_listing_page(
          response, bucket, prefix, requested, limits, normalize_timestamps, ports,
        ).map(token => next.val = token)
      },
    )
    match result {
      Ok(_) => listing_done()
      Err(error) => listing_reject(error)
    }
  })
}
