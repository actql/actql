///|
// The caller has already authenticated this ciphertext and its reservation
// in the original Journal Write. Release the exact same reservation.
fn remove_expired_review_original(
  write : @sqlite.NativeStoreWrite,
  namespace_name : String,
  key : String,
  reservation : String,
  row : @sqlite.NativeJournalValue,
) -> Result[Unit, NativePublicationStoreIssue] {
  write
  .remove_exact(namespace_name, key, row.revision, row.body)
  .map_err(issue => Database(issue))
  .bind(_ => {
    match
      write.release_capacity_in_transaction(
        "publication_payload",
        reservation,
        row.body.length().to_int64(),
        1L,
      ) {
      Ok(true) => Ok(())
      Ok(false) => Err(StateCollision)
      Err(issue) => Err(Database(issue))
    }
  })
}

///|
fn expired_review_marker_mutation(
  artifact : @checkpoint.SealedCheckpoint,
) -> @run_host.ClientJournalPhysicalMutation {
  {
    target: {
      namespace_name: @checkpoint.EXPIRED_CHECKPOINT_REVIEW_NAMESPACE,
      key: artifact.checkpoint_cid,
    },
    expected_revision: None,
    body: @checkpoint.expired_checkpoint_review_marker(artifact),
  }
}
