///|
/// Data borrowed from one admitted row. The Host measures first and funds
/// the bounded canonical output before asking for the request and digest.
pub(all) struct InstalledFileEffectProjection {
  measure : (@checkpoint.WireLimits) -> (Int32, Int32, Int32)?
  materialize : (@checkpoint.WireLimits) -> InstalledFileEffectRequest?
}

///|
pub(all) struct InstalledFileEffectRequest {
  request_wire : String
  request_cid : String
  identity : String
  changes_wire : String
  version : String
}

///|
pub(all) struct InstalledFileEffectCreateIdentity {
  run_definition_cid : String
  installation_cid : String
  effect_identity_cid : String
  mapping_cid : String
}

///|
pub(all) struct InstalledFileEffectCreatePreview {
  change : Json
  request_cid : String
  storage_key : String
}

///|
pub(all) enum InstalledFileEffectOperation {
  Create
  Update
  Delete
  Upsert
}

///|
/// The versioned target read resolves UPSERT to an insert or an update.
pub(all) enum InstalledFileEffectTargetChange {
  Insert
  Update
  Delete
}

///|
/// Pure conversions for an installed File Mapping. No callback receives an
/// Account, credential, writer, Store, dispatch lease or capacity owner.
pub(all) struct InstalledFileEffectCodec {
  registration : String
  revision : String
  preview_request : (
    String,
    String,
    Json,
    Json,
    Json,
    String,
    @checkpoint.WireLimits,
    InstalledFileEffectTargetChange,
  ) -> Result[String, Unit]
  create_preview : (
    Json,
    Json,
    InstalledFileEffectCreateIdentity,
    String,
    @checkpoint.WireLimits,
  ) -> Result[InstalledFileEffectCreatePreview, Unit]
  project : (
    @publication.EffectPreviewIdentity,
    Int32,
    Int32,
    @canonical.CanonicalValue,
    @publication.PublicationContract,
    String,
    String,
    InstalledFileEffectOperation,
    Bool,
  ) -> InstalledFileEffectProjection?
  outcome : (String, @canonical.CanonicalValue?, @checkpoint.WireLimits) -> String?
}
