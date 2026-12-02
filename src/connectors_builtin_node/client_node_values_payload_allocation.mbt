///|
struct ClientNodeValuesPayloadAllocationWrite {
  original : ClientNodeValuesResultPayload
  write : @payload.PublicationPayloadAllocationWrite
}

///|
fn node_values_observed_payload_allocation(
  value : ClientNodeValuesResultPayload,
  revision : Int32,
  body : Bytes,
) -> Result[
  @payload.PublicationPayloadAllocationObservation,
  @payload.PublicationPayloadIssue,
] {
  @payload.admit_observed_publication_payload_allocation(
    value.request,
    @payload.publication_payload_request_store_authority(value.request),
    @payload.publication_payload_allocation_namespace(),
    @payload.publication_payload_material_identity(value.request),
    revision.to_int64(),
    body,
  )
}

///|
/// The Common allocation record selects the exact new name and ownership
/// CAS. An absent point comes from the existing same-Write Store loan.
#export_name("clientPrepareNodeValuesPayloadAllocation")
pub fn client_prepare_node_values_payload_allocation(
  value : ClientNodeValuesResultPayload,
  record_revision : Int32,
  record_body : Bytes,
  previous_revision : Int32,
  previous_body : Bytes?,
  identity_words : FixedArray[Double],
  stage : (String, String, String, Int32, Bytes) -> Bool,
) -> Result[
  ClientNodeValuesPayloadAllocationWrite,
  ClientNodeValuesResultPayloadIssue,
] {
  guard node_values_payload_row_current(value, record_revision, record_body) else {
    return Err(ForeignOriginal)
  }
  let write = match previous_body {
    None if previous_revision == -1 && identity_words.is_empty() =>
      @payload.prepare_publication_payload_allocation_intent_write(
        value.record,
        None,
      )
    Some(previous_body) if previous_revision >= 0 &&
      identity_words.length() == 4 => {
      guard node_local_journal_fixed_identity(identity_words, 0)
        is Some((device, inode)) else {
        return Err(ForeignOriginal)
      }
      let before = match
        node_values_observed_payload_allocation(
          value, previous_revision, previous_body,
        ) {
        Ok(before) => before
        Err(issue) => return Err(Record(issue))
      }
      @payload.prepare_publication_payload_allocation_ownership_write(
        value.record,
        before,
        { device, inode, },
      )
    }
    _ => return Err(ForeignOriginal)
  }
  let write = match write {
    Ok(write) => write
    Err(issue) => return Err(Record(issue))
  }
  let allocation = @payload.publication_payload_allocation_write_value(write)
  if !stage(
      @payload.publication_payload_allocation_namespace(),
      @payload.publication_payload_material_identity(value.request),
      @payload.publication_payload_allocation_name(allocation),
      previous_revision,
      @payload.publication_payload_allocation_write_body(write),
    ) {
    return Err(ForeignOriginal)
  }
  Ok({ original: value, write, })
}

///|
/// An allocation acknowledgment only describes the original physical row.
/// New file acquisition stays with the original Directory Owner.
#export_name("clientConfirmNodeValuesPayloadAllocation")
pub fn client_confirm_node_values_payload_allocation(
  plan : ClientNodeValuesPayloadAllocationWrite,
  revision : Int32,
  body : Bytes,
) -> Result[Unit, ClientNodeValuesResultPayloadIssue] {
  let observed = match
    node_values_observed_payload_allocation(plan.original, revision, body) {
    Ok(observed) => observed
    Err(issue) => return Err(Record(issue))
  }
  match
    @payload.confirm_observed_publication_payload_allocation_write(
      plan.write,
      observed,
    ) {
    Err(issue) => Err(Record(issue))
    Ok(_) => {
      let allocation = @payload.publication_payload_allocation_write_value(
        plan.write,
      )
      if @payload.publication_payload_allocation_ownership(allocation)
        is Some(_) {
        plan.original.allocation_owner = Some(
          (
            revision,
            @payload.publication_payload_allocation_write_body(plan.write),
          ),
        )
      }
      Ok(())
    }
  }
}
