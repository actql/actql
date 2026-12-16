///|
pub(all) enum LocalSDKDeliveryDeletionWrite {
  BeginDeletion
  FinishDeletion
}

///|
/// Project only the marker mutation inside the authenticated reclamation
/// owner's current transaction. The cold owner supplies its original cleanup
/// coordinates. The marker alone supplies neither cleanup permission nor a
/// durable acknowledgement of the other writes in that transaction.
pub fn[E] prepare_local_sdk_delivery_deletion_write(
  namespace_id : String,
  authority_scope_cid : String,
  run_definition_cid : String,
  original_key : String,
  step : LocalSDKDeliveryDeletionWrite,
  read : (@host.ClientJournalPhysicalKey, Int32) -> Result[
    @host.ClientJournalPhysicalRow?,
    E,
  ],
  current : () -> Result[Unit, E],
) -> Result[
  LocalSDKDeliveryStoragePlan?,
  @host.LocalSDKDeliveryDeletionIssue[E],
] {
  guard @host.local_sdk_delivery_deletion_fence_coordinates(
      namespace_id, authority_scope_cid, run_definition_cid,
    )
    is Ok(fence) &&
    fence.target().key == original_key else {
    return Err(@host.ChangedOriginal)
  }
  let selected = match fence.observe(read, current) {
    Ok(original) => original
    Err(issue) => return Err(issue)
  }
  match (step, selected) {
    (BeginDeletion, @host.Absent) =>
      Ok(
        Some({
          guards: [],
          mutations: [
            {
              target: fence.target(),
              expected_revision: None,
              body: fence.body(false),
            },
          ],
        }),
      )
    (FinishDeletion, @host.Started) =>
      Ok(
        Some({
          guards: [
            {
              namespace_name: fence.target().namespace_name,
              row: {
                key: fence.target().key,
                revision: 0L,
                body: fence.body(false),
              },
            },
          ],
          mutations: [
            {
              target: fence.target(),
              expected_revision: Some(0L),
              body: fence.body(true),
            },
          ],
        }),
      )
    (FinishDeletion, @host.Absent) => Err(@host.ChangedOriginal)
    (BeginDeletion, @host.Started) | (_, @host.Retired) => Ok(None)
  }
}
