///|
/// Quote the explicitly selected Calendar profile before its existing parser.
#export_name("clientProgramInstalledCalendarArtifactConstructionCapacity")
pub fn client_program_installed_calendar_artifact_construction_capacity(
  bytes : Int32,
  nodes : Int32,
  depth : Int32,
  zones : Int32,
  transitions : Int32,
  policy_fields : Int32,
) -> @execution.ExecutionCapacity? {
  @client_local_host.installed_calendar_artifact_construction_capacity(
    bytes, nodes, depth, zones, transitions, policy_fields,
  )
}

///|
/// Original installed JSON reader representation DATA. Core admission remains
/// at the existing same-acquisition provider RowRun and actual parent Ledger.
pub fn client_program_installed_source_reader_policy() -> Array[Int32] {
  @client_local_host.installed_source_reader_policy()
}

///|
pub fn client_program_installed_json_source_reader_capacity(
  limits : Array[Int32],
  columns : Int32,
  secret_bytes : Int32,
) -> @execution.ExecutionCapacity? {
  @client_local_host.installed_json_source_reader_capacity(
    limits, columns, secret_bytes,
  )
}

///|
pub fn client_program_installed_json_cursor_source_reader_capacity(
  limits : Array[Int32],
  columns : Int32,
  secret_bytes : Int32,
) -> @execution.ExecutionCapacity? {
  @client_local_host.installed_json_cursor_source_reader_capacity(
    limits, columns, secret_bytes,
  )
}

///|
/// Project the existing common native-reader composition. The supplied domain
/// quote is the original provider constructor, not a numeric allowance or a
/// permission. Its caller keeps that same quote on the bound Source Reader.
pub fn client_program_installed_native_source_reader_capacity(
  limits : Array[Int32],
  columns : Int32,
  secret_bytes : Int32,
  native : @execution.ExecutionCapacity?,
) -> @execution.ExecutionCapacity? {
  @client_local_host.installed_native_source_reader_capacity(
    limits, columns, secret_bytes, native,
  )
}

///|
pub fn client_program_installed_json_source_reader_profile(
  metadata_responses : Int32,
  origin_units : Int32,
) -> Array[Int32]? {
  @client_local_host.installed_json_source_reader_profile(
    metadata_responses, origin_units,
  )
}

///|
pub fn client_program_installed_slack_source_reader_capacity(
  limits : Array[Int32],
  columns : Int32,
  secret_bytes : Int32,
  protocol_pages : Int32,
) -> @execution.ExecutionCapacity? {
  @client_local_host.installed_slack_source_reader_capacity(
    limits, columns, secret_bytes, protocol_pages,
  )
}

///|
pub fn client_program_installed_json_source_reader_capacity_with_request(
  limits : Array[Int32],
  columns : Int32,
  secret_bytes : Int32,
  request : @execution.ExecutionCapacity?,
) -> @execution.ExecutionCapacity? {
  @client_local_host.installed_json_source_reader_capacity_with_request(
    limits, columns, secret_bytes, request,
  )
}

///|
pub fn client_program_installed_json_cursor_source_reader_capacity_with_request(
  limits : Array[Int32],
  columns : Int32,
  secret_bytes : Int32,
  request : @execution.ExecutionCapacity?,
) -> @execution.ExecutionCapacity? {
  @client_local_host.installed_json_cursor_source_reader_capacity_with_request(
    limits, columns, secret_bytes, request,
  )
}

///|
#export_name("clientProgramInstalledStreamedSequenceReaderQuote")
pub fn client_program_installed_streamed_sequence_reader_quote(
  limits : FixedArray[Int32],
  columns : Int32,
  secret_bytes : Int32,
  request_bytes : Int32,
) -> (Int64, Int32, Int32) -> @execution.ExecutionCapacity? {
  let original = Array::from_fixed_array(limits)
  (received, responses, body) => {
    @client_local_host.installed_streamed_source_sequence_reader_capacity(
      original, columns, secret_bytes, request_bytes, received, responses, body,
    )
  }
}

///|
#export_name("clientProgramInstalledStreamedSourceReaderQuote")
pub fn client_program_installed_streamed_source_reader_quote(
  limits : FixedArray[Int32],
  columns : Int32,
  secret_bytes : Int32,
  request : @execution.ExecutionCapacity,
) -> (Int64, Int32, Int32) -> @execution.ExecutionCapacity? {
  let original = Array::from_fixed_array(limits)
  (received, responses, body) => {
    @client_local_host.installed_streamed_json_source_reader_capacity(
      original, columns, secret_bytes, request, received, responses, body,
    )
  }
}

///|
pub fn client_program_installed_json_identity_cursor_source_reader_capacity_with_request(
  limits : Array[Int32],
  columns : Int32,
  secret_bytes : Int32,
  request : @execution.ExecutionCapacity?,
) -> @execution.ExecutionCapacity? {
  @client_local_host.installed_json_identity_cursor_source_reader_capacity_with_request(
    limits, columns, secret_bytes, request,
  )
}

