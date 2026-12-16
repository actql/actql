///|
fn NativeLookupRead::start_legacy_lookup(
  _self : NativeLookupRead,
  _record_generation : (Int64) -> Unit,
) -> Result[NativeLookupReadAcquisition, NativeSqliteIssue] {
  Err(UnsupportedTarget)
}

///|
fn NativeLookupRead::legacy_lookup_current(
  _self : NativeLookupRead,
  _generation : Int64,
) -> Bool {
  false
}

///|
fn NativeLookupRead::legacy_lookup_stopped_current(
  _self : NativeLookupRead,
  _generation : Int64,
) -> Bool {
  false
}

///|
fn NativeLookupRead::stop_legacy_lookup(
  _self : NativeLookupRead,
  _generation : Int64,
) -> Result[Unit, NativeSqliteIssue] {
  Err(UnsupportedTarget)
}
