///|
// Explicit caller selection only. It is not a fresh-state witness or an issue
// policy: the original Native Session proves eligibility and owns all cleanup.
priv struct LocalInitialSigningAdoptionOptions {
  initialize_signing : Bool
  ttl_ms : Double
  max_records : Int32
  max_snapshot_bytes : Int64
  initial_host_signing : (String, String, String)?
}