///|
pub fn client_program_installed_preserving_json_source_reader_capacity_with_request(
  limits : Array[Int32],
  columns : Int32,
  secret_bytes : Int32,
  request : @execution.ExecutionCapacity?,
) -> @execution.ExecutionCapacity? {
  @client_local_host.installed_preserving_json_source_reader_capacity_with_request(
    limits, columns, secret_bytes, request,
  )
}

///|
#export_name("clientProgramInstalledSourceReaderPolicy")
pub fn client_program_installed_source_reader_policy__js() -> FixedArray[Int32] {
  let js_boundary_export_result = client_program_installed_source_reader_policy()
  FixedArray::from_array(js_boundary_export_result[:])
}

///|
#export_name("clientProgramInstalledJsonSourceReaderCapacity")
pub fn client_program_installed_json_source_reader_capacity__js(
  js_arg_0 : FixedArray[Int32],
  js_arg_1 : Int32,
  js_arg_2 : Int32,
) -> @execution.ExecutionCapacity? {
  let js_boundary_export_result = client_program_installed_json_source_reader_capacity(
    Array::from_fixed_array(js_arg_0),
    js_arg_1,
    js_arg_2,
  )
  js_boundary_export_result
}

///|
#export_name("clientProgramInstalledJsonCursorSourceReaderCapacity")
pub fn client_program_installed_json_cursor_source_reader_capacity__js(
  js_arg_0 : FixedArray[Int32],
  js_arg_1 : Int32,
  js_arg_2 : Int32,
) -> @execution.ExecutionCapacity? {
  let js_boundary_export_result = client_program_installed_json_cursor_source_reader_capacity(
    Array::from_fixed_array(js_arg_0),
    js_arg_1,
    js_arg_2,
  )
  js_boundary_export_result
}

///|
#export_name("clientProgramInstalledNativeSourceReaderCapacity")
pub fn client_program_installed_native_source_reader_capacity__js(
  js_arg_0 : FixedArray[Int32],
  js_arg_1 : Int32,
  js_arg_2 : Int32,
  js_arg_3 : @execution.ExecutionCapacity?,
) -> @execution.ExecutionCapacity? {
  let js_boundary_export_result = client_program_installed_native_source_reader_capacity(
    Array::from_fixed_array(js_arg_0),
    js_arg_1,
    js_arg_2,
    js_arg_3,
  )
  js_boundary_export_result
}

///|
#export_name("clientProgramInstalledJsonSourceReaderProfile")
pub fn client_program_installed_json_source_reader_profile__js(
  js_arg_0 : Int32,
  js_arg_1 : Int32,
) -> FixedArray[Int32]? {
  let js_boundary_export_result = client_program_installed_json_source_reader_profile(
    js_arg_0, js_arg_1,
  )
  match js_boundary_export_result {
    Some(js_boundary_present_0) =>
      Some(FixedArray::from_array(js_boundary_present_0[:]))
    None => None
  }
}

///|
#export_name("clientProgramInstalledSlackSourceReaderCapacity")
pub fn client_program_installed_slack_source_reader_capacity__js(
  js_arg_0 : FixedArray[Int32],
  js_arg_1 : Int32,
  js_arg_2 : Int32,
  js_arg_3 : Int32,
) -> @execution.ExecutionCapacity? {
  let js_boundary_export_result = client_program_installed_slack_source_reader_capacity(
    Array::from_fixed_array(js_arg_0),
    js_arg_1,
    js_arg_2,
    js_arg_3,
  )
  js_boundary_export_result
}

///|
#export_name("clientProgramInstalledJsonSourceReaderCapacityWithRequest")
pub fn client_program_installed_json_source_reader_capacity_with_request__js(
  js_arg_0 : FixedArray[Int32],
  js_arg_1 : Int32,
  js_arg_2 : Int32,
  js_arg_3 : @execution.ExecutionCapacity?,
) -> @execution.ExecutionCapacity? {
  let js_boundary_export_result = client_program_installed_json_source_reader_capacity_with_request(
    Array::from_fixed_array(js_arg_0),
    js_arg_1,
    js_arg_2,
    js_arg_3,
  )
  js_boundary_export_result
}

///|
#export_name("clientProgramInstalledJsonCursorSourceReaderCapacityWithRequest")
pub fn client_program_installed_json_cursor_source_reader_capacity_with_request__js(
  js_arg_0 : FixedArray[Int32],
  js_arg_1 : Int32,
  js_arg_2 : Int32,
  js_arg_3 : @execution.ExecutionCapacity?,
) -> @execution.ExecutionCapacity? {
  let js_boundary_export_result = client_program_installed_json_cursor_source_reader_capacity_with_request(
    Array::from_fixed_array(js_arg_0),
    js_arg_1,
    js_arg_2,
    js_arg_3,
  )
  js_boundary_export_result
}

