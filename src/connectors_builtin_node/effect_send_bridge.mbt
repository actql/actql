///|
#external
pub type JsEffectSendPorts

///|
#external
pub type JsEffectSendValue

///|
extern "js" fn JsEffectSendPorts::acquire(
  self : Self,
  claimed : (JsEffectSendValue) -> Unit,
  retained : (JsEffectSendValue) -> Unit,
) -> Unit =
  #|(ports, claimed, retained) => {
  #|  const ownership = ports.acquire();
  #|  if (ownership.claimed) claimed(ownership);
  #|  else retained(ownership);
  #|}

///|
extern "js" fn JsEffectSendPorts::request(
  self : Self,
  ticket : JsEffectSendValue,
  fulfilled : (JsEffectSendValue) -> Unit,
  rejected : (@node_journal.HostError) -> Unit,
) -> @js_async.Promise[Unit] =
  #|(ports, ticket, fulfilled, rejected) =>
  #|  Promise.resolve().then(() => ports.request(ticket)).then(fulfilled, rejected)

///|
extern "js" fn JsEffectSendPorts::record(
  self : Self,
  ticket : JsEffectSendValue,
  response : JsEffectSendValue,
) -> JsEffectSendValue = "(ports, ticket, response) => ports.record(ticket, response)"

///|
extern "js" fn retained_effect_send(
  retained : JsEffectSendValue,
) -> JsEffectSendValue = "(ownership) => Object.freeze({claimed: false, ownership})"

///|
extern "js" fn rejected_effect_send(
  cause : @node_journal.HostError,
) -> JsEffectSendValue = "(cause) => Promise.reject(cause)"

///|
extern "js" fn missing_effect_observation() -> @node_journal.HostError =
  #|() => Object.assign(new Error('EffectPhysicalObservationMissing'), {code: 'EffectPhysicalObservationMissing'})

///|
#export_name("clientDriveEffectSend")
pub fn client_drive_effect_send(
  ports : JsEffectSendPorts,
) -> @js_async.Promise[JsEffectSendValue] {
  @js_async.Promise::from_async(() => {
    let outcome = @effect.send_effect_once(
      () => {
        @node_journal.attempt(() => {
          let original = Ref(None)
          ports.acquire(
            ticket => original.val = Some(@effect.Acquired(ticket)),
            retained => original.val = Some(@effect.Retained(retained)),
          )
          original.val.unwrap()
        })
      },
      ticket => {
        // The current JS transport supplies no proof that a rejected
        // exchange was never sent. Keep the original rejection as its cause.
        @node_journal.await_host(
          (fulfilled, rejected) => ports.request(ticket, fulfilled, rejected),
          cause => @effect.PossiblySent(cause),
          @effect.PossiblySent(missing_effect_observation()),
        ) catch {
          _ => Err(@effect.PossiblySent(missing_effect_observation()))
        }
      },
      (ticket, response) => {
        @node_journal.attempt(() => ports.record(ticket, response))
      },
      (_, cause) => Err(cause),
      // Keep the durable Dispatching fact; the Effect completion owner
      // retains the original cause and passes the row to reconciliation.
      (_, cause) => Err(cause),
    )
    match outcome {
      Ok(Acquired(recorded)) => recorded
      Ok(Retained(original)) => retained_effect_send(original)
      Err(cause) => rejected_effect_send(cause)
    }
  })
}
