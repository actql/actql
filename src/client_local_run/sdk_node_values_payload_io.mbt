///|
/// Loan the same encoder selected by the admitted payload. Its sink progress
/// accepts only one outstanding offer; the physical host still owns the write
/// acknowledgement and the live filesystem and Store observations.
pub fn LocalNodeValuesSDKPayload::encoder(
  self : LocalNodeValuesSDKPayload,
) -> LocalSDKPayloadEncoding {
  self.encoding
}
