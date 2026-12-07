///|
pub enum NativeLocalHttpEffectSend {
  ResponseRecorded(@connector_io.Receipt)
  TransportUnknown(@credential_resource.NativeCredentialResourceIssue)
  TransportDidNotSend(@credential_resource.NativeCredentialResourceIssue)
}

///|
pub enum NativeLocalHttpEffectIssue {
  DispatchRefused(NativeLocalInitialHostAttestationIssue)
  ResponseNotRecorded(NativeLocalInitialHostAttestationIssue)
  UnsentNotRecorded(
    @credential_resource.NativeCredentialResourceIssue,
    NativeLocalInitialHostAttestationIssue,
  )
  UnknownNotRecorded(
    @credential_resource.NativeCredentialResourceIssue,
    NativeLocalInitialHostAttestationIssue,
  )
}

///|
/// Use the caller's existing, original Preview dispatch fence. The physical
/// port must hold the current request and credential bound to that dispatch.
/// The caller lends the original Journal operation to record a response,
/// proven non-delivery, or uncertainty against the same dispatch. A retained
/// row can be observed without invoking the sender.
/// An interruption while awaiting the original exchange applies to that
/// dispatch only, so record it through the same possible-dispatch path.
pub async fn send_local_http_effect_once(
  acquire : () -> Result[
    NativeClientEffectRowDispatchAction,
    NativeLocalInitialHostAttestationIssue,
  ],
  request : @connector_io.Request,
  send : async (NativeClientEffectDispatchClaim, @connector_io.Request) -> Result[
    @connector_io.Receipt,
    @credential_resource.NativeCredentialResourceIssue,
  ] noraise,
  record_response : (
    NativeClientEffectDispatchClaim,
    @journal.NativeEffectSavedResponse,
    Int32,
  ) -> Result[Unit, NativeLocalInitialHostAttestationIssue],
  record_unsent~ : (
    NativeClientEffectDispatchClaim,
    @credential_resource.NativeCredentialResourceIssue,
  ) -> Result[Unit, NativeLocalInitialHostAttestationIssue],
  record_unknown : (NativeClientEffectDispatchClaim) -> Result[
    Unit,
    NativeLocalInitialHostAttestationIssue,
  ],
) -> Result[
  @effect.EffectSendClaim[
    NativeLocalHttpEffectSend,
    NativeClientEffectRowDispatchAction,
  ],
  NativeLocalHttpEffectIssue,
] {
  @effect.send_effect_once(
    () => {
      match acquire() {
        Ok(DispatchRecorded(ticket)) => Ok(@effect.Acquired(ticket))
        Ok(retained) => Ok(@effect.Retained(retained))
        Err(issue) => Err(DispatchRefused(issue))
      }
    },
    ticket => {
      // The sender reports failures as values. An interrupted await has no
      // receipt or byte-count proof, so preserve its possible dispatch.
      let observed = @async.handle_cancellation(() => send(ticket, request)) catch {
        _ => None
      }
      match observed {
        Some(Ok(receipt)) => Ok(receipt)
        // The native bearer-file port reports this cause before HTTP starts.
        Some(Err(Transport(@http.CredentialUnavailable) as issue)) =>
          Err(@effect.DefinitelyNotSent(issue))
        Some(Err(issue)) => Err(@effect.PossiblySent(issue))
        None => Err(@effect.PossiblySent(Transport(@http.Cancelled)))
      }
    },
    (ticket, receipt) => {
      record_response(
        ticket,
        {
          credential_use_cid: receipt.use_cid,
          status_code: receipt.response.status,
          body: receipt.response.body,
        },
        request.max_response_bytes,
      )
      .map(_ => ResponseRecorded(receipt))
      .map_err(issue => ResponseNotRecorded(issue))
    },
    (ticket, cause) => {
      record_unsent(ticket, cause)
      .map(_ => TransportDidNotSend(cause))
      .map_err(issue => UnsentNotRecorded(cause, issue))
    },
    (ticket, cause) => {
      record_unknown(ticket)
      .map(_ => TransportUnknown(cause))
      .map_err(issue => UnknownNotRecorded(cause, issue))
    },
  )
}
