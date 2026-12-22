///|
#external
type JsTargetHttpMember

///|
extern "js" fn target_http_member_rows(target : JsTargetHttpMember) -> Int32 =
  #|target => Array.isArray(target?.requests) ? target.requests.length : 0

///|
extern "js" fn target_http_member_cap(target : JsTargetHttpMember) -> Int32 =
  #|target => target.limits.maxResponseBytes

///|
extern "js" fn target_http_observed_size(value : JsQueryHttpValue) -> Int32 =
  #|value => value.body.byteLength

///|
extern "js" fn target_http_resolved(value : JsQueryHttpValue) -> Bool =
  #|value => value.versionCid !== undefined

///|
extern "js" fn target_http_original_request(
  target : JsTargetHttpMember,
  ordinal : Int32,
) -> @catalog.SingleWriteRequest? =
  #| (target, ordinal) => target.requests[ordinal]

///|
extern "js" fn target_http_missing_original(
  observed : JsQueryHttpValue,
  request : @catalog.SingleWriteRequest,
) -> Bool =
  #| (observed, request) => observed.request === request && observed.statusCode === 404 &&
  #|   observed.record === undefined && observed.versionCid === undefined

///|
extern "js" fn read_target_http(
  call : (JsTargetHttpMember, Int32, Int32) -> @js_async.Promise[
    JsQueryHttpValue,
  ],
  target : JsTargetHttpMember,
  row : Int32,
  max_bytes : Int32,
) -> @js_async.Promise[JsQueryHttpValue] = "(read, target, row, maxBytes) => read(target, row, maxBytes)"

///|
extern "js" fn new_target_http_rows() -> FixedArray[JsQueryHttpValue] = "() => []"

///|
extern "js" fn append_target_http_row(
  rows : FixedArray[JsQueryHttpValue],
  row : JsQueryHttpValue,
) -> Unit = "(rows, row) => { rows.push(row); }"

///|
extern "js" fn new_target_http_members() -> FixedArray[
  FixedArray[JsQueryHttpValue],
] = "() => []"

///|
extern "js" fn append_target_http_member(
  members : FixedArray[FixedArray[JsQueryHttpValue]],
  rows : FixedArray[JsQueryHttpValue],
) -> Unit = "(members, rows) => { members.push(Object.freeze(rows)); }"

///|
extern "js" fn target_http_success(
  members : FixedArray[FixedArray[JsQueryHttpValue]],
) -> JsQueryHttpValue =
  #|members => ({ok: true, observations: Object.freeze(members)})

///|
#export_name("salesforceDriveTargetHttp")
pub fn salesforce_drive_target_http(
  members : FixedArray[JsTargetHttpMember],
  max_members : Int32,
  max_rows : Int32,
  max_total_bytes : Int32,
  check_current : () -> Unit,
  capture : (JsTargetHttpMember) -> JsTargetHttpMember,
  read : (JsTargetHttpMember, Int32, Int32) -> @js_async.Promise[
    JsQueryHttpValue,
  ],
) -> @js_async.Promise[JsQueryHttpValue] {
  @js_async.Promise::from_async(() => {
    if members.is_empty() ||
      max_members < 1 ||
      max_members > 1024 ||
      members.length() > max_members ||
      max_rows < 1 ||
      max_rows > 100000 ||
      max_total_bytes < 1 ||
      max_total_bytes > 100000000 {
      return query_drive_failed(query_drive_error("InvalidSalesforceTargetSet"))
    }
    let mut total_rows = 0
    let owned = []
    for target in members {
      let rows = target_http_member_rows(target)
      if rows < 1 || rows > max_rows - total_rows {
        return query_drive_failed(
          query_drive_error("InvalidSalesforceTargetSet"),
        )
      }
      total_rows += rows
      match query_port_call(() => capture(target)) {
        Ok(snapshot) => owned.push(snapshot)
        Err(error) => return query_drive_failed(error)
      }
    }
    let observed = new_target_http_members()
    let mut observed_bytes = 0
    for target in owned {
      let rows = new_target_http_rows()
      for row_index in 0..<target_http_member_rows(target) {
        if query_port_call(check_current) is Err(error) {
          return query_drive_failed(error)
        }
        let remaining = max_total_bytes - observed_bytes
        if remaining < 1 {
          return query_drive_failed(
            query_drive_error("SalesforceTargetSetByteLimit"),
          )
        }
        let row = match
          await_query_port(() => {
            read_target_http(
              read,
              target,
              row_index,
              target_http_member_cap(target).min(remaining),
            )
          }) {
          Ok(row) => row
          Err(error) => return query_drive_failed(error)
        }
        observed_bytes += target_http_observed_size(row)
        if !target_http_resolved(row) {
          guard target_http_original_request(target, row_index) is Some(request) &&
            @catalog.single_write_request_kind(request) is @catalog.SingleUpsert &&
            target_http_missing_original(row, request) else {
            return query_drive_failed(
              query_drive_error("UnresolvedSalesforceTarget"),
            )
          }
        }
        append_target_http_row(rows, row)
      }
      append_target_http_member(observed, rows)
    }
    target_http_success(observed)
  })
}
