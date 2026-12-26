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
pub(all) struct InstalledLinkedEffectApprovedRow {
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
pub(all) struct InstalledLinkedEffectBoundRow {
  logical_cid : String
  request_cid : String
  body : String
}

///|
/// The physical form of one checked linked mutation. The Host issues the
/// request and commits the projected outcome under its original claim.
pub(all) struct InstalledLinkedEffectDelivery {
  original : InstalledLinkedEffectBoundRow
  recovery_wire : String
  request : @http.Request
  project : (@http.Response) -> Json?
}

///|
pub(all) struct InstalledLinkedEffectMember {
  resource : String
  mapping_ref : String
  mapping_cid : String
}

///|
pub(all) enum InstalledLinkedEffectObservation {
  Verified
  Before(String, String)
}

///|
pub(all) struct InstalledLinkedEffectRead {
  resource : String
  checks_target : Bool
  request : @http.Request
  capacity : @execution.ExecutionCapacity
  project : (@http.Response) -> InstalledLinkedEffectObservation?
}

///|
pub(all) struct InstalledLinkedEffectRecipe {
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
  metadata_units : Int64
}

///|
pub(all) struct InstalledLinkedEffectReadRecipe {
  operation : String
  max_request_bytes : Int32
  max_response_bytes : Int32
  checks_target : Bool
}

///|
pub(all) struct InstalledLinkedEffectDeliveryCodec {
  revision : String
  describe : FixedArray[InstalledLinkedEffectRead]
  target_read_recipes : FixedArray[InstalledLinkedEffectReadRecipe]
  logical_cid : (String, String) -> String?
  footprint : Json
  recovery_binding : (String, String, String, Json, String) -> Json?
  recovery_envelope : (Json, Json, Array[Json]) -> Json
  target_checks : (String, (Int64, Int64) -> Bool) -> Result[
    FixedArray[InstalledLinkedEffectRead],
    InstalledHttpEffectDeclarationIssue,
  ]
  prepare : (InstalledLinkedEffectApprovedRow, (Int64, Int64) -> Bool) -> Result[
    InstalledLinkedEffectDelivery,
    InstalledHttpEffectDeclarationIssue,
  ]
  recipe : InstalledLinkedEffectRecipe
}
