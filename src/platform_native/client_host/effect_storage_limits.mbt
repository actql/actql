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
  receipt: { max_wire_bytes: 65536, max_nodes: 4096, max_depth: 64, },
  response_bytes: 1048576,
}

///|
/// Read the SAME Native codec selection before constructing an implementation
/// recipe. Neither this getter nor its bounds reserve another Run or backing.
pub fn native_client_effect_storage_limits() -> NativeClientEffectStorageLimits {
  native_client_effect_storage_profile
}

///|
/// The same row control frame decodes Ledger entries and outcome receipts.
/// Saved HTTP response bytes are a separate, opaque input to the projector.
fn NativeClientEffectStorageLimits::control_wire_limits(
  self : Self,
) -> @checkpoint.WireLimits {
  {
    max_wire_bytes: Int32::max(
      self.ledger.max_wire_bytes,
      self.receipt.max_wire_bytes,
    ),
    max_nodes: Int32::max(self.ledger.max_nodes, self.receipt.max_nodes),
    max_depth: Int32::max(self.ledger.max_depth, self.receipt.max_depth),
  }
}
