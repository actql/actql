///|
#external
type JsQueryHttpPort

///|
#external
type JsQueryHttpValue

///|
extern "js" fn invoke_query_port(
  action : () -> Unit,
  refused : (JsQueryHttpValue) -> Unit,
) -> Unit =
  #|(action, refused) => {
  #|  try { action(); } catch (error) { refused(error); }
  #|}

///|
fn[T] query_port_call(action : () -> T) -> Result[T, JsQueryHttpValue] {
  let result = Ref(None)
  invoke_query_port(() => result.val = Some(Ok(action())), error => {
    result.val = Some(Err(error))
  })
  result.val.unwrap()
}

///|
extern "js" fn invoke_query_promise(
  action : () -> @js_async.Promise[JsQueryHttpValue],
  resolve : (JsQueryHttpValue) -> Unit,
  reject : (JsQueryHttpValue) -> Unit,
) -> @js_async.Promise[Unit] =
  #|(action, resolve, reject) => Promise.resolve().then(action).then(resolve, reject)

///|
async fn await_query_port(
  action : () -> @js_async.Promise[JsQueryHttpValue],
) -> Result[JsQueryHttpValue, JsQueryHttpValue] {
  let result = Ref(Err(query_drive_error("SalesforceQueryInterrupted")))
  invoke_query_promise(action, value => result.val = Ok(value), error => {
    result.val = Err(error)
  }).wait() catch {
    _ => ()
  }
  result.val
}

///|
extern "js" fn query_drive_error(code : String) -> JsQueryHttpValue = "(code) => Object.assign(new Error(code), {code})"

///|
extern "js" fn JsQueryHttpPort::next_path(self : Self) -> String? =
  #|port => port.nextPath() ?? undefined

///|
extern "js" fn JsQueryHttpPort::send_initial(
  self : Self,
  path : String,
) -> @js_async.Promise[JsQueryHttpValue] = "(port, path) => port.sendInitial(path)"

///|
extern "js" fn JsQueryHttpPort::send_next(
  self : Self,
  path : String,
  index : Int32,
) -> @js_async.Promise[JsQueryHttpValue] = "(port, path, index) => port.sendNext(path, index)"

///|
extern "js" fn query_reply_accepted(response : JsQueryHttpValue) -> Bool =
  #|response => response.accepted === true

///|
extern "js" fn JsQueryHttpPort::charge(
  self : Self,
  response : JsQueryHttpValue,
) -> @js_async.Promise[JsQueryHttpValue] = "(port, response) => port.charge(response.body)"

///|
extern "js" fn JsQueryHttpPort::accept_page(
  self : Self,
  path : String,
  response : JsQueryHttpValue,
) -> JsQueryHttpValue = "(port, path, response) => port.acceptPage(path, response.body)"

///|
extern "js" fn JsQueryHttpPort::consume_page(
  self : Self,
  page : JsQueryHttpValue,
  path : String,
  index : Int32,
  charge : JsQueryHttpValue,
) -> @js_async.Promise[JsQueryHttpValue] = "(port, page, path, pageIndex, charge) => port.consumePage(page, Object.freeze({path, pageIndex, charge}))"

///|
extern "js" fn JsQueryHttpPort::acknowledge_page(
  self : Self,
  page : JsQueryHttpValue,
) -> Unit = "(port, page) => { port.acknowledgePage(page); }"

///|
extern "js" fn JsQueryHttpPort::page_digest(
  self : Self,
  page : JsQueryHttpValue,
) -> String =
  #|(port, page) => port.pageDigest(page)

///|
extern "js" fn JsQueryHttpPort::page_rows(
  self : Self,
  page : JsQueryHttpValue,
) -> Int32 =
  #|(port, page) => port.pageRows(page)

///|
extern "js" fn JsQueryHttpPort::complete(self : Self) -> Bool =
  #|port => port.complete()

///|
extern "js" fn JsQueryHttpPort::finish(self : Self) -> JsQueryHttpValue =
  #|port => port.finish()

///|
extern "js" fn JsQueryHttpPort::interrupt(self : Self) -> Unit =
  #|port => { port.interrupt(); }

///|
extern "js" fn query_page_receipt(
  path : String,
  response : JsQueryHttpValue,
  response_sha256 : String,
  rows : Int32,
) -> JsQueryHttpValue =
  #|(path, response, responseSha256, rows) => Object.freeze({
  #|  path, useCid: response.useCid, responseSha256, rows
  #|})

