///|
pub(all) enum InstalledLinkedEffectConfigurationIssue {
  InvalidConfiguration
  ForeignAccount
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
pub(all) struct InstalledLinkedEffectSite {
  origin : String
  authority : String
  secret_path : String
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