///|
#export_name("clientProgramInstalledJsonIdentityCursorSourceReaderCapacityWithRequest")
pub fn client_program_installed_json_identity_cursor_source_reader_capacity_with_request__js(
  js_arg_0 : FixedArray[Int32],
  js_arg_1 : Int32,
  js_arg_2 : Int32,
  js_arg_3 : @execution.ExecutionCapacity?,
) -> @execution.ExecutionCapacity? {
  let js_boundary_export_result = client_program_installed_json_identity_cursor_source_reader_capacity_with_request(
    Array::from_fixed_array(js_arg_0),
    js_arg_1,
    js_arg_2,
    js_arg_3,
  )
  js_boundary_export_result
}

///|
#export_name("clientProgramInstalledPreservingJsonSourceReaderCapacityWithRequest")
pub fn client_program_installed_preserving_json_source_reader_capacity_with_request__js(
  js_arg_0 : FixedArray[Int32],
  js_arg_1 : Int32,
  js_arg_2 : Int32,
  js_arg_3 : @execution.ExecutionCapacity?,
) -> @execution.ExecutionCapacity? {
  let js_boundary_export_result = client_program_installed_preserving_json_source_reader_capacity_with_request(
    Array::from_fixed_array(js_arg_0),
    js_arg_1,
    js_arg_2,
    js_arg_3,
  )
  js_boundary_export_result
}

///|
#external
pub type JsSourcePageObservation

///|
#external
pub type JsSourcePageOutcome

///|
extern "js" fn settle_source_page_port(
  port : () -> @js_async.Promise[Unit],
  done : () -> Unit,
  refused : (JsSourcePageOutcome) -> Unit,
) -> @js_async.Promise[Unit] =
  #|(port, done, refused) => Promise.resolve().then(port).then(done, refused)

///|
extern "js" fn await_source_page(
  send : (Int32, Int32) -> @js_async.Promise[JsSourcePageObservation],
  attempt : Int32,
  page : Int32,
  done : (JsSourcePageObservation) -> Unit,
  refused : (JsSourcePageOutcome) -> Unit,
) -> @js_async.Promise[Unit] =
  #|(send, attempt, page, done, refused) =>
  #|  Promise.resolve().then(() => send(attempt, page)).then(done, refused)

///|
extern "js" fn source_page_status(page : JsSourcePageObservation) -> Int32 =
  #|page => Number.isInteger(page.status) ? page.status : 0

///|
extern "js" fn source_page_method(page : JsSourcePageObservation) -> String =
  #|page => page.method

///|
extern "js" fn source_page_observed_at(page : JsSourcePageObservation) -> Int64 =
  #|page => page.observedAtMs

///|
extern "js" fn source_page_expires_at(page : JsSourcePageObservation) -> Int64 =
  #|page => typeof page.expiresAtMs === 'bigint' ? page.expiresAtMs : 0n

///|
extern "js" fn source_page_retry_value(
  page : JsSourcePageObservation,
) -> String? =
  #|page => page.retryAfter?.[0]

///|
extern "js" fn source_page_retry_occurrences(
  page : JsSourcePageObservation,
) -> Int32 =
  #|page => page.retryAfter?.[1] ?? 0

///|
extern "js" fn finish_source_page(
  page : JsSourcePageObservation,
  consume : (
    (Bool) -> Unit,
    (JsSourcePageOutcome) -> Unit,
    InstalledSourceResponseSettlement,
    () -> JsInstalledSourceSettlementValue,
    (JsInstalledSourceSettlementValue) -> JsInstalledSourceSettlementValue,
    JsInstalledSourceSettlementValue,
    JsInstalledSourceSettlementValue,
    JsInstalledSourceSettlementValue,
    JsInstalledSourceSettlementValue,
    JsInstalledSourceSettlementValue,
    () -> Unit,
    () -> @js_async.Promise[Unit],
  ) -> @js_async.Promise[Unit],
  done : (Bool) -> Unit,
  refused : (JsSourcePageOutcome) -> Unit,
) -> @js_async.Promise[Unit] =
  #|(page, consume, done, refused) => Promise.resolve().then(() => {
  #|  const {settlement, project, sync, receiver, consumePage, consumePageWire,
  #|    consumeProjectedPage, charge, check, verify} = page.delivery;
  #|  return consume(done, refused, settlement, project, sync, receiver, consumePage,
  #|    consumePageWire, consumeProjectedPage, charge, check, verify);
  #|}).catch(refused)

///|
extern "js" fn acknowledge_source_page_retry(
  page : JsSourcePageObservation,
) -> @js_async.Promise[Unit] =
  #|page => page.acknowledgeRetry()

