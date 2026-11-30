///|
/// Coordinate selected from the admitted Publication Request. Both the
/// deletion writer and delivery reader use the same physical key and body.
struct LocalSDKDeliveryDeletionFence {
  target : @host.ClientJournalPhysicalKey
  run_cid : String
}

///|
pub(all) enum LocalSDKDeliveryDeletionObservation {
  Absent
  Started
  Retired
} derive(Eq, Debug)

///|
pub(all) enum LocalSDKDeliveryDeletionIssue[E] {
  Store(E)
  ChangedOriginal
}

///|
pub(all) enum LocalSDKDeliveryDeletionWrite {
  BeginDeletion
  FinishDeletion
}

///|
priv enum LocalSDKDeliveryDeletionOriginal {
  MissingMarker(Bytes)
  StartingMarker(Bytes)
  RetiredMarker
}

///|
/// Select the existing metadata marker key for this exact scoped Run. The
/// key is independent of Publication Attempt and remains usable after index
/// retirement; selection supplies no current authority.
pub fn local_sdk_delivery_deletion_fence(
  request : @publication.PublicationContract,
) -> Result[
  LocalSDKDeliveryDeletionFence,
  @publication.PublicationPublisherIssue,
] {
  let context = match
    @publication.project_publication_request_context(request) {
    Ok(context) => context
    Err(issue) => return Err(issue)
  }
  local_sdk_delivery_deletion_fence_coordinates(
    context.namespace_id,
    context.authority_scope_cid,
    context.run_definition_cid,
  )
}

///|
/// Select the same marker before observing Publication Request, index or
/// receipts. The selected publication namespace belongs to the caller's
/// current authorized Result operation and installed Store route. It need not
/// equal the Run Definition's scope ID. The same inspected Submission/Run
/// authenticates the operation's authority scope and Run Definition CID.
pub fn local_sdk_delivery_deletion_fence_for_saved(
  snapshot : @host.ClientSavedSubmissionSnapshot,
  publication_namespace_id : String,
  authority_scope_cid : String,
  run_definition_cid : String,
) -> Result[
  LocalSDKDeliveryDeletionFence,
  @publication.PublicationPublisherIssue,
] {
  guard @host.client_saved_submission_run_identity(snapshot)
    is Some((request, definition)) &&
    @host.client_request_authority_scope_cid(request) == authority_scope_cid &&
    @publication.publication_contract_identity(definition) == run_definition_cid else {
    return Err(@publication.PublicationPublisherIssue::ReferenceMismatch)
  }
  local_sdk_delivery_deletion_fence_coordinates(
    publication_namespace_id, authority_scope_cid, run_definition_cid,
  )
}

///|
/// Select the same deletion marker from the exact authenticated Request and
/// internally admitted Run. The Submission need not be publicly Ready yet.
pub fn local_sdk_delivery_deletion_fence_for_request_cancellation(
  selected : @host.ClientRequestCancellationRun,
  publication_namespace_id : String,
) -> Result[
  LocalSDKDeliveryDeletionFence,
  @publication.PublicationPublisherIssue,
] {
  let (request, definition, _) = @host.client_request_cancellation_run_publication_originals(
    selected,
  )
  local_sdk_delivery_deletion_fence_coordinates(
    publication_namespace_id,
    @host.client_request_authority_scope_cid(request),
    @publication.publication_contract_identity(definition),
  )
}

///|
fn local_sdk_delivery_deletion_fence_coordinates(
  namespace_id : String,
  authority_scope_cid : String,
  run_cid : String,
) -> Result[
  LocalSDKDeliveryDeletionFence,
  @publication.PublicationPublisherIssue,
] {
  let key = match
    @publication.publication_index_scope_storage_key(
      namespace_id, authority_scope_cid, run_cid, 65536, 4096, 64,
    ) {
    Ok(key) => key
    Err(_) =>
      return Err(@publication.PublicationPublisherIssue::ReferenceMismatch)
  }
  Ok({ target: { namespace_name: "metadata_deletion_fences", key, }, run_cid, })
}

