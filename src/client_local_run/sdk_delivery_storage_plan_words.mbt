///|
/// Borrow the existing Common plan bytes synchronously across the Node
/// boundary. A rejected guard prevents every mutation. Returning true only
/// finishes the loan, while the caller owns the original Store transaction.
pub fn LocalSDKDeliveryStoragePlan::visit_physical_words(
  self : Self,
  guard_row : (String, String, Double, Double, Bytes) -> Bool,
  mutation : (String, String, Bool, Double, Double, Bytes) -> Bool,
) -> Bool {
  for exact in self.guards {
    let row = exact.row
    let words = @host.client_journal_physical_split_word64(
      row.revision.reinterpret_as_uint64(),
    )
    if !guard_row(
        exact.namespace_name,
        row.key,
        words.low.to_double(),
        words.high.to_double(),
        row.body,
      ) {
      return false
    }
  }
  for change in self.mutations {
    let words = @host.client_journal_physical_split_word64(
      change.expected_revision.unwrap_or(0L).reinterpret_as_uint64(),
    )
    if !mutation(
        change.target.namespace_name,
        change.target.key,
        change.expected_revision is Some(_),
        words.low.to_double(),
        words.high.to_double(),
        change.body,
      ) {
      return false
    }
  }
  true
}