///|
extern "js" fn failed_source_page(code : String) -> JsSourcePageOutcome =
  #|code => Object.assign(new Error(code), {code})

///|
extern "js" fn source_pages_succeeded() -> JsSourcePageOutcome =
  #|() => ({ok: true})

///|
extern "js" fn source_pages_refused(
  cause : JsSourcePageOutcome,
) -> JsSourcePageOutcome =
  #|cause => ({ok: false, cause})

///|
async fn[Value] source_page_port(
  call : ((Value) -> Unit, (JsSourcePageOutcome) -> Unit) -> @js_async.Promise[
    Unit,
  ],
) -> Result[Value, JsSourcePageOutcome] noraise {
  let result = Ref(Err(failed_source_page("InstalledSourceReaderClosed")))
  call(value => result.val = Ok(value), cause => result.val = Err(cause)).wait() catch {
    _ => ()
  }
  result.val
}

///|
#export_name("clientProgramDriveCredentialSourcePages")
pub fn client_program_drive_credential_source_pages(
  max_responses : Int32,
  send : (Int32, Int32) -> @js_async.Promise[JsSourcePageObservation],
  wait : (Int64) -> @js_async.Promise[Unit],
) -> @js_async.Promise[JsSourcePageOutcome] {
  @js_async.Promise::from_async(() => {
    let outcome = @credential_io.drive_http_source_pages(
      max_responses,
      async fn(attempt, page) noraise {
        let observed = source_page_port((done, refused) => {
          await_source_page(send, attempt, page, done, refused)
        })
        observed.map(page => {
          verb: if source_page_method(page) == "GET" {
            Get
          } else {
            Post
          },
          status: source_page_status(page),
          retry_after: source_page_retry_value(page).map(value => {
            name: "retry-after",
            value,
            occurrences: source_page_retry_occurrences(page),
          }),
          observed_at_ms: source_page_observed_at(page),
          authorised_until_ms: source_page_expires_at(page),
          consume: () => {
            source_page_port((done, refused) => {
              finish_source_page(
                page, finish_installed_decoded_page, done, refused,
              )
            })
          },
          acknowledge_retry: () => {
            source_page_port((done, refused) => {
              settle_source_page_port(
                () => acknowledge_source_page_retry(page),
                () => done(()),
                refused,
              )
            })
          },
        })
      },
      delay => {
        source_page_port((done, refused) => {
          settle_source_page_port(() => wait(delay), () => done(()), refused)
        })
      },
    )
    match outcome {
      Ok(_) => source_pages_succeeded()
      Err(Host(cause)) => source_pages_refused(cause)
      Err(ResponseLimit) =>
        source_pages_refused(
          failed_source_page("InstalledSourceReaderResponseCountLimit"),
        )
    }
  })
}

///|
#external
pub type JsInstalledSourceSettlementValue

///|
struct InstalledSourceResponseSettlement {
  responses : JsInstalledSourceResponses
  metadata_only : Bool
  mut charge : JsInstalledSourceSettlementValue?
  mut rows : Double
}

///|
priv enum InstalledSourceDelivery {
  ArrayRows
  WireRows
  ProjectedRows
  DrivenRows
  Values
  Borrowed
}

///|
priv enum InstalledSourceSettlement {
  PendingObservation
  Observation
  Retry
  Delivery(InstalledSourceDelivery)
}

///|
extern "js" fn installed_settlement_value_present(
  value : JsInstalledSourceSettlementValue,
) -> Bool =
  #|value => value !== undefined

///|
extern "js" fn installed_settlement_row_count_valid(
  value : JsInstalledSourceSettlementValue,
) -> Bool =
  #|value => Number.isSafeInteger(value) && value >= 0

///|
extern "js" fn installed_settlement_row_count(
  value : JsInstalledSourceSettlementValue,
) -> Double =
  #|value => value

///|
extern "js" fn installed_settlement_row_count_matches(
  value : JsInstalledSourceSettlementValue,
  count : Double,
) -> Bool =
  #|(value, count) => value === count

///|
extern "js" fn await_installed_settlement_value(
  callback : () -> JsInstalledSourceSettlementValue,
  done : (JsInstalledSourceSettlementValue) -> Unit,
  refused : (JsSourcePageOutcome) -> Unit,
) -> @js_async.Promise[Unit] =
  #|(callback, done, refused) => Promise.resolve().then(callback).then(done, refused)

///|
extern "js" fn await_installed_settlement_delivery(
  callback : (JsInstalledSourceSettlementValue) -> @js_async.Promise[
    JsInstalledSourceSettlementValue,
  ],
  charge : JsInstalledSourceSettlementValue,
  done : (JsInstalledSourceSettlementValue) -> Unit,
  refused : (JsSourcePageOutcome) -> Unit,
) -> @js_async.Promise[Unit] =
  #|(callback, charge, done, refused) => Promise.resolve().then(() => callback(charge)).then(done, refused)

