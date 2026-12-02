///|
/// The counter groups admitted by the original fresh Journal initialization.
pub(all) enum ClientJournalGenesisCounters {
  Run
  SubmittedIntent
  SubmittedName
}

///|
/// Exact first-write records. The caller already holds the fresh Journal
/// Write and is responsible for the original absence checks and commit.
pub fn client_journal_genesis_counter_writes(
  group : ClientJournalGenesisCounters,
) -> Array[ClientJournalPhysicalMutation] {
  let seeds : Array[(String, String, Bytes)] = match group {
    Run =>
      [
        ("client_cancel_custody", "issued", b"0"),
        ("client_run_custody", "issued", b"0"),
      ]
    SubmittedIntent =>
      [
        ("client_submitted_intent_usage", "retained", b"0:0"),
        ("client_submitted_intent_custody", "issued", b"0"),
      ]
    SubmittedName =>
      [
        ("client_submission_name_custody", "issued", b"0"),
        ("client_submission_name_custody", "retained", b"0"),
      ]
  }
  seeds.map(seed => {
    let (namespace_name, key, body) = seed
    { target: { namespace_name, key, }, expected_revision: None, body, }
  })
}

///|
/// The shared first-write body and coordinates for the existing epoch Owner.
/// The original Journal's admitted writer chooses when this mutation commits.
pub fn client_journal_genesis_epoch_write(
  authentication_key : Bytes,
) -> Result[ClientJournalPhysicalMutation, ClientSubmissionEpochCustodyIssue] {
  encode_client_submission_epoch_custody(authentication_key, 0L).map(body => {
    target: { namespace_name: "client_submission_epoch", key: "authority", },
    expected_revision: None,
    body,
  })
}

///|
/// First writes for the existing Journal counters and epoch. Installation
/// originals and ownership are checked separately by their existing Owner.
pub fn client_journal_genesis_initial_writes(
  authentication_key : Bytes,
) -> Result[
  Array[ClientJournalPhysicalMutation],
  ClientSubmissionEpochCustodyIssue,
] {
  client_journal_genesis_epoch_write(authentication_key).map(epoch => {
    let writes = [epoch]
    let groups : Array[ClientJournalGenesisCounters] = [
      Run,
      SubmittedIntent,
      SubmittedName,
    ]
    for group in groups {
      for write in client_journal_genesis_counter_writes(group) {
        writes.push(write)
      }
    }
    writes
  })
}

///|
/// Select all Common rows for the same exclusive first installation. The
/// original physical Write applies both parts. Native's existing operation
/// custody can use the same Write between the genesis and installation rows.
pub fn prepare_client_local_journal_first_write(
  first : ClientLocalJournalFirstAdoption,
  authentication_key : Bytes,
) -> Result[
  (Array[ClientJournalPhysicalMutation], Array[ClientJournalPhysicalMutation]),
  ClientLocalOriginalCodecIssue,
] {
  let genesis = match
    client_journal_genesis_initial_writes(authentication_key) {
    Ok(rows) => rows
    Err(_) => return Err(Encoding)
  }
  let installation = first.settings.rows()
  installation.push({
    target: client_local_journal_adoption_point().key,
    expected_revision: None,
    body: first.row.row.body,
  })
  Ok((genesis, installation))
}
