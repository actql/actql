///|
fn journal_run_decode_working(
  stage : @host.ClientRunJournalConstruction,
) -> (Int64, Int64, Int64)? {
  @publication_store.journal_run_decode_working(stage)
}