///|
#export_name("clientInstalledSourceResponseSettlementNew")
pub fn client_installed_source_response_settlement_new(
  responses : JsInstalledSourceResponses,
  purpose : String,
) -> InstalledSourceResponseSettlement {
  {
    responses,
    metadata_only: purpose == "installation-metadata",
    charge: None,
    rows: 0.0,
  }
}

///|
#export_name("clientInstalledSourceResponseSettlementRecord")
pub fn client_installed_source_response_settlement_record(
  settlement : InstalledSourceResponseSettlement,
  charge : JsInstalledSourceSettlementValue,
) -> Unit {
  settlement.charge = if installed_settlement_value_present(charge) {
    Some(charge)
  } else {
    None
  }
}

///|
#export_name("clientInstalledSourceResponseSettlementRows")
pub fn client_installed_source_response_settlement_rows(
  settlement : InstalledSourceResponseSettlement,
) -> Double {
  settlement.rows
}

///|
fn installed_source_settlement_kind(
  action : String,
) -> InstalledSourceSettlement? {
  match action {
    "pending" => Some(PendingObservation)
    "observation" => Some(Observation)
    "retry" => Some(Retry)
    "rows" => Some(Delivery(ArrayRows))
    "wire" => Some(Delivery(WireRows))
    "values" => Some(Delivery(Values))
    "borrowed" => Some(Delivery(Borrowed))
    _ => None
  }
}

///|
async fn settle_installed_source_response(
  settlement : InstalledSourceResponseSettlement,
  kind : InstalledSourceSettlement,
  input : () -> JsInstalledSourceSettlementValue,
  verify : () -> @js_async.Promise[Unit],
  consume : (JsInstalledSourceSettlementValue) -> @js_async.Promise[
    JsInstalledSourceSettlementValue,
  ],
) -> Result[Unit, JsSourcePageOutcome] noraise {
  let observation = !(kind is Delivery(_))
  let invalid = if observation {
    "InvalidInstalledSourceReadChildObservation"
  } else {
    "InvalidInstalledSourceReadChildPage"
  }
  if settlement.metadata_only && !observation {
    return Err(
      failed_source_page(
        if kind is Delivery(Borrowed) {
          invalid
        } else {
          "InstalledSourceMetadataRowsUnavailable"
        },
      ),
    )
  }
  guard settlement.charge is Some(charge) else {
    return if kind is PendingObservation {
      Ok(())
    } else {
      Err(failed_source_page(invalid))
    }
  }
  let mut count = 0.0
  if kind is Delivery(delivery) {
    let value = match
      source_page_port((done, refused) => {
        await_installed_settlement_value(input, done, refused)
      }) {
      Ok(value) => value
      Err(cause) => return Err(cause)
    }
    let valid = match delivery {
      WireRows => installed_settlement_row_count_valid(value)
      ArrayRows | ProjectedRows | DrivenRows | Values | Borrowed =>
        installed_settlement_value_present(value)
    }
    if !valid {
      return Err(failed_source_page(invalid))
    }
    count = installed_settlement_row_count(value)
  }
  if !(kind is PendingObservation) {
    if source_page_port((done, refused) => {
        settle_source_page_port(verify, () => done(()), refused)
      })
      is Err(cause) {
      return Err(cause)
    }
  }
  let admitted = match
    source_page_port((done, refused) => {
      await_installed_settlement_delivery(consume, charge, done, refused)
    }) {
    Ok(value) => value
    Err(cause) => return Err(cause)
  }
  match kind {
    Delivery(ProjectedRows | Values) if !installed_settlement_row_count_matches(
        admitted, count,
      ) => return Err(failed_source_page("InvalidInstalledSourceDecodedPage"))
    Delivery(Borrowed) => {
      if !installed_settlement_row_count_valid(admitted) {
        return Err(failed_source_page("InvalidInstalledSourceDecodedPage"))
      }
      count = installed_settlement_row_count(admitted)
    }
    _ => ()
  }
  settlement.charge = None
  settlement.rows += count
  if !(kind is PendingObservation) {
    if source_page_port((done, refused) => {
        settle_source_page_port(verify, () => done(()), refused)
      })
      is Err(cause) {
      return Err(cause)
    }
  }
  // The pre-existing owner retains protocol-dependent responses through
  // reader close. Only an acknowledged retry or delivered page can release
  // the current response before that point.
  match kind {
    Retry | Delivery(WireRows | ProjectedRows | DrivenRows) =>
      client_installed_source_responses_release(settlement.responses)
    _ => ()
  }
  Ok(())
}