///|
pub fn LocalSDKDeliveryDeletionFence::target(
  self : Self,
) -> @host.ClientJournalPhysicalKey {
  self.target
}

///|
/// Canonical storage bytes for the already existing key, Run CID and retired
/// fact. Both identities are admitted ASCII; the entire body is bounded.
pub fn LocalSDKDeliveryDeletionFence::body(
  self : Self,
  retired : Bool,
) -> Bytes {
  @utf8.encode(
    "{\"metadata_key\":\"" +
    self.target.key +
    "\",\"retired\":" +
    (if retired { "1" } else { "0" }) +
    ",\"run_cid\":\"" +
    self.run_cid +
    "\"}",
  )
}

///|
/// Called inside the original Store Read that selects the delivery metadata,
/// after current Result read authorization. Failure, authenticated absence,
/// and an exact deletion declaration have separate outcomes. Both admitted
/// marker states stop delivery before any saved receipt or payload is exposed.
pub fn[E] LocalSDKDeliveryDeletionFence::observe(
  self : Self,
  read : (@host.ClientJournalPhysicalKey, Int) -> Result[
    @host.ClientJournalPhysicalRow?,
    E,
  ],
  current : () -> Result[Unit, E],
) -> Result[
  LocalSDKDeliveryDeletionObservation,
  LocalSDKDeliveryDeletionIssue[E],
] {
  self
  .observe_original(read, current)
  .map(original => {
    match original {
      MissingMarker(_) => Absent
      StartingMarker(_) => Started
      RetiredMarker => Retired
    }
  })
}

///|
fn[E] LocalSDKDeliveryDeletionFence::observe_original(
  self : Self,
  read : (@host.ClientJournalPhysicalKey, Int) -> Result[
    @host.ClientJournalPhysicalRow?,
    E,
  ],
  current : () -> Result[Unit, E],
) -> Result[LocalSDKDeliveryDeletionOriginal, LocalSDKDeliveryDeletionIssue[E]] {
  match current() {
    Err(issue) => return Err(Store(issue))
    Ok(_) => ()
  }
  let starting = self.body(false)
  let observed = match read(self.target, starting.length()) {
    Err(issue) => return Err(Store(issue))
    Ok(None) => MissingMarker(starting)
    Ok(Some(row)) => {
      if row.key != self.target.key {
        return Err(ChangedOriginal)
      }
      if row.revision == 0L && row.body == starting {
        StartingMarker(starting)
      } else if row.revision == 1L && row.body == self.body(true) {
        RetiredMarker
      } else {
        return Err(ChangedOriginal)
      }
    }
  }
  current().map(_ => observed).map_err(issue => Store(issue))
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
  read : (@host.ClientJournalPhysicalKey, Int) -> Result[
    @host.ClientJournalPhysicalRow?,
    E,
  ],
  current : () -> Result[Unit, E],
) -> Result[LocalSDKDeliveryStoragePlan?, LocalSDKDeliveryDeletionIssue[E]] {
  guard local_sdk_delivery_deletion_fence_coordinates(
      namespace_id, authority_scope_cid, run_definition_cid,
    )
    is Ok(fence) &&
    fence.target.key == original_key else {
    return Err(ChangedOriginal)
  }
  let selected = match fence.observe_original(read, current) {
    Ok(original) => original
    Err(issue) => return Err(issue)
  }
  match (step, selected) {
    (BeginDeletion, MissingMarker(starting)) =>
      Ok(
        Some({
          guards: [],
          mutations: [
            { target: fence.target, expected_revision: None, body: starting, },
          ],
        }),
      )
    (FinishDeletion, StartingMarker(starting)) =>
      Ok(
        Some({
          guards: [
            {
              namespace_name: fence.target.namespace_name,
              row: { key: fence.target.key, revision: 0L, body: starting, },
            },
          ],
          mutations: [
            {
              target: fence.target,
              expected_revision: Some(0L),
              body: fence.body(true),
            },
          ],
        }),
      )
    (FinishDeletion, MissingMarker(_)) => Err(ChangedOriginal)
    (BeginDeletion, StartingMarker(_)) | (_, RetiredMarker) => Ok(None)
  }
}
