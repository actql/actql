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
  observation : JsEffectSendValue,
) -> JsEffectSendValue = "(ports, ticket, response, observation) => ports.record(ticket, response, observation)"

///|
extern "js" fn JsEffectSendValue::observation(self : Self) -> JsEffectSendValue = "(response) => response?.observation"

///|
extern "js" fn JsEffectSendValue::has_credential_use(self : Self) -> Bool = "(observation) => typeof observation?.useCid === 'string'"

///|
extern "js" fn JsEffectSendValue::has_status(self : Self) -> Bool = "(observation) => Number.isSafeInteger(observation.statusCode)"

///|
extern "js" fn JsEffectSendValue::has_response_bytes(self : Self) -> Bool = "(observation) => observation.body instanceof Uint8Array"

///|
extern "js" fn JsEffectSendValue::is_absent(self : Self) -> Bool = "(value) => value === undefined"

///|
extern "js" fn JsEffectSendValue::project(
  self : Self,
  stored : JsEffectSendValue,
) -> JsEffectSendValue = "(project, stored) => project(stored)"

///|
#export_name("clientProjectRecordedEffectResponse")
pub fn client_project_recorded_effect_response(
  physical : JsEffectSendValue,
  stored : JsEffectSendValue,
  project : JsEffectSendValue,
) -> JsEffectSendValue {
  @effect.project_recorded_effect_response(
    physical,
    stored,
    if project.is_absent() {
      None
    } else {
      Some(value => project.project(value))
    },
  )
}

///|
extern "js" fn missing_batch_response() -> JsEffectSendValue =
  #|() => { throw Object.assign(new Error('EffectPhysicalResponseMissingAfterStore'),
  #|  {code: 'EffectPhysicalResponseMissingAfterStore'}); }

///|
#export_name("clientRequireEffectBatchResponse")
pub fn client_require_effect_batch_response(
  value : JsEffectSendValue,
) -> JsEffectSendValue {
  if value.is_absent() {
    missing_batch_response()
  } else {
    value
  }
}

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
fn effect_send_observation(
  response : JsEffectSendValue,
) -> Result[JsEffectSendValue, @node_journal.HostError] {
  @node_journal.attempt(() => {
    let observation = response.observation()
    if observation.has_credential_use() &&
      observation.has_status() &&
      observation.has_response_bytes() {
      Some(observation)
    } else {
      None
    }
  }).bind(value => {
    match value {
      Some(observation) => Ok(observation)
      None => Err(missing_effect_observation())
    }
  })
}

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
        effect_send_observation(response).bind(observation => {
          @node_journal.attempt(() => {
            ports.record(ticket, response, observation)
          })
        })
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
