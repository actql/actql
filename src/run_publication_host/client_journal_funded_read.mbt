///|
/// Copy a selected Journal row after funding its reached physical header.
/// Confirmed absence, query failure and funding refusal take no body loan.
/// The adapter owns the original read scope and checks that the body is the
/// exact header's row before copying, including an ordered next target.
pub fn[Store, Mark, E, Bound] read_client_journal_funded_row(
  port : ClientJournalPhysicalPort[Store, Mark, E],
  store : Store,
  target : ClientJournalPhysicalReadTarget,
  bound : Bound,
  fund : (
    Store,
    ClientJournalPhysicalReadTarget,
    ClientJournalPhysicalHeader,
    Bound,
  ) -> Result[Unit, E],
) -> Result[ClientJournalPhysicalRow?, E] {
  match (port.observe_header)(store, target) {
    Err(issue) => Err(issue)
    Ok(None) => Ok(None)
    Ok(Some(header)) => {
      if fund(store, target, header, bound) is Err(issue) {
        return Err(issue)
      }
      (port.read_exact_body)(store, target, header).map(row => Some(row))
    }
  }
}
