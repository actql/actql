///|
#external
type JsCatalogHttpPort

///|
extern "js" fn JsCatalogHttpPort::authorize(
  self : Self,
  name : String,
) -> @js_async.Promise[JsQueryHttpValue] = "(port, name) => port.authorize(name)"

///|
extern "js" fn JsCatalogHttpPort::send(
  self : Self,
  authorization : JsQueryHttpValue,
  path : String,
  max_bytes : Int32,
  retain_original : Bool,
) -> @js_async.Promise[JsQueryHttpValue] = "(port, authorization, path, maxBytes, retainOriginal) => port.send(authorization, path, maxBytes, retainOriginal)"

///|
extern "js" fn JsCatalogHttpPort::same_binding(
  self : Self,
  scope : JsQueryHttpValue,
  original : JsQueryHttpValue,
) -> Bool = "(port, scope, original) => port.sameBinding(scope, original)"

///|
extern "js" fn JsCatalogHttpPort::cancelled(self : Self) -> Bool =
  #|port => port.cancelled()

///|
extern "js" fn JsCatalogHttpPort::construct(
  self : Self,
  action : () -> Unit,
) -> Unit = "(port, action) => { port.construct(action); }"

///|
extern "js" fn JsCatalogHttpPort::accept_describe(
  self : Self,
  name : String,
  response : JsQueryHttpValue,
) -> Unit = "(port, name, response) => { port.acceptDescribe(name, response); }"

///|
extern "js" fn raw_catalog_authorization_scope(
  value : JsQueryHttpValue,
) -> JsQueryHttpValue = "(value) => value?.scope"

///|
extern "js" fn is_nullish_http_value(value : JsQueryHttpValue) -> Bool =
  #|value => value === undefined || value === null

///|
fn optional_http_value(value : JsQueryHttpValue) -> JsQueryHttpValue? {
  if is_nullish_http_value(value) {
    None
  } else {
    Some(value)
  }
}

///|
fn catalog_authorization_scope(value : JsQueryHttpValue) -> JsQueryHttpValue? {
  optional_http_value(raw_catalog_authorization_scope(value))
}

///|
extern "js" fn catalog_has_grant(value : JsQueryHttpValue) -> Bool = "(value) => Boolean(value?.grant)"

///|
extern "js" fn catalog_use_id(value : JsQueryHttpValue) -> String? = "(value) => typeof value?.useId === 'string' ? value.useId : undefined"

///|
extern "js" fn catalog_scope_operation(value : JsQueryHttpValue) -> String? = "(value) => typeof value?.operation === 'string' ? value.operation : undefined"

///|
extern "js" fn catalog_scope_generation_valid(value : JsQueryHttpValue) -> Bool = "(value) => Number.isInteger(value?.siteGeneration) && value.siteGeneration >= 0 && value.siteGeneration <= 2147483647"

///|
#export_name("salesforceCatalogListAuthorizationScope")
pub fn salesforce_catalog_list_authorization_scope(
  authorization : JsQueryHttpValue,
) -> JsQueryHttpValue {
  guard catalog_authorization_scope(authorization) is Some(scope) &&
    catalog_has_grant(authorization) &&
    catalog_scope_operation(scope) is Some("salesforce:catalog:list") &&
    catalog_use_id(authorization) is Some(use_id) &&
    !use_id.is_empty() &&
    catalog_scope_generation_valid(scope) else {
    throw_salesforce_http_error("InvalidSalesforceCatalogAuthorization")
    panic()
  }
  scope
}

///|
extern "js" fn catalog_sync_error(
  issue : SalesforceCatalogBridgeIssue,
) -> JsQueryHttpValue =
  #|issue => Object.assign(new Error("MoonBitHostFailure", {cause: issue}), {code: "MoonBitHostFailure"})

///|
extern "js" fn catalog_failure_code(value : JsQueryHttpValue) -> String? = "(value) => typeof value?.code === 'string' ? value.code : undefined"

///|
extern "js" fn catalog_response_body(value : JsQueryHttpValue) -> Bytes = "(value) => value.body"

///|
extern "js" fn catalog_response_use_id(value : JsQueryHttpValue) -> String? = "(value) => value.useCid"

///|
extern "js" fn catalog_body_base64(value : Bytes) -> String = "(body) => Buffer.from(body.buffer, body.byteOffset, body.byteLength).toString('base64')"

///|
extern "js" fn catalog_original_response(
  name : String,
  path : String,
  response : JsQueryHttpValue,
) -> JsQueryHttpValue =
  #|(name, path, response) => Object.freeze({name, path, response})

///|
extern "js" fn catalog_drive_result(
  scope : JsQueryHttpValue,
  status : String,
  interruption : String?,
  bodies : FixedArray[String?],
  uses : FixedArray[String?],
  digests : FixedArray[String?],
  originals : FixedArray[JsQueryHttpValue]?,
) -> JsQueryHttpValue =
  #|(scope, status, interruptionCode, bodies, useCids, digests, originals) => ({
  #|  ok: true, value: Object.freeze({scope, status, interruptionCode,
  #|    bodies: Object.freeze(bodies), useCids: Object.freeze(useCids), digests: Object.freeze(digests),
  #|    originals: originals === undefined ? undefined : Object.freeze(originals)})
  #|})

