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
/// The Store record is the SHA-256 text followed by one write-state digit.
pub const MOCK_SEED_REVISION_BYTES : Int32 = 72

///|
fn valid_mock_seed_digest(digest : String) -> Bool {
  if digest.length() != 71 || !digest.has_prefix("sha256:") {
    return false
  }
  for index in 7..<71 {
    let unit = digest.code_unit_at(index).to_int()
    if !((unit >= 48 && unit <= 57) || (unit >= 97 && unit <= 102)) {
      return false
    }
  }
  true
}

///|
pub fn encode_mock_seed_revision(revision : MockSeedRevision) -> Bytes? {
  if !valid_mock_seed_digest(revision.digest) {
    return None
  }
  Some(
    @utf8.encode(
      revision.digest + (if revision.has_writes { "1" } else { "0" }),
    ),
  )
}

///|
pub fn decode_mock_seed_revision(body : Bytes) -> MockSeedRevision? {
  if body.length() != MOCK_SEED_REVISION_BYTES {
    return None
  }
  let has_writes = match body[71] {
    b'0' => false
    b'1' => true
    _ => return None
  }
  let digest = @utf8.decode(body[:71]) catch { _ => return None }
  if !valid_mock_seed_digest(digest) {
    return None
  }
  Some({ digest, has_writes, })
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
