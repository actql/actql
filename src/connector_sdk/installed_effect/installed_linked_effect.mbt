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
