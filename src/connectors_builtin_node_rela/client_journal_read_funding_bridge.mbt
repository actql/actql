///|
#export_name("clientBindNodeJournalReadFunding")
pub fn client_bind_node_journal_read_funding(
  decode : @publication_js.JsJournalReserveDecode,
  reserve_construction : (Double) -> Unit,
  reserve_nested : (Int32, Int32, Int32) -> Bool,
  reserve_body : (Double) -> Unit,
) -> @publication_js.JsJournalReadFunding {
  @publication_js.bind_journal_read_funding_js(
    decode, reserve_construction, reserve_nested, reserve_body,
  )
}
