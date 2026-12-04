///|
/// Detached DATA provided by the SDK capture boundary.
#external
type CapturedRunReply

///|
extern "js" fn observe_decoded_run(
  value : CapturedRunReply,
  base : (String, Double) -> @client.ObservedRun,
  controlled : (String, Double, Double, Bool, Bool) -> @client.ObservedRun,
) -> @client.ObservedRun =
  #|(value, base, controlled) => {
  #|  const {run_id, revision, control} = value;
  #|  return control === undefined ? base(run_id, revision) :
  #|    controlled(run_id, revision, control.revision, control.cancellation_requested,
  #|      control.physical_stop === 'confirmed');
  #|}

///|
extern "js" fn inspect_rejected_run(
  value : CapturedRunReply,
  missing : () -> @client.RunObservationReply,
  with_header : (String, String) -> @client.RunObservationReply,
) -> @client.RunObservationReply =
  #|(value, missing, withHeader) => {
  #|  if (value === null || typeof value !== 'object' || Array.isArray(value)) return missing();
  #|  const version = Object.getOwnPropertyDescriptor(value, 'version')?.value;
  #|  const status = Object.getOwnPropertyDescriptor(value, 'status')?.value;
  #|  return typeof version === 'string' && typeof status === 'string' ? withHeader(version, status) : missing();
  #|}

///|
#export_name("createRunObservation")
pub fn bind_run_observation(
  version : String,
  statuses : FixedArray[String],
) -> (CapturedRunReply, (CapturedRunReply) -> Bool, (String) -> Unit) -> Unit {
  let recent = @client.RunObservation::new()
  let protocol : @client.RunStateProtocol = { version, statuses, }
  (value, decode, rejected) => {
    let reply : @client.RunObservationReply = if decode(value) {
      Decoded(
        observe_decoded_run(
          value,
          (id, revision) => {
            id: RunId(id),
            revision: RunRevision(revision.to_int64()),
            control: None,
          },
          (id, revision, control_revision, cancellation_requested, stopped) => {
            id: RunId(id),
            revision: RunRevision(revision.to_int64()),
            control: Some({
              revision: ControlRevision(control_revision.to_int64()),
              cancellation_requested,
              physical_stop: if stopped {
                Confirmed
              } else {
                Unknown
              },
            }),
          },
        ),
      )
    } else {
      inspect_rejected_run(value, () => Rejected(None), (version, status) => {
        Rejected(Some({ version, status, }))
      })
    }
    match recent.admit(protocol, reply) {
      Ok(_) => ()
      Err(MalformedResponse) => rejected("malformed_response")
      Err(ContractMismatch) => rejected("contract_mismatch")
      Err(UnknownState) => rejected("unknown_state")
      Err(StaleObservation) => rejected("stale_observation")
    }
  }
}
