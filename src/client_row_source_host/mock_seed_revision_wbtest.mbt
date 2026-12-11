///|
test "a new Mock seed uses the digest of the exact file bytes" {
  let digest = "sha256:44136fa355b3678a1146ad16f7e8649e94fb4fc21fe77e8310c060f61caaff8a"
  assert_eq(
    select_mock_seed_revision(b"{}", None),
    Import({ digest, has_writes: false, }),
  )
  assert_eq(
    select_mock_seed_revision(b"{}", Some({ digest, has_writes: true, })),
    UseCurrent,
  )
}

///|
test "a byte change imports an unwritten Mock seed and refuses a written one" {
  let digest = "sha256:44136fa355b3678a1146ad16f7e8649e94fb4fc21fe77e8310c060f61caaff8a"
  let changed = b"{}\n"
  let first = select_mock_seed_revision(changed, None)
  assert_true(first is Import(revision) && revision.digest != digest)
  assert_eq(
    select_mock_seed_revision(changed, Some({ digest, has_writes: false, })),
    first,
  )
  assert_eq(
    select_mock_seed_revision(changed, Some({ digest, has_writes: true, })),
    ResetRequired,
  )
}

///|
test "Mock seed revision admits only the exact Store record spelling" {
  let digest = "sha256:44136fa355b3678a1146ad16f7e8649e94fb4fc21fe77e8310c060f61caaff8a"
  for has_writes in [false, true] {
    let record = { digest, has_writes, }
    let bytes = encode_mock_seed_revision(record).unwrap()
    assert_eq(bytes.length(), MOCK_SEED_REVISION_BYTES)
    assert_eq(decode_mock_seed_revision(bytes), Some(record))
  }
  assert_eq(decode_mock_seed_revision(@utf8.encode(digest)), None)
  assert_eq(decode_mock_seed_revision(@utf8.encode(digest + "2")), None)
  assert_eq(
    decode_mock_seed_revision(@utf8.encode(digest.to_upper() + "0")),
    None,
  )
}
