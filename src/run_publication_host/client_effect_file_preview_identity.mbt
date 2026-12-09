///|
/// Exact installed file target and selected Mapping facts already admitted by
/// the local Host. The encoder projects these facts into evidence identities.
pub(all) struct ClientEffectFilePreviewInstallation {
  connector_registration : String
  connector_revision : String
  runtime_bundle_cid : String
  binding_cid : String
  connection : String
  resource : String
  mapping_cid : String
  primary_identity : String
}

///|
pub(all) struct ClientEffectFilePreviewIdentity {
  capability_cid : String
  resource_identity_cid : String
}
