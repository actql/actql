///|
#derive(Eq)
pub(all) struct CredentialHttpUseRecord {
  use_cid : String
  outcome : CredentialHttpOutcome
}

///|
pub(all) enum CredentialHttpReturnRefusal {
  ForeignUse
  OriginalNotConfirmed
  RecordNotConfirmed
  UnexpectedPhase
  ReturnDenied
  RedirectRefused
}

///|
priv enum CredentialHttpReturnPhase[Original] {
  AwaitingOriginal(Original, CredentialHttpUseRecord)
  Recording(Original, CredentialHttpUseRecord)
  CheckingReturn(Original)
  Closed
}

///|
pub struct CredentialHttpReturn[Original] {
  priv mut phase : CredentialHttpReturnPhase[Original]
  priv redirect : Bool
}

///|
pub fn[Original] credential_http_return(
  use_cid : String,
  verb : Method,
  original : Original,
  observed_use_cid~ : String,
  status~ : Int32,
) -> Result[CredentialHttpReturn[Original], CredentialHttpReturnRefusal] {
  guard observed_use_cid == use_cid else { return Err(ForeignUse) }
  let outcome = classify_credential_http_outcome(verb, Received(status))
  Ok({
    phase: AwaitingOriginal(original, { use_cid, outcome, }),
    redirect: credential_http_is_redirect(status),
  })
}

///|
/// Reserve one write against the original use. If the write's acknowledgement
/// is lost, only a read of that record can advance this response.
pub fn[Original] CredentialHttpReturn::record_original(
  self : Self[Original],
  custody_confirmed : Bool,
) -> Result[CredentialHttpUseRecord, CredentialHttpReturnRefusal] {
  guard self.phase is AwaitingOriginal(original, record) else {
    return Err(UnexpectedPhase)
  }
  if !custody_confirmed {
    self.phase = Closed
    return Err(OriginalNotConfirmed)
  }
  self.phase = Recording(original, record)
  Ok(record)
}

///|
/// Supply the acknowledged record or a read of the exact same original.
/// The caller checks disclosure against the returned use after this transition.
pub fn[Original] CredentialHttpReturn::check_return(
  self : Self[Original],
  recorded : CredentialHttpUseRecord?,
) -> Result[String, CredentialHttpReturnRefusal] {
  guard self.phase is Recording(original, expected) else {
    return Err(UnexpectedPhase)
  }
  guard recorded is Some(actual) && actual == expected else {
    return Err(RecordNotConfirmed)
  }
  self.phase = CheckingReturn(original)
  Ok(expected.use_cid)
}

///|
pub fn[Original] CredentialHttpReturn::finish(
  self : Self[Original],
  authorized : Bool,
) -> Result[Original, CredentialHttpReturnRefusal] {
  guard self.phase is CheckingReturn(original) else {
    return Err(UnexpectedPhase)
  }
  self.phase = Closed
  guard authorized else { return Err(ReturnDenied) }
  guard !self.redirect else { return Err(RedirectRefused) }
  Ok(original)
}
