///|
/// The original installation and current Account to match against a saved
/// request. The Host supplies these from the same funded Read.
pub(all) struct InstalledHttpEffectTargetInput {
  profile : @decode.Cursor
  site : @decode.Cursor
  account : Bytes
  authority : String
  connection : String
  origin : String
  resource : String
}

///|
/// The connector supplies the exact mapping predicate and the declared target
/// read. Matching the original dispatch and claiming it stay with the Host.
pub(all) struct InstalledHttpEffectTarget {
  owns_mapping : (@decode.Cursor) -> Bool
  read_resource : (String, @http.Request)?
}

///|
pub type InstalledHttpEffectTargetAdmitter = (InstalledHttpEffectTargetInput) -> InstalledHttpEffectTarget?

///|
/// Nonsecret originals selected by the Host's funded approved Read. The
/// connector checks and projects them without opening a credential or Store.
pub(all) struct InstalledHttpEffectSavedCreateInput {
  profile : @decode.Cursor
  site : @decode.Cursor
  publication : @decode.Cursor
  account : Bytes
  installation_root : String
  registration : String
  principal : String
  binding_cid : String
  selected_target : String
  mapping : @decode.Cursor
  recovery : @decode.Cursor
  row_count : Int32
}

///|
pub(all) struct InstalledHttpEffectCreateConfirmation {
  resource : String
  request : @http.Request
  project : (@http.Response) -> String?
}

///|
pub(all) enum InstalledHttpEffectCreateReply {
  Terminal(String)
  Confirm(InstalledHttpEffectCreateConfirmation)
  Unresolved
}

///|
pub(all) struct InstalledHttpEffectSavedCreateRow {
  request_cid : String
  logical_request_cid : String
  request : @http.Request
  target_resource : String
  target_read : @http.Request
  target_current : (@http.Response) -> Bool?
  project : (Int32, Array[(String, String)]?, Bytes) -> InstalledHttpEffectCreateReply
}

///|
/// The existing connector constructors and the physical request extents used
/// for the original row. The Host composes them with its Store and transport.
pub(all) struct InstalledHttpEffectSavedCreateRecipe {
  constructors : Array[
    (@execution.ExecutionCapacity, @source.ParseLimits?, @source.ParseLimits?),
  ]
  write : @http.Request
  target_read : @http.Request
  metadata_units : Int64
}

///|
pub(all) struct InstalledHttpEffectSavedCreate {
  revision : String
  original_runtime_cid : String
  resource : String
  authority : String
  connection : String
  origin : String
  credential_environment : String
  ca_path : String?
  recipe : InstalledHttpEffectSavedCreateRecipe
  restore_row : (Int32, @canonical.CanonicalValue, String) -> InstalledHttpEffectSavedCreateRow?
}

///|
pub type InstalledHttpEffectSavedCreateAdmitter = (
  InstalledHttpEffectSavedCreateInput,
) -> InstalledHttpEffectSavedCreate?

///|
/// The canonical identity of the installed connector's original Account
/// context. It is reproduced from the admitted managed root and principal.
pub fn installed_http_effect_site_context_cid(
  root : String,
  principal : String,
  registration : String,
) -> String? {
  installed_http_effect_value_cid({
    "version": "actql-installed-row-source-context/0.1",
    "root": Json(root),
    "principalId": Json(principal),
    "connectorRegistration": Json(registration),
  })
}

///|
/// These records have a closed shape but variable text. Hash the canonical
/// value under the actual representation extent of the already funded inputs.
pub fn installed_http_effect_value_cid(value : Json) -> String? {
  let units = value.stringify().length()
  guard units <= 715827882 else { return None }
  try {
    let canonical = @canonical.from_json(value, units, units, units)
    Some(@canonical.cid_value(canonical, 3 * units, units, units))
  } catch {
    _ => None
  }
}

///|
/// The same standard installed row-driver capability used in Preview:
/// portable re-admission supplies the original runtime and logical requests.
pub fn installed_row_effect_capability_value(
  registration : String,
  revision : String,
  runtime_cid : String,
  binding_cid : String,
  connection : String,
  resource : String,
  mapping_cid : String,
  operation : String,
  requests : Array[Json],
) -> Json {
  {
    "version": "actql-installed-row-effect-capability/0.1",
    "connector_registration": Json(registration),
    "connector_revision": Json(revision),
    "runtime_bundle_cid": Json(runtime_cid),
    "binding_cid": Json(binding_cid),
    "connection": Json(connection),
    "resource": Json(resource),
    "mapping_cid": Json(mapping_cid),
    "operation": Json(operation),
    "route": "single_serial",
    "idempotency": "unavailable",
    "request_cids": Json::array(requests),
  }
}
