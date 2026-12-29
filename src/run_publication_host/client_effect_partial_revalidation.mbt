///|
fn effect_is_partially_applied(
  heads : Array[@effect.EffectLedgerEntry],
) -> Bool {
  heads.any(@effect.EffectLedgerEntry::has_definite_receipt) &&
  heads.any(entry => entry.state is @effect.Prepared) &&
  heads.all(entry => {
    entry.has_definite_receipt() || entry.state is @effect.Prepared
  })
}
