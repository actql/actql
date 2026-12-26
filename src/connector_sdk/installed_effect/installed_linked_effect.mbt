///|
pub(all) enum InstalledLinkedEffectConfigurationIssue {
  InvalidConfiguration
}

///|
pub(all) struct InstalledLinkedEffectSourceReference {
  connector_id : String
  source_path : String
}

///|
pub(all) struct InstalledLinkedEffectSiteReference {
  scope : String
  site_path : String
  metadata_path : String
  read_resources : (String, String)
}

///|
pub(all) struct InstalledLinkedEffectMapping {
  resource_type : String
  marker_field : String
}

///|
pub(all) struct InstalledEffectApprovedRow {
  connector_id : String
  site_scope : String
  origin : String
  resource : String
  mapping_ref : String
  mapping_cid : String
  value_wire : String
  selector_wire : String
  dispatch_key_cid : String
}

///|
pub(all) struct InstalledEffectBoundRow {
  logical_cid : String
  request_cid : String
  body : String
}

///|
/// The physical form of one checked installed mutation. The Host issues the
/// request and commits the projected outcome under its original claim.
pub(all) struct InstalledEffectMutationDelivery {
  original : InstalledEffectBoundRow
  recovery_wire : String
  request : @http.Request
  project : (@http.Response) -> Json?
}

///|
pub(all) struct InstalledEffectMappingSelection {
  resource : String
  mapping_ref : String
  mapping_cid : String
}

///|
pub(all) enum InstalledEffectTargetObservation {
  Verified
  Before(String, String)
}

///|
pub(all) struct InstalledEffectMutationRead {
  resource : String
  checks_target : Bool
  request : @http.Request
  capacity : @execution.ExecutionCapacity
  project : (@http.Response) -> InstalledEffectTargetObservation?
}

///|
pub(all) struct InstalledEffectMutationRecipe {
  operation : String
  max_rows : Int32
  max_recovery_bytes : Int32
  row_input : @source.ParseLimits
  request : @execution.ExecutionCapacity
  finalization : @execution.ExecutionCapacity
  target : @execution.ExecutionCapacity
  response : @execution.ExecutionCapacity
  max_request_bytes : Int32
  max_response_bytes : Int32
  max_target_request_bytes : Int32
}

///|
pub(all) struct InstalledEffectMutationReadRecipe {
  operation : String
  max_request_bytes : Int32
  max_response_bytes : Int32
  checks_target : Bool
}

///|
/// Provider facts in the existing recovery domains. The Host combines them
/// with its original Site, checked Environment and ordered requests.
pub(all) struct InstalledEffectMutationRecovery {
  site_binding_version : String
  generation_version : String
  envelope_version : String
  binding_fields : Map[String, Json]
  writes : Array[Json]
}

///|
pub(all) struct InstalledEffectMutationCodec {
  revision : String
  describe : FixedArray[InstalledEffectMutationRead]
  target_read_recipes : FixedArray[InstalledEffectMutationReadRecipe]
  logical_cid : (String, String) -> String?
  footprint : Json
  recovery : InstalledEffectMutationRecovery
  target_checks : (String, (Int64, Int64) -> Bool) -> Result[
    FixedArray[InstalledEffectMutationRead],
    InstalledHttpEffectDeclarationIssue,
  ]
  prepare : (InstalledEffectApprovedRow, (Int64, Int64) -> Bool) -> Result[
    InstalledEffectMutationDelivery,
    InstalledHttpEffectDeclarationIssue,
  ]
  recipe : InstalledEffectMutationRecipe
}
