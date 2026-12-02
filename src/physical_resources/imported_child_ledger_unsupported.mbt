///|
fn imported_child_port(
  _nonce : Int64,
) -> Result[
  (
    (Int64) -> Int32,
    (Int64) -> Int32,
    (Int64, Int32) -> Int64,
    (Int64, Int32) -> Int64,
    (Int64, LedgerUsage) -> Int32,
    (Int64) -> Int32,
  ),
  ImportedChildLedgerIssue,
] {
  Err(Unavailable)
}
