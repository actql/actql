///|
/// Provider facts for a saved request. The Host matches the current Account
/// and the selected Site to the original request before this projection.
pub(all) struct InstalledHttpEffectTargetInput {
  profile : @decode.Cursor
  site : InstalledHttpEffectCreateSite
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
  publication_matches : (InstalledHttpEffectCreateSite, @decode.Cursor) -> Bool
}

///|
pub type InstalledHttpEffectOriginalsAdmitter = (@decode.Cursor) -> InstalledHttpEffectOriginals?

///|
pub(all) enum InstalledHttpEffectDeclarationIssue {
  InvalidConfiguration
  ConfigurationCapacity
  // Only the checked candidate may expose this projection, after the Host
  // verifies the original metadata. Other declaration paths fail closed.
  RefusedWriteValue(field~ : String, kind~ : String, expected_type~ : String)
}

///|
/// Provider fields from the selected Site. The Host binds Site identity and
/// credential identity after the provider admits the write recipe.
pub(all) struct InstalledHttpEffectCreateSite {
  origin : String
  fields : Map[String, @decode.Cursor]
}

///|
/// Nonsecret originals selected by the Host's funded Read. An installed
/// Create selects the same connector contract for preparation and recovery.
pub(all) struct InstalledHttpEffectCreateInput {
  profile : @decode.Cursor
  site : InstalledHttpEffectCreateSite
  publication : @decode.Cursor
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
  target_resource : String
  confirmation_resource : String?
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
  resource : String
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
/// Provider binding fields and the recipe they describe. Site and credential
/// fields are added by the Host from the original adopted Site.
pub type InstalledHttpEffectCreateAdmitter = (InstalledHttpEffectCreateInput) -> (
  Map[String, Json],
  InstalledHttpEffectCreate,
)?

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
/// The standard opaque row footprint commits the provider's boundary and
/// the same Mapping identity scheme used by the installed row Effect.
pub fn installed_opaque_row_effect_footprint(
  registration : String,
  resource : String,
  resource_kind : String,
  boundary : String,
  primary_identity : String,
) -> Json? {
  installed_opaque_row_footprint_value(
    registration,
    resource,
    resource_kind,
    boundary,
    Json(primary_identity),
  )
}

///|
/// An installed collection has the same opaque footprint and a null primary
/// identity. Preserve its original scheme preimage.
pub fn installed_opaque_collection_effect_footprint(
  registration : String,
  resource : String,
  resource_kind : String,
  boundary : String,
) -> Json? {
  installed_opaque_row_footprint_value(
    registration,
    resource,
    resource_kind,
    boundary,
    Json::null(),
  )
}

///|
fn installed_opaque_row_footprint_value(
  registration : String,
  resource : String,
  resource_kind : String,
  boundary : String,
  primary_identity : Json,
) -> Json? {
  guard installed_http_effect_value_cid({
      "version": "actql-installed-row-effect-identity-scheme/0.1",
      "connector_registration": Json(registration),
      "resource": Json(resource),
      "primary_identity": primary_identity,
    })
    is Some(scheme) else {
    return None
  }
  Some({
    "kind": "opaque",
    "provider_boundary_cid": Json(boundary),
    "provider_namespace": Json(registration),
    "resource_kind": Json(resource_kind),
    "resource_identity_scheme_cid": Json(scheme),
    "provider_object_identity_cids": [],
  })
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
  resource : String
  operation : String
  request_operation : String
  request_method : String
  request_body_empty : Bool
}

///|
pub type InstalledHttpEffectSavedOriginalAdmitter = (
  @decode.ObjectView,
  Bytes,
  (Int64, Int64) -> Bool,
) -> Result[
  (InstalledHttpEffectSavedTarget) -> Bool,
  InstalledHttpEffectDeclarationIssue,
]

///|
pub(all) struct InstalledHttpEffectMissingTarget {
  operation : String
  path : String
}

///|
/// Site facts used by the connector's publication codec after the Host has
/// checked the original authority and connection.
pub(all) struct InstalledHttpEffectPublishedSite {
  namespace_id : String
  principal : String
  environment : String
  site_key : String
  site_generation : Int32
  origin : String
  fields : Map[String, @decode.Cursor]
}

///|
/// The Site check needs the published selector even before an Account has
/// selected visible resources. Only the projection may enter Program Check.
pub struct InstalledHttpEffectPublishedDeclaration {
  connector_id : String
  catalog_cid : String
  visible : (@rows.RowDeclaration, Array[String])?
}

///|
/// Derive both identities from the same restored declaration. A visible
/// Command has no Mapping bodies, whereas an invisible resource has no
/// declaration at all.
pub fn installed_http_effect_published_declaration(
  declaration : @rows.RowDeclaration,
  visible_mappings : Array[String]?,
) -> InstalledHttpEffectPublishedDeclaration {
  {
    connector_id: declaration.connector_id,
    catalog_cid: declaration.catalog_cid,
    visible: visible_mappings.map(mappings => (declaration, mappings)),
  }
}

///|
/// Recheck the sealed publication against the same installed environment used
/// to issue it. The Request's composed environment is checked separately.
pub type InstalledHttpEffectPublicationEnvironment = (
  @rows.RowDeclaration,
  Array[String],
) -> Result[String, InstalledHttpEffectDeclarationIssue]

///|
/// Original declaration inputs selected from the adopted Effect profile,
/// Site and publication. A connector can only project the declaration already
/// present in these originals.
pub(all) struct InstalledHttpEffectPublishedOriginalInput {
  connector_id : String
  writes : @decode.Cursor
  site : InstalledHttpEffectPublishedSite
  publication : @decode.Cursor
  publication_bytes : Bytes
  publication_environment : InstalledHttpEffectPublicationEnvironment
  project_scope : InstalledHttpEffectProjectScope?
  fund : (Int64, Int64) -> Bool
}

///|
/// Original project and issuer identities for selectors produced by its Source.
pub(all) struct InstalledHttpEffectProjectScope {
  managed_root : String
  issuer : String
  signing_key : String
}

///|
/// Check the provider's publication and the same admitted Program before
/// lending a target read from the original Member and Operation.
pub(all) struct InstalledHttpEffectPublishedTargetInput {
  connector_id : String
  writes : @decode.Cursor
  site : InstalledHttpEffectPublishedSite
  publication : @decode.Cursor
  publication_bytes : Bytes
  publication_environment : InstalledHttpEffectPublicationEnvironment
  operation : String
  path : String
  environment : @environment.WireEnvironment
  members_match : ((String, String, String) -> Bool) -> Bool
  fund : (Int64, Int64) -> Bool
}
