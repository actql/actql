///|
/// Data borrowed from one admitted row. The Host measures first and funds
/// the bounded canonical output before asking for the request and digest.
pub(all) struct InstalledFileEffectProjection {
  measure : (Int32, Int32, Int32) -> (Int32, Int32, Int32)?
  materialize : (Int32, Int32, Int32) -> (
    String,
    String,
    String,
    String,
    String,
  )?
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
    Int32,
    Int32,
    Int32,
    Bool,
    Bool,
  ) -> Result[String, Unit]
  create_preview : (
    Json,
    Json,
    (String, String, String, String),
    String,
    Int32,
    Int32,
    Int32,
  ) -> Result[(Json, String), Unit]
  project : (
    @publication.EffectPreviewIdentity,
    Int32,
    Int32,
    @canonical.CanonicalValue,
    @publication.PublicationContract,
    String,
    String,
    String,
    Bool,
  ) -> InstalledFileEffectProjection?
  outcome : (String, @canonical.CanonicalValue?, Int32, Int32, Int32) -> String?
}