///|
extern "js" fn new_query_page_receipts() -> FixedArray[JsQueryHttpValue] = "() => []"

///|
extern "js" fn append_query_page_receipt(
  receipts : FixedArray[JsQueryHttpValue],
  receipt : JsQueryHttpValue,
) -> Unit = "(receipts, receipt) => { receipts.push(receipt); }"

///|
extern "js" fn query_drive_ok(
  completion : JsQueryHttpValue,
  pages : FixedArray[JsQueryHttpValue],
) -> JsQueryHttpValue =
  #|(completion, pages) => ({ok: true, value: Object.freeze({...completion, pages: Object.freeze(pages)})})

///|
extern "js" fn query_drive_failed(error : JsQueryHttpValue) -> JsQueryHttpValue =
  #|cause => ({ok: false, cause})

///|
#export_name("salesforceDriveQueryHttp")
pub fn salesforce_drive_query_http(
  port : JsQueryHttpPort,
) -> @js_async.Promise[JsQueryHttpValue] {
  @js_async.Promise::from_async(() => {
    let receipts = new_query_page_receipts()
    let ports : @salesforce_host.QueryHttpPorts[
      JsQueryHttpValue,
      JsQueryHttpValue,
      JsQueryHttpValue,
      JsQueryHttpValue,
    ] = {
      next_path: () => query_port_call(() => port.next_path()),
      send: (path, position) => {
        await_query_port(() => {
          match position {
            Initial => port.send_initial(path)
            Next(index) => port.send_next(path, index)
          }
        })
      },
      accepted: response => {
        query_port_call(() => query_reply_accepted(response))
      },
      charge: response => await_query_port(() => port.charge(response)),
      consume: (path, index, response, charge) => {
        let page = match
          query_port_call(() => port.accept_page(path, response)) {
          Ok(page) => page
          Err(issue) => return Err(issue)
        }
        match
          await_query_port(() => port.consume_page(page, path, index, charge)) {
          Ok(_) => ()
          Err(issue) => return Err(issue)
        }
        query_port_call(() => {
          port.acknowledge_page(page)
          append_query_page_receipt(
            receipts,
            query_page_receipt(
              path,
              response,
              port.page_digest(page),
              port.page_rows(page),
            ),
          )
        })
      },
      complete: () => query_port_call(() => port.complete()),
      finish: () => query_port_call(() => port.finish()),
      interrupt: () => query_port_call(() => port.interrupt()),
    }
    match @salesforce_host.drive_query_http(ports) {
      Ok(completion) => query_drive_ok(completion, receipts)
      Err(Host(issue)) => query_drive_failed(issue)
      Err(Rejected) =>
        query_drive_failed(query_drive_error("SalesforceQueryResourceRejected"))
      Err(Incomplete) =>
        query_drive_failed(query_drive_error("SalesforceQueryIncomplete"))
    }
  })
}

///|
#export_name("salesforceCheckQueryCatalogRefresh")
pub fn salesforce_check_query_catalog_refresh(
  status : String,
  recheck : () -> Unit,
) -> Unit {
  if status == "interrupted" {
    throw_salesforce_http_error("SalesforceCatalogRefreshInterrupted")
    return
  }
  recheck()
}

///|
extern "js" fn query_scope_generation_valid(value : JsQueryHttpValue) -> Bool =
  #|value => Number.isSafeInteger(value?.siteGeneration) && value.siteGeneration >= 0

///|
#export_name("salesforceQueryAuthorizationScope")
pub fn salesforce_query_authorization_scope(
  authorization : JsQueryHttpValue,
  original : JsQueryHttpValue,
  same_binding : (JsQueryHttpValue, JsQueryHttpValue) -> Bool,
) -> JsQueryHttpValue {
  guard catalog_authorization_scope(authorization) is Some(scope) &&
    catalog_has_grant(authorization) &&
    catalog_use_id(authorization) is Some(use_id) &&
    !use_id.is_empty() &&
    catalog_scope_operation(scope) is Some("salesforce:query:read") &&
    query_scope_generation_valid(scope) &&
    (match optional_http_value(original) {
      None => true
      Some(previous) => same_binding(scope, previous)
    }) else {
    throw_salesforce_http_error("InvalidSalesforceQueryAuthorization")
    panic()
  }
  scope
}
