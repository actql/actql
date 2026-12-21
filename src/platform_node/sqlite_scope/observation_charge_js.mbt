///|
#export_name("clientDecideNodeJournalObservationCharge")
pub fn client_decide_node_journal_observation_charge(
  records : Int64,
  bytes : Int64,
  max_records : Int64,
  max_bytes : Int64,
  record_bytes : Int64,
  last_owner_fact : String?,
  owner_fact : String?,
) -> String {
  match
    @observation.decide_journal_observation_charge(
      records, bytes, max_records, max_bytes, record_bytes, last_owner_fact, owner_fact,
    ) {
    Ok(ObservationCharged) => "accepted"
    Ok(ObservationRepeated) => "repeated"
    Err(_) => "limited"
  }
}
