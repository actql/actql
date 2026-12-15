///|
let node_expired_checkpoint_reviews = "expired_checkpoint_review"

///|
/// Retire only the Review selected by the original Checkpoint exit. The marker
/// is part of the same plan, so the existing COMMIT confirmation observes it
/// together with the exit. A rejected plan rolls back the capacity return.
fn retire_expired_node_checkpoint_review(
  rows : @node_journal.WriteRows,
  checkpoint : @checkpoint.SealedCheckpoint,
  plan : @publication_host.ClientJournalPhysicalWritePlan,
  access : ClientNodeEffectJournalAccess,
) -> @publication_host.ClientJournalPhysicalWritePlan {
  let cid = checkpoint.checkpoint_cid
  let key = checkpoint_review_key(cid)
  let reservation_key = checkpoint_review_reservation(cid)
  let extent : @publication.PrivateEvidenceExtent = EvidenceLeaf
  let maximum = @publication.private_evidence_record_bytes(extent.limit()).unwrap()
  let read = client_bind_node_publication_read(
    rows.record_reader(),
    access.fund_body,
    None,
  )
  let review = match
    read.point(key.namespace_name, key.key, maximum.to_int64()) {
    Ok(Some(review)) => review
    // A Checkpoint that never published a Review must keep the ordinary denial.
    Ok(None) => return plan
    Err(_) => {
      @node_journal.abort_write(
        node_effect_journal_error("ClientEffectCheckpointEvidenceUnavailable"),
      )
      panic()
    }
  }
  guard review.revision == 0L &&
    observe_node_model_scope(node_content_write_as_read(rows), {
      namespace_name: model_evidence_quota,
      key: reservation_key,
    })
    is Some(reservation) &&
    reservation.bytes == review.body.length().to_int64() &&
    reservation.objects == 1L &&
    rows
    .record_writer()
    .remove_exact(key.namespace_name, key.key, {
      revision: review.revision,
      body: review.body,
    }) else {
    @node_journal.abort_write(
      node_effect_journal_error("ClientEffectCheckpointEvidenceUnavailable"),
    )
    panic()
  }
  release_node_content_reservation(rows, reservation_key, reservation.bytes)
  let marker : @publication_host.ClientJournalPhysicalMutation = {
    target: { namespace_name: node_expired_checkpoint_reviews, key: cid, },
    expected_revision: None,
    body: @utf8.encode("expired\n" + checkpoint.checkpoint.checkpoint_id),
  }
  {
    ..plan,
    mutations: FixedArray::from_array(
      Array::from_iter(plan.mutations.iter()) + [marker],
    ),
  }
}

///|
fn node_expired_checkpoint_review_id(
  read : ClientNodePublicationRead,
  cid : String,
) -> String? {
  guard read.point(node_expired_checkpoint_reviews, cid, 520L)
    is Ok(Some(marker)) &&
    marker.revision == 0L else {
    return None
  }
  let wire = @utf8.decode_lossy(marker.body)
  guard wire.has_prefix("expired\n") else { return None }
  let checkpoint_id = wire[8:].to_owned()
  guard checkpoint_id.length() > 0 &&
    !checkpoint_id.contains("\n") &&
    @utf8.encode("expired\n" + checkpoint_id) == marker.body else {
    return None
  }
  Some(checkpoint_id)
}

///|
fn node_checkpoint_review_was_expired(
  chosen : @publication_host.ClientCheckpointReviewOriginal,
  cid : String,
) -> Bool {
  let checkpoint = match chosen {
    EffectReview(ClosedEffect(closed))
    | TargetReadReview(ClosedEffect(closed))
    | SourceReadReview(ClosedEffect(closed)) => closed.checkpoint
    ClosedModelReview(closed) => closed.checkpoint
    _ => return false
  }
  checkpoint.artifact.checkpoint_cid == cid &&
  checkpoint.resolution_cid is None &&
  @checkpoint.checkpoint_expired_at(checkpoint.artifact, checkpoint.updated_at) ==
  Ok(true)
}
