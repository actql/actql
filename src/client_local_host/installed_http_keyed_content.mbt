///|
/// Only an adopted keyed Source can supply this codec. The Host owns the
/// locator and both physical exchanges, including grants, quota and stop.
pub(all) struct InstalledHttpKeyedContent {
  resource : String
  operation : InstalledHttpSourceOperation
  duration_ms : Int32
  verify_reference : (String) -> Bool
  prepare : (@reader.KeyedFileContentKey, String) -> Result[
    InstalledHttpKeyedMetadata,
    InstalledHttpSourceCodecIssue,
  ]
}

///|
pub(all) struct InstalledHttpKeyedMetadata {
  request : @http.Request
  accept : (@http.Receipt) -> Result[
    InstalledHttpKeyedMedia,
    InstalledHttpSourceCodecIssue,
  ]
}

///|
pub(all) struct InstalledHttpKeyedMedia {
  request : @http.Request
  accept : async (
    @http.Receipt,
    (Int32) -> Result[Unit, String],
    () -> Bool,
    async () -> Bool noraise,
  ) -> Result[InstalledHttpKeyedVerified, InstalledHttpSourceCodecIssue] noraise
}

///|
pub(all) struct InstalledHttpKeyedVerified {
  name : String
  media_type : String
  digest : String
}