///|
extern "js" fn new_catalog_originals() -> FixedArray[JsQueryHttpValue] = "() => []"

///|
extern "js" fn append_catalog_original(
  originals : FixedArray[JsQueryHttpValue],
  original : JsQueryHttpValue,
) -> Unit = "(originals, original) => { originals.push(original); }"

///|
extern "js" fn node_catalog_discovery_request(
  path : String,
  max_response_bytes : Int32,
) -> JsQueryHttpValue =
  #|(path, maxResponseBytes) => Object.freeze({
  #|  operation: 'salesforce:catalog:list', method: 'GET', path, maxResponseBytes
  #|})

///|
#export_name("salesforceCatalogListingRequest")
pub fn salesforce_catalog_listing_request(
  endpoint : @catalog.CatalogHttpEndpoint,
  max_bytes : Int32,
  retain : Bool,
  max_retained : Int32,
) -> JsQueryHttpValue {
  node_catalog_discovery_request(
    @catalog.catalog_http_path(endpoint, None).unwrap(),
    if retain {
      max_bytes.min(max_retained)
    } else {
      max_bytes
    },
  )
}

///|
extern "js" fn reject_catalog_listing(reason : Int32) -> Unit =
  #|reason => { throw Object.assign(new Error("SalesforceCatalogListRejected"), {
  #|  code: "SalesforceCatalogListRejected", reason
  #|}); }

///|
#export_name("salesforceProjectHttpListing")
pub fn salesforce_project_http_listing(
  accepted : Bool,
  status : Int32,
  body : Bytes,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_resources : Int32,
  max_selected : Int32,
  max_name_units : Int32,
  resources : FixedArray[String]?,
) -> @catalog.ResourceListing raise SalesforceCatalogBridgeIssue {
  if !accepted {
    reject_catalog_listing(
      salesforce_catalog_http_failure(status, body, max_bytes),
    )
    raise InvalidResource
  }
  match resources {
    None =>
      salesforce_project_listing(
        body, max_bytes, max_nodes, max_depth, max_resources, max_selected, max_name_units,
      )
    Some(names) =>
      salesforce_project_listing_for(
        body,
        max_bytes,
        max_nodes,
        max_depth,
        max_resources,
        max_selected,
        max_name_units,
        Array::from_fixed_array(names),
      )
  }
}

