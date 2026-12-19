///|
test "installed captured Content uses the existing storage policy identities" {
  let (availability, issuer) = local_captured_content_storage_policy(
    "sha256:" + "1".repeat(64),
    "sha256:" + "2".repeat(64),
    "sha256:" + "3".repeat(64),
    "2026-12-19T12:00:00.000Z",
  )
  assert_eq(
    availability, "sha256:b844755eb8c6b4f36781e6de8f8e21ee9bdffde36300d5f842573b03ce18df16",
  )
  assert_eq(
    issuer, "sha256:5211a991e17acc2b845efae87529d8486a5973c61c09c85ed318ede0986a8f48",
  )
}