///|
#export_name("clientInstalledSourceResponseSettle")
pub fn client_installed_source_response_settle(
  settlement : InstalledSourceResponseSettlement,
  action : String,
  input : () -> JsInstalledSourceSettlementValue,
  verify : () -> @js_async.Promise[Unit],
  consume : (JsInstalledSourceSettlementValue) -> @js_async.Promise[
    JsInstalledSourceSettlementValue,
  ],
) -> @js_async.Promise[JsSourcePageOutcome] {
  @js_async.Promise::from_async(() => {
    guard installed_source_settlement_kind(action) is Some(kind) else {
      return source_pages_refused(
        failed_source_page("InvalidInstalledSourceReadChildPage"),
      )
    }
    match
      settle_installed_source_response(settlement, kind, input, verify, consume) {
      Ok(_) => source_pages_succeeded()
      Err(cause) => source_pages_refused(cause)
    }
  })
}

///|
priv struct InstalledDecodedPage {
  done : Bool
  rows : (
    InstalledSourceDelivery,
    JsInstalledSourceSettlementValue,
    JsInstalledSourceSettlementValue,
    JsInstalledSourceSettlementValue,
  )?
}

///|
extern "js" fn installed_page_object(
  value : JsInstalledSourceSettlementValue,
) -> Bool =
  #|value => value !== null && typeof value === 'object'

///|
extern "js" fn installed_page_has(
  value : JsInstalledSourceSettlementValue,
  field : String,
) -> Bool =
  #|(value, field) => Object.hasOwn(value, field)

///|
extern "js" fn installed_page_field(
  value : JsInstalledSourceSettlementValue,
  field : String,
) -> JsInstalledSourceSettlementValue =
  #|(value, field) => value[field]

///|
extern "js" fn installed_page_kind(
  value : JsInstalledSourceSettlementValue,
) -> String =
  #|value => typeof value

///|
extern "js" fn installed_page_array(
  value : JsInstalledSourceSettlementValue,
) -> Bool =
  #|value => Array.isArray(value)

///|
extern "js" fn installed_page_boolean(
  value : JsInstalledSourceSettlementValue,
) -> Bool =
  #|value => value

///|
extern "js" fn deliver_installed_page_rows(
  consumer : JsInstalledSourceSettlementValue,
  receiver : JsInstalledSourceSettlementValue,
  rows : JsInstalledSourceSettlementValue,
  charge : JsInstalledSourceSettlementValue,
) -> @js_async.Promise[JsInstalledSourceSettlementValue] =
  #|(consumer, receiver, rows, charge) => Reflect.apply(consumer, receiver, [rows, Object.freeze({charge})])

///|
extern "js" fn observe_installed_decoded_page(
  project : () -> Result[InstalledDecodedPage, JsSourcePageOutcome],
  done : (Result[InstalledDecodedPage, JsSourcePageOutcome]) -> Unit,
  refused : (JsSourcePageOutcome) -> Unit,
) -> @js_async.Promise[Unit] =
  #|(project, done, refused) => Promise.resolve().then(project).then(done, refused)

///|
fn inspect_installed_decoded_page(
  page : JsInstalledSourceSettlementValue,
  sync_value : (JsInstalledSourceSettlementValue) -> JsInstalledSourceSettlementValue,
  managed : Bool,
  consume_rows : JsInstalledSourceSettlementValue,
  consume_wire : JsInstalledSourceSettlementValue,
  consume_projected : JsInstalledSourceSettlementValue,
) -> Result[InstalledDecodedPage, JsSourcePageOutcome] {
  let invalid = () => failed_source_page("InvalidInstalledSourceDecodedPage")
  guard installed_page_object(page) else { return Err(invalid()) }
  let done = sync_value(installed_page_field(page, "done"))
  let array = installed_page_has(page, "rows")
  let wire = installed_page_has(page, "rowsWire")
  let projected = installed_page_has(page, "projectedPage")
  guard installed_page_kind(done) == "boolean" else { return Err(invalid()) }
  let done = installed_page_boolean(done)
  let (delivery, field, consumer) = match (array, wire, projected) {
    (false, false, false) if managed => return Ok({ done, rows: None, })
    (true, false, false) => (ArrayRows, "rows", consume_rows)
    (false, true, false) => (WireRows, "rowsWire", consume_wire)
    (false, false, true) => (ProjectedRows, "projectedPage", consume_projected)
    _ => return Err(invalid())
  }
  // Read the provider's fields once, before any asynchronous consumption.
  let rows = sync_value(installed_page_field(page, field))
  let count = match delivery {
    ArrayRows => {
      guard installed_page_array(rows) else { return Err(invalid()) }
      sync_value(installed_page_field(rows, "length"))
    }
    _ => {
      let count = sync_value(installed_page_field(page, "rowCount"))
      let valid = if delivery is ProjectedRows {
        installed_page_object(rows)
      } else {
        installed_page_kind(rows) == "string"
      }
      guard valid &&
        installed_settlement_value_present(consumer) &&
        installed_settlement_row_count_valid(count) else {
        return Err(invalid())
      }
      count
    }
  }
  Ok({ done, rows: Some((delivery, rows, count, consumer)), })
}