///|
#export_name("salesforceDriveCatalogDescribes")
pub fn salesforce_drive_catalog_describes(
  port : JsCatalogHttpPort,
  sync : @catalog.CatalogSync,
  endpoint : @catalog.CatalogHttpEndpoint,
  initial_scope : JsQueryHttpValue,
  total : Int32,
  max_bytes : Int32,
  retain_bodies : Bool,
  retained_limit : Int32,
  initial_bytes : Int32,
  retain_originals : Bool,
) -> @js_async.Promise[JsQueryHttpValue] {
  @js_async.Promise::from_async(() => {
    let scope = Ref(optional_http_value(initial_scope))
    let named = scope.val is None
    let retained_bytes = Ref(initial_bytes)
    let bodies = FixedArray::make(total, None)
    let uses = FixedArray::make(total, None)
    let digests = FixedArray::make(total, None)
    let originals = if retain_originals {
      Some(new_catalog_originals())
    } else {
      None
    }
    let mut interruption = None
    let mut original_failure = None
    let mut index = 0
    while @catalog.catalog_sync_next(sync) is Some(name) {
      match query_port_call(() => port.cancelled()) {
        Err(error) => return query_drive_failed(error)
        Ok(true) => {
          interruption = Some("SalesforceCatalogCancelled")
          break
        }
        Ok(false) => ()
      }
      let observed = (async fn() -> Result[Unit, JsQueryHttpValue] {
        let authorization = match await_query_port(() => port.authorize(name)) {
          Ok(value) => value
          Err(error) => return Err(error)
        }
        guard catalog_authorization_scope(authorization) is Some(next_scope) &&
          catalog_has_grant(authorization) &&
          catalog_scope_operation(next_scope)
          is Some("salesforce:catalog:describe") &&
          catalog_use_id(authorization) is Some(use_id) &&
          (
            named ||
            (!use_id.is_empty() && catalog_scope_generation_valid(next_scope))
          ) else {
          return Err(query_drive_error("InvalidSalesforceCatalogAuthorization"))
        }
        if scope.val is Some(original) {
          guard port.same_binding(next_scope, original) else {
            return Err(
              query_drive_error(
                if named {
                  "InvalidSalesforceCatalogAuthorization"
                } else {
                  "ForeignSalesforceCatalogBinding"
                },
              ),
            )
          }
        } else {
          scope.val = Some(next_scope)
        }
        let remaining = if retain_bodies {
          retained_limit - retained_bytes.val
        } else {
          max_bytes
        }
        if remaining < 1 {
          return Err(query_drive_error("SalesforceCatalogRetainedLimit"))
        }
        guard @catalog.catalog_http_path(endpoint, Some(name)) is Some(path) else {
          return Err(query_drive_error("InvalidSalesforceCatalogResource"))
        }
        let response = match
          await_query_port(() => {
            port.send(
              authorization,
              path,
              max_bytes.min(remaining),
              retain_originals,
            )
          }) {
          Ok(value) => value
          Err(error) => return Err(error)
        }
        if originals is Some(values) {
          append_catalog_original(
            values,
            catalog_original_response(name, path, response),
          )
        }
        query_port_call(() => {
          port.construct(() => {
            let body = catalog_response_body(response)
            if retain_bodies {
              retained_bytes.val += body.length()
              bodies[index] = Some(catalog_body_base64(body))
            }
            uses[index] = catalog_response_use_id(response)
            digests[index] = Some(@catalog.catalog_response_sha256(body))
            port.accept_describe(name, response)
          })
        })
      })()
      match observed {
        Ok(_) => index += 1
        Err(error) => {
          let code = catalog_failure_code(error)
          if code is Some("MoonBitHostFailure" | "InvalidHostRuntimeResult") {
            return query_drive_failed(error)
          }
          interruption = Some(
            if port.cancelled() {
              "SalesforceCatalogCancelled"
            } else {
              code.unwrap_or("SalesforceCatalogInterrupted")
            },
          )
          if retain_originals {
            original_failure = Some(error)
          }
          break
        }
      }
    }
    if interruption is Some(_) &&
      @catalog.cancel_catalog_sync(sync) is Err(issue) {
      return query_drive_failed(catalog_sync_error(Sync(issue)))
    }
    if @catalog.finish_catalog_sync(sync) is Err(issue) {
      return query_drive_failed(catalog_sync_error(Sync(issue)))
    }
    let completed = @catalog.catalog_sync_is_complete(sync)
    if original_failure is Some(error) {
      return query_drive_failed(error)
    }
    guard scope.val is Some(scope) else {
      return query_drive_failed(
        query_drive_error(
          interruption.unwrap_or("SalesforceCatalogInterrupted"),
        ),
      )
    }
    catalog_drive_result(
      scope,
      if interruption is Some(_) {
        "interrupted"
      } else if named {
        "observed"
      } else if completed {
        "complete"
      } else {
        "partial"
      },
      interruption,
      bodies,
      uses,
      digests,
      if interruption is None {
        originals
      } else {
        None
      },
    )
  })
}

///|
#external
priv type JsCatalogOriginalStore

///|
extern "js" fn new_catalog_original_store() -> JsCatalogOriginalStore = "() => new WeakMap()"

///|
let catalog_original_store : JsCatalogOriginalStore = new_catalog_original_store()

///|
extern "js" fn put_catalog_originals(
  store : JsCatalogOriginalStore,
  result : JsQueryHttpValue,
  credential : JsQueryHttpValue,
  responses : FixedArray[JsQueryHttpValue],
) -> Unit =
  #|(store, result, credential, responses) => { store.set(result, {credential, responses}); }

///|
extern "js" fn get_catalog_original(
  store : JsCatalogOriginalStore,
  result : JsQueryHttpValue,
) -> JsQueryHttpValue = "(store, result) => store.get(result)"

///|
extern "js" fn catalog_original_credential(
  original : JsQueryHttpValue,
) -> JsQueryHttpValue = "(original) => original.credential"

///|
extern "js" fn catalog_original_responses(
  original : JsQueryHttpValue,
) -> FixedArray[JsQueryHttpValue] = "(original) => original.responses"

///|
/// Only the driver's complete original inventory is registered for a result.
#export_name("salesforceRetainNamedDescribeOriginals")
pub fn salesforce_retain_named_describe_originals(
  result : JsQueryHttpValue,
  credential : JsQueryHttpValue,
  responses : FixedArray[JsQueryHttpValue]?,
) -> Unit {
  if responses is Some(responses) {
    put_catalog_originals(catalog_original_store, result, credential, responses)
  }
}

///|
#export_name("salesforceBorrowNamedDescribeOriginals")
pub fn salesforce_borrow_named_describe_originals(
  result : JsQueryHttpValue,
  credential : JsQueryHttpValue,
  names : FixedArray[String]?,
) -> FixedArray[JsQueryHttpValue]? {
  guard optional_http_value(
      get_catalog_original(catalog_original_store, result),
    )
    is Some(original) &&
    physical_equal(catalog_original_credential(original), credential) &&
    names is Some(names) else {
    return None
  }
  let responses = catalog_original_responses(original)
  if responses.length() != names.length() {
    return None
  }
  Some(responses)
}
