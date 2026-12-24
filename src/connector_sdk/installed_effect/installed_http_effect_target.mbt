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
pub(all) struct InstalledHttpEffectOriginals {
  site_path : String
  publication_path : String
  credential_authority : (@decode.Cursor, @decode.Cursor) -> String?
}

///|
pub type InstalledHttpEffectOriginalsAdmitter = (@decode.Cursor, Bytes) -> InstalledHttpEffectOriginals?

///|
pub(all) enum InstalledHttpEffectDeclarationIssue {
  InvalidConfiguration
  ConfigurationCapacity
}

///|
/// Public binding facts from the same admitted Site. The Host owns the
/// certificate path, secret reference, and signing material.
pub(all) struct InstalledHttpEffectCreateSite {
  origin : String
  authority : String
  signing_key : String
  site_key : String
  site_generation : Int32
  namespace_id : String
  environment : String
  fields : Map[String, @decode.Cursor]
}

///|
/// Nonsecret originals selected by the Host's funded Read. An installed
/// Create selects the same connector contract for preparation and recovery.
pub(all) struct InstalledHttpEffectCreateInput {
  profile : @decode.Cursor
  site : InstalledHttpEffectCreateSite
  publication : @decode.Cursor
  account : Bytes
  installation_root : String
  registration : String
  principal : String
  selected_target : String
  mapping : @decode.Cursor
}

///|
pub(all) struct InstalledHttpEffectCreateConfirmation {
  resource : String
  request : @http.Request
  project : (@http.Response) -> Json?
}

///|
pub(all) enum InstalledHttpEffectCreateReply {
  Terminal(Json)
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
pub(all) struct InstalledHttpEffectCreateRow {
  logical_request_cid : String
  target_resource : String
  target_read : @http.Request
  target_current : (@http.Response) -> Bool?
  finalize : (String) -> (String, Json)?
}

///|
pub(all) struct InstalledHttpEffectCreate {
  revision : String
  binding_cid : String
  resource : String
  connection : String
  footprint : Json
  recipe : InstalledHttpEffectSavedCreateRecipe
  recovery_binding : Json
  prepare_row : (@canonical.CanonicalValue) -> InstalledHttpEffectCreateRow?
  restore_row : (
    @decode.Cursor,
    Int32,
    Int32,
    @canonical.CanonicalValue,
    String,
  ) -> InstalledHttpEffectSavedCreateRow?
}

///|
pub type InstalledHttpEffectCreateAdmitter = (InstalledHttpEffectCreateInput) -> InstalledHttpEffectCreate?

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

///|
/// Exact member and request facts projected by the Host after the saved claim
/// has been matched. A provider validates its own adopted target and binding.
pub(all) struct InstalledHttpEffectSavedTarget {
  kind : String
  target : String
  mapping_ref : String
  mapping_cid : String
  connection : String
  authority : String
  resource : String
  origin : String
  credential_file : String?
  operation : String
  request_operation : String
  request_method : String
  request_body_empty : Bool
}

///|
pub(all) struct InstalledHttpEffectOriginalDocument {
  path : String
  body : Bytes
  content_cid : String
}

///|
pub(all) struct InstalledHttpEffectSavedOriginal {
  authority : String
  matches_target : (InstalledHttpEffectSavedTarget) -> Bool
}

///|
pub type InstalledHttpEffectSavedOriginalAdmitter = (
  @decode.Cursor,
  Bytes,
  InstalledHttpEffectOriginalDocument,
  InstalledHttpEffectOriginalDocument,
  (Int64, Int64) -> Bool,
) -> Result[
  InstalledHttpEffectSavedOriginal,
  InstalledHttpEffectDeclarationIssue,
]

///|
pub(all) struct InstalledHttpEffectMissingTarget {
  operation : String
  path : String
}

///|
/// Check the provider's publication and the same admitted Program before
/// lending a target read from the original Member and Operation.
pub(all) struct InstalledHttpEffectPublishedTargetInput {
  profile : @decode.Cursor
  site : @decode.Cursor
  publication : @decode.Cursor
  principal : String
  authority : String
  connection : String
  origin : String
  operation : String
  path : String
  environment_cid : String
  environment : @environment.WireEnvironment
  members_match : ((String, String, String) -> Bool) -> Bool
  fund : (Int64, Int64) -> Bool
}