///|
async fn consume_installed_decoded_page(
  settlement : InstalledSourceResponseSettlement,
  project : () -> JsInstalledSourceSettlementValue,
  sync_value : (JsInstalledSourceSettlementValue) -> JsInstalledSourceSettlementValue,
  receiver : JsInstalledSourceSettlementValue,
  consume_rows : JsInstalledSourceSettlementValue,
  consume_wire : JsInstalledSourceSettlementValue,
  consume_projected : JsInstalledSourceSettlementValue,
  standard_charge : JsInstalledSourceSettlementValue,
  check : () -> Unit,
  verify : () -> @js_async.Promise[Unit],
) -> Result[Bool, JsSourcePageOutcome] noraise {
  let managed = settlement.responses.managed_originals is Some(_)
  let decoded = match
    source_page_port((done, refused) => {
      observe_installed_decoded_page(
        () => {
          if managed {
            check()
          }
          let decoded = inspect_installed_decoded_page(
            project(),
            sync_value,
            managed,
            consume_rows,
            consume_wire,
            consume_projected,
          )
          if !managed && decoded is Ok(_) {
            check()
          }
          decoded
        },
        done,
        refused,
      )
    }) {
    Ok(Ok(decoded)) => decoded
    Ok(Err(cause)) | Err(cause) => return Err(cause)
  }
  guard decoded.rows is Some((delivery, rows, count, consumer)) else {
    return Ok(decoded.done)
  }
  let consume = charge => {
    deliver_installed_page_rows(consumer, receiver, rows, charge)
  }
  if managed {
    let kind = if delivery is ProjectedRows {
      ProjectedRows
    } else {
      DrivenRows
    }
    if settle_installed_source_response(
        settlement,
        Delivery(kind),
        () => count,
        verify,
        consume,
      )
      is Err(cause) {
      return Err(cause)
    }
  } else {
    let admitted = match
      source_page_port((done, refused) => {
        await_installed_settlement_delivery(
          consume, standard_charge, done, refused,
        )
      }) {
      Ok(value) => value
      Err(cause) => return Err(cause)
    }
    let total = installed_settlement_row_count(count)
    if delivery is ProjectedRows &&
      !installed_settlement_row_count_matches(admitted, total) {
      return Err(failed_source_page("InvalidInstalledSourceDecodedPage"))
    }
    settlement.rows += total
    if source_page_port((done, refused) => {
        settle_source_page_port(verify, () => done(()), refused)
      })
      is Err(cause) {
      return Err(cause)
    }
  }
  Ok(decoded.done)
}

///|
fn finish_installed_decoded_page(
  done : (Bool) -> Unit,
  refused : (JsSourcePageOutcome) -> Unit,
  settlement : InstalledSourceResponseSettlement,
  project : () -> JsInstalledSourceSettlementValue,
  sync_value : (JsInstalledSourceSettlementValue) -> JsInstalledSourceSettlementValue,
  receiver : JsInstalledSourceSettlementValue,
  consume_rows : JsInstalledSourceSettlementValue,
  consume_wire : JsInstalledSourceSettlementValue,
  consume_projected : JsInstalledSourceSettlementValue,
  standard_charge : JsInstalledSourceSettlementValue,
  check : () -> Unit,
  verify : () -> @js_async.Promise[Unit],
) -> @js_async.Promise[Unit] {
  @js_async.Promise::from_async(() => {
    match
      consume_installed_decoded_page(
        settlement, project, sync_value, receiver, consume_rows, consume_wire, consume_projected,
        standard_charge, check, verify,
      ) {
      Ok(value) => done(value)
      Err(cause) => refused(cause)
    }
  })
}

///|
pub struct InstalledSourceReaderCompletion {
  priv read_pending : () -> Bool
  priv verify_current : () -> Unit
  priv mut active : Bool
  priv mut child : @js_async.Promise[JsInstalledSourceSettlementValue]?
  priv mut failure : @node_journal.HostError?
}

///|
extern "js" fn throw_installed_source_completion_failure(
  cause : @node_journal.HostError,
) -> Unit = "cause => { throw cause; }"

///|
extern "js" fn reject_installed_source_completion(
  cause : @node_journal.HostError,
) -> JsInstalledSourceSettlementValue = "cause => Promise.reject(cause)"

///|
extern "js" fn observe_installed_source_child(
  child : @js_async.Promise[JsInstalledSourceSettlementValue],
  complete : () -> Unit,
  refused : (@node_journal.HostError) -> Unit,
) -> Unit =
  #|(child, complete, refused) => { Reflect.apply(Promise.prototype.then, child, [complete, refused]); }

