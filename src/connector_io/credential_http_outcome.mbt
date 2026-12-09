///|
/// Facts supplied by the original physical exchange. Only the transport can
/// prove that the request stopped before sending.
pub(all) enum CredentialHttpEvidence {
  DefinitelyNotSent
  PossiblySent
  Received(Int32)
}

///|
/// The fact to record against the original credential use. Authority to
/// disclose a response is checked separately after recording.
#derive(Eq)
pub(all) enum CredentialHttpOutcome {
  Unsent
  Unknown(Int32?)
  Succeeded(Int32)
  Failed(Int32)
}

///|
pub fn credential_http_is_redirect(status : Int32) -> Bool {
  300 <= status && status < 400
}

///|
pub fn http_status_succeeded(status : Int32) -> Bool {
  200 <= status && status < 300
}

///|
pub fn classify_credential_http_outcome(
  verb : Method,
  evidence : CredentialHttpEvidence,
) -> CredentialHttpOutcome {
  match (verb, evidence) {
    (_, DefinitelyNotSent) => Unsent
    (_, PossiblySent) => Unknown(None)
    (_, Received(status)) if http_status_succeeded(status) => Succeeded(status)
    (Get, Received(status)) => Failed(status)
    (_, Received(status)) if credential_http_is_redirect(status) =>
      Unknown(Some(status))
    (_, Received(status)) => Failed(status)
  }
}
