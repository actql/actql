///|
#external
type NodeOwnerObservationControl

///|
extern "js" fn node_owner_observation_control(
  sources_valid : (FixedArray[String], FixedArray[String], FixedArray[String]) -> Bool,
  position_valid : (String) -> Bool,
  owner_key : (String) -> String,
  history_problem : (String) -> Bool,
  history : (String, String, Int32, Int32) -> String,
  disclose : (
    FixedArray[String],
    FixedArray[Int32],
    FixedArray[String],
    FixedArray[String],
  ) -> String,
  limits : (Double, Double, Double, Double) -> FixedArray[Int32],
  snapshot_problem : (FixedArray[String], () -> Double, Int32, () -> Double) -> String,
  fit : (Int32, Bool, Bool, (String) -> Double) -> Bool,
  cursor_expiry : (String, String, String, String, String, String) -> Double,
  observe : (ExplorerHostValue, OwnerObservationDrivePorts, Int32, Int32) -> @js_async.Promise[
    @node_journal.HostOperationOutcome,
  ],
) -> NodeOwnerObservationControl =
  #|(sourcesValid, positionValid, ownerKey, historyProblem, history, disclose, limits, snapshotProblem, fit, cursorExpiry, observe) =>
  #|  ({sourcesValid, positionValid, ownerKey, historyProblem, history, disclose, limits, snapshotProblem, fit, cursorExpiry, observe})

///|
#export_name("clientNodeOwnerObservationControl")
pub fn client_node_owner_observation_control() -> NodeOwnerObservationControl {
  node_owner_observation_control(
    @publication_host.client_owner_observation_sources_valid, @publication_host.client_owner_observation_position_valid,
    @publication_host.client_owner_observation_key, @publication_host.client_owner_observation_history_problem,
    @publication_host.client_owner_observation_history, @publication_host.client_owner_observation_disclose,
    @publication_host.client_owner_observation_limits, @publication_host.client_owner_observation_snapshot_problem,
    @publication_host.client_owner_observation_fit, @publication_host.client_owner_observation_cursor_expiry,
    drive_node_owner_observations,
  )
}
