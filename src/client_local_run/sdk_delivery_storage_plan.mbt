///|
/// Data projected by an original delivery preparation. The caller's existing
/// Store transaction still confirms guards, applies writes in order, and
/// observes the actual COMMIT. An indexed view retains its original bytes.
struct LocalSDKDeliveryStoragePlan {
  guards : Array[@host.ClientJournalPhysicalExactRow]
  mutations : Array[@host.ClientJournalPhysicalMutation]
}

///|
pub fn LocalSDKDeliveryStoragePlan::counts(self : Self) -> (Int32, Int32) {
  (self.guards.length(), self.mutations.length())
}

///|
pub fn LocalSDKDeliveryStoragePlan::guard_at(
  self : Self,
  ordinal : Int32,
) -> @host.ClientJournalPhysicalExactRow? {
  self.guards.get(ordinal)
}

///|
pub fn LocalSDKDeliveryStoragePlan::mutation_at(
  self : Self,
  ordinal : Int32,
) -> @host.ClientJournalPhysicalMutation? {
  self.mutations.get(ordinal)
}
