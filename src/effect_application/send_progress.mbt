///|
pub(all) enum EffectSendClaim[Ticket, Retained] {
  Acquired(Ticket)
  Retained(Retained)
}

///|
/// The executor may prove a request never went out. Transport errors and
/// cancellation alone only establish that no response was received.
pub(all) enum EffectSendFailure[Cause] {
  DefinitelyNotSent(Cause)
  PossiblySent(Cause)
}

///|
/// The caller admits the original Preview and supplies its existing ledger.
/// Only its fresh durable claim permits one send. A reused or uncertain
/// claim goes to reconciliation with the original ledger facts.
pub async fn[Ticket, Retained, Response, Cause, Recorded, Issue] send_effect_once(
  acquire : () -> Result[EffectSendClaim[Ticket, Retained], Issue],
  send : async (Ticket) -> Result[Response, EffectSendFailure[Cause]] noraise,
  record_response : (Ticket, Response) -> Result[Recorded, Issue],
  record_unsent : (Ticket, Cause) -> Result[Recorded, Issue],
  record_unknown : (Ticket, Cause) -> Result[Recorded, Issue],
) -> Result[EffectSendClaim[Recorded, Retained], Issue] {
  send_effect_once_after_write(
    () => acquire(),
    send,
    (ticket, response) => record_response(ticket, response),
    (ticket, cause) => record_unsent(ticket, cause),
    (ticket, cause) => record_unknown(ticket, cause),
  )
}

///|
/// A suspending original Write returns its fresh dispatch only after durable
/// acknowledgement and release. Losing that acknowledgement does not grant a
/// send, even if a later read confirms the same row. Response and uncertainty
/// writes can also suspend and must finish before returning an observation.
pub async fn[Ticket, Retained, Response, Cause, Recorded, Issue] send_effect_once_after_write(
  acquire : async () -> Result[EffectSendClaim[Ticket, Retained], Issue] noraise,
  send : async (Ticket) -> Result[Response, EffectSendFailure[Cause]] noraise,
  record_response : async (Ticket, Response) -> Result[Recorded, Issue] noraise,
  record_unsent : async (Ticket, Cause) -> Result[Recorded, Issue] noraise,
  record_unknown : async (Ticket, Cause) -> Result[Recorded, Issue] noraise,
) -> Result[EffectSendClaim[Recorded, Retained], Issue] {
  match acquire() {
    Err(issue) => Err(issue)
    Ok(Retained(retained)) => Ok(Retained(retained))
    Ok(Acquired(ticket)) => {
      let recorded = match send(ticket) {
        Ok(response) => record_response(ticket, response)
        Err(DefinitelyNotSent(cause)) => record_unsent(ticket, cause)
        Err(PossiblySent(cause)) => record_unknown(ticket, cause)
      }
      recorded.map(value => Acquired(value))
    }
  }
}
