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
