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
