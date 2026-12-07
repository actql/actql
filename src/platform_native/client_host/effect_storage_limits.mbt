///|
/// The original Native Ledger/receipt decoders and saved-response custody
/// bounds. These are immutable codec DATA, not capacity, current authority or
/// permission to interpret a missing response as a successful operation.
pub(all) struct NativeClientEffectStorageLimits {
  ledger : @checkpoint.WireLimits
  receipt : @checkpoint.WireLimits
  response_bytes : Int32
}

///|
let native_client_effect_storage_profile : NativeClientEffectStorageLimits = {
  ledger: @host.client_effect_ledger_wire_limits(),
  receipt: @host.client_effect_receipt_wire_limits(),
  response_bytes: @host.CLIENT_EFFECT_SAVED_RESPONSE_BYTES,
}

///|
/// Read the SAME Native codec selection before constructing an implementation
/// recipe. Neither this getter nor its bounds reserve another Run or backing.
pub fn native_client_effect_storage_limits() -> NativeClientEffectStorageLimits {
  native_client_effect_storage_profile
}