///|
#export_name("clientInstalledSourceReaderCompletionNew")
pub fn client_installed_source_reader_completion_new(
  read_pending : () -> Bool,
  verify_current : () -> Unit,
) -> InstalledSourceReaderCompletion {
  { read_pending, verify_current, active: true, child: None, failure: None, }
}

///|
#export_name("clientInstalledSourceReaderCompletionPending")
pub fn client_installed_source_reader_completion_pending(
  completion : InstalledSourceReaderCompletion,
  projection_callbacks : Int32,
) -> Int32 {
  if completion.child is Some(_) {
    projection_callbacks + 1
  } else {
    projection_callbacks
  }
}

///|
#export_name("clientInstalledSourceReaderCompletionCurrent")
pub fn client_installed_source_reader_completion_current(
  completion : InstalledSourceReaderCompletion,
  require_idle : Bool,
) -> Unit {
  if !completion.active || !(completion.read_pending)() {
    throw_installed_source_completion_failure(
      @node_journal.coded_error("InstalledSourceReadChildClosed"),
    )
  }
  (completion.verify_current)()
  if require_idle && completion.child is Some(_) {
    throw_installed_source_completion_failure(
      @node_journal.coded_error("InstalledSourceReadChildBusy"),
    )
  }
}

///|
#export_name("clientInstalledSourceReaderCompletionStartChild")
pub fn client_installed_source_reader_completion_start_child(
  completion : InstalledSourceReaderCompletion,
  start : () -> @js_async.Promise[JsInstalledSourceSettlementValue],
) -> @js_async.Promise[JsInstalledSourceSettlementValue] {
  client_installed_source_reader_completion_current(completion, false)
  if completion.failure is Some(cause) {
    throw_installed_source_completion_failure(cause)
  }
  if completion.child is Some(_) {
    let cause = @node_journal.coded_error("InstalledSourceReadChildBusy")
    completion.failure = Some(cause)
    throw_installed_source_completion_failure(cause)
  }
  let original = start()
  completion.child = Some(original)
  observe_installed_source_child(original, () => completion.child = None, cause => {
    if completion.failure is None {
      completion.failure = Some(cause)
    }
    completion.child = None
  })
  original
}

///|
async fn[Value] await_installed_source_completion(
  action : () -> @js_async.Promise[Value],
) -> Result[Value, @node_journal.HostError] noraise {
  let unavailable = @node_journal.coded_error("InstalledSourceReadChildClosed")
  @node_journal.await_value(action, cause => cause, unavailable) catch {
    _ => Err(unavailable)
  }
}

///|
fn installed_source_completion_cause(
  cause : JsSourcePageOutcome,
) -> @node_journal.HostError = "%identity"

///|
extern "js" fn installed_source_completion_no_rows() -> JsInstalledSourceSettlementValue = "() => undefined"

///|
extern "js" fn installed_source_completion_result(
  pages : Int32,
  rows : Double,
) -> JsInstalledSourceSettlementValue =
  #|(pages, rowCount) => Object.freeze({pages, rowCount})

///|
#export_name("clientInstalledSourceReaderCompletionRun")
pub fn client_installed_source_reader_completion_run(
  completion : InstalledSourceReaderCompletion,
  settlement : InstalledSourceResponseSettlement,
  read : () -> @js_async.Promise[JsInstalledSourceSettlementValue],
  verify : () -> @js_async.Promise[Unit],
  consume : (JsInstalledSourceSettlementValue) -> @js_async.Promise[
    JsInstalledSourceSettlementValue,
  ],
  response_count : () -> Int32,
) -> @js_async.Promise[JsInstalledSourceSettlementValue] {
  @js_async.Promise::from_async(() => {
    defer {
      completion.active = false
      completion.failure = None
    }
    // A provider can wrap the original rejection of an awaited child.
    // An unawaited child's later rejection cannot replace an earlier cause.
    let primary = match await_installed_source_completion(read) {
      Err(cause) => Some(completion.failure.unwrap_or(cause))
      Ok(_) => None
    }
    let primary = if completion.child is Some(child) {
      let joined = await_installed_source_completion(() => child)
      match (primary, joined, completion.failure) {
        (None, Err(cause), _) => Some(cause)
        (None, Ok(_), None) =>
          Some(@node_journal.coded_error("InstalledSourceReadChildNotJoined"))
        _ => primary
      }
    } else {
      primary
    }
    let failure = if primary is Some(_) { primary } else { completion.failure }
    if failure is Some(cause) {
      return reject_installed_source_completion(cause)
    }
    if settle_installed_source_response(
        settlement,
        PendingObservation,
        installed_source_completion_no_rows,
        verify,
        consume,
      )
      is Err(cause) {
      return reject_installed_source_completion(
        installed_source_completion_cause(cause),
      )
    }
    match await_installed_source_completion(verify) {
      Ok(_) =>
        installed_source_completion_result(response_count(), settlement.rows)
      Err(cause) => reject_installed_source_completion(cause)
    }
  })
}
