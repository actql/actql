///|
/// Inspect the same retained Transfer as the Native receiver, without
/// granting use or changing its original journal.
#export_name("coordinatorTransferCustodyFacts")
pub fn coordinator_transfer_custody_facts(
  body : String,
  max_chunks : Int32,
  max_manifest_bytes : Int32,
  max_referenced_bytes : Int64,
) -> Result[FixedArray[String], @transfer.RemoteTransferIssue] {
  let durable = match
    @transfer.admit_durable_remote_transfer_record(
      @utf8.encode(body),
      max_chunks,
      max_manifest_bytes,
      max_referenced_bytes,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  @transfer.restore_durable_remote_transfer_record(durable).map(record => {
    [
      @transfer.durable_remote_transfer_record_request_identity(durable),
      (@transfer.direct_transfer_progress(record)
      is @transfer.DirectTransferCopying).to_string(),
      @transfer.record_is_destination_committed(record).to_string(),
      @transfer.request_chunk_cids(@transfer.record_request(record))
      .length()
      .to_string(),
    ]
  })
}
