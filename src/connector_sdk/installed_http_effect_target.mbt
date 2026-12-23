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
/// Nonsecret originals selected by the Host's funded approved Read. The
/// connector checks and projects them without opening a credential or Store.
pub(all) struct InstalledHttpEffectSavedCreateInput {
  profile : @decode.Cursor
  site : @decode.Cursor
  publication : @decode.Cursor
  account : Bytes
  selected_target : String
  mapping : @decode.Cursor
  recovery : @decode.Cursor
  row_count : Int32
}

///|
pub(all) struct InstalledHttpEffectCreateConfirmation {
  resource : String
  request : @http.Request
  project : (@http.Response) -> String?
}

///|
pub(all) enum InstalledHttpEffectCreateReply {
  Terminal(String)
  Confirm(InstalledHttpEffectCreateConfirmation)
  Unresolved
}

///|
pub(all) struct InstalledHttpEffectSavedCreateRow {
  request_cid : String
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
pub(all) struct InstalledHttpEffectSavedCreate {
  revision : String
  resource : String
  authority : String
  connection : String
  origin : String
  credential_environment : String
  ca_path : String?
  recipe : InstalledHttpEffectSavedCreateRecipe
  restore_row : (Int32, @canonical.CanonicalValue, String) -> InstalledHttpEffectSavedCreateRow?
}

///|
pub type InstalledHttpEffectSavedCreateAdmitter = (
  InstalledHttpEffectSavedCreateInput,
) -> InstalledHttpEffectSavedCreate?
