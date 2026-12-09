///|
/// Select the adopted private continuation domain. This carries no provider,
/// Store or Checkpoint authority.
pub(all) enum ClientLocalEffectReviewProfile {
  NativeMock
  PythonMock
}

///|
/// The installed Mock review uses the existing complete display policy.
pub fn client_local_effect_review_redaction_policy_cid() -> String {
  "sha256:" +
  @sha.hex(
    b"{\"redacted\":[],\"version\":\"actql-remote-review-redaction/0.1\"}",
  )
}
