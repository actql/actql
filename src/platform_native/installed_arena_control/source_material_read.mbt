///|
/// Take the adopted Site's one preparation token on the fixed Read's original
/// Ledger. The common material constructor grows this zero-byte entrance
/// against that Read's existing limits before constructing any provider data.
pub fn[I] InstalledArenaPinnedLocalRead::begin_site_material(
  self : Self,
  input : I,
) -> Result[
  @resources.PreparationCapacity[I, Unit],
  @resources.PreparationCapacityIssue,
] {
  guard self.ready &&
    self.read is Some(read) &&
    read.site_material_available &&
    read.ledger is Some(ledger) else {
    return Err(ForeignOriginal)
  }
  read.site_material_available = false
  @resources.reserve_preparation_capacity(
    ledger,
    input,
    0L,
    0L,
    max_borrowers=2147483647,
  )
}
