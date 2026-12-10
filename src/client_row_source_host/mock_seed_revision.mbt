///|
/// The Store supplies this state for the selected Mock installation.
/// A revision records the exact seed bytes used by that installation.
#derive(Eq, Debug)
pub(all) struct MockSeedRevision {
  digest : String
  has_writes : Bool
}

///|
#derive(Eq, Debug)
pub(all) enum MockSeedSelection {
  UseCurrent
  Import(MockSeedRevision)
  ResetRequired
}

///|
/// Decide what to do with bytes from one bounded, read-only seed snapshot.
/// The caller admits the rows against the selected declaration before any
/// Import and records the decision under the original Store transaction.
pub fn select_mock_seed_revision(
  snapshot : Bytes,
  stored : MockSeedRevision?,
) -> MockSeedSelection {
  let digest = "sha256:" + @sha.hex(snapshot)
  match stored {
    Some(revision) if revision.digest == digest => UseCurrent
    Some(revision) if revision.has_writes => ResetRequired
    _ => Import({ digest, has_writes: false, })
  }
}
