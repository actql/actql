///|
#export_name("clientBindJournalFactGeneration")
pub fn client_bind_journal_fact_generation(
  connection : @publication_host.ClientJournalPhysicalConnection,
) -> @publication_host.ClientJournalFactGeneration {
  @publication_host.bind_client_journal_fact_generation(connection)
}

///|
#export_name("clientReadJournalFactStamp")
pub fn client_read_journal_fact_stamp(
  generation : @publication_host.ClientJournalFactGeneration,
  physical : @publication_host.ClientJournalPhysicalReadStamp,
) -> Result[@publication_host.ClientJournalOriginalDataStamp, Unit] {
  match generation.admit_read(physical) {
    Some(stamp) => Ok(stamp)
    None => Err(())
  }
}

///|
#export_name("clientBeginJournalFactWrite")
pub fn client_begin_journal_fact_write(
  generation : @publication_host.ClientJournalFactGeneration,
  physical : @publication_host.ClientJournalPhysicalReadStamp,
) -> Result[@publication_host.ClientJournalStampedWrite, Unit] {
  match generation.begin_write(physical) {
    Some(write) => Ok(write)
    None => Err(())
  }
}

///|
#export_name("clientAcknowledgeJournalFactWrite")
pub fn client_acknowledge_journal_fact_write(
  generation : @publication_host.ClientJournalFactGeneration,
  write : @publication_host.ClientJournalStampedWrite,
) -> Result[@publication_host.ClientJournalOriginalDataStamp, Unit] {
  match generation.finish_write(write, Commit, TransactionAcknowledged) {
    Some(stamp) => Ok(stamp)
    None => Err(())
  }
}

///|
#export_name("clientAcknowledgeJournalFactRollback")
pub fn client_acknowledge_journal_fact_rollback(
  generation : @publication_host.ClientJournalFactGeneration,
  write : @publication_host.ClientJournalStampedWrite,
) -> Unit {
  generation.finish_write(write, Rollback, TransactionAcknowledged) |> ignore
}

///|
#export_name("clientInvalidateJournalFacts")
pub fn client_invalidate_journal_facts(
  generation : @publication_host.ClientJournalFactGeneration,
) -> Unit {
  generation.invalidate()
}

///|
#export_name("clientJournalSameDataStamp")
pub fn client_journal_same_data_stamp(
  previous : @publication_host.ClientJournalOriginalDataStamp,
  current : @publication_host.ClientJournalOriginalDataStamp,
) -> Bool {
  @node_journal.same_stamp(previous, current)
}
