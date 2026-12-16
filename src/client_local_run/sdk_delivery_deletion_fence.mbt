///|
pub(all) enum LocalSDKDeliveryDeletionWrite {
  BeginDeletion
  FinishDeletion
}

///|
/// Select the original published head in the cleanup owner's current Write.
/// Its exact bytes must still be present when the Write stages the fence.
/// Continuing a previously started cleanup uses the existing fence protocol.
pub fn[E] prepare_due_local_sdk_metadata_deletion(
  request : @publication.PublicationRequestContext,
  context_cid : String,
  retention : @publication.PublicationContract,
  observed_at : String,
  limits : @publication.CommittedPublicationLimits,
  read : (@host.ClientJournalPhysicalKey, Int32) -> Result[
    @host.ClientJournalPhysicalRow?,
    E,
  ],
  current : () -> Result[Unit, E],
) -> Result[
  LocalSDKDeliveryStoragePlan?,
  @host.LocalSDKDeliveryDeletionIssue[E],
] {
  let changed : @host.LocalSDKDeliveryDeletionIssue[E] = ChangedOriginal
  guard @host.local_sdk_delivery_deletion_fence_coordinates(
      request.namespace_id,
      request.authority_scope_cid,
      request.run_definition_cid,
    )
    is Ok(fence) else {
    return Err(changed)
  }
  let target : @host.ClientJournalPhysicalKey = {
    namespace_name: @publication.PUBLICATION_STORE_INDEX_NAMESPACE,
    key: fence.target().key,
  }
  current()
  .map_err(cause => @host.Store(cause))
  .bind(_ => {
    read(target, limits.wire_bytes).map_err(cause => @host.Store(cause))
  })
  .bind(original => {
    guard original is Some(row) &&
      row.key == target.key &&
      row.revision == 0L &&
      @publication.decode_committed_publication_head(
        row.body,
        limits,
        effect_audit=true,
      )
      is Ok(head) &&
      head.metadata_deletion_due(request, context_cid, retention, observed_at)
      is Ok(due) else {
      return Err(changed)
    }
    if !due {
      return current().map(_ => None).map_err(cause => @host.Store(cause))
    }
    prepare_local_sdk_delivery_deletion_write(
      request.namespace_id,
      request.authority_scope_cid,
      request.run_definition_cid,
      target.key,
      BeginDeletion,
      read,
      current,
    ).map(plan => {
      plan.map(plan => {
        guards: [{ namespace_name: target.namespace_name, row, }],
        mutations: plan.mutations,
      })
    })
  })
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
