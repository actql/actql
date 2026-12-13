///|
#external
type NodeOwnerObservationControl

///|
extern "js" fn node_owner_observation_control(
  sources_valid : (FixedArray[String], FixedArray[String], FixedArray[String]) -> Bool,
  position_valid : (String) -> Bool,
  owner_key : (String) -> String,
  match_cursor : (FixedArray[String], String, Bool) -> Int32,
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
  acquisition_bytes : (Int32, Int32) -> Int32,
  slot_bytes : (Int32, Int32, Int32) -> Int32,
  fit : (Int32, Bool, Bool, (String) -> Double) -> Bool,
  snapshot_cid : (String) -> String,
  cursor_expiry : (String, String, String, String, String, String) -> Double,
) -> NodeOwnerObservationControl =
  #|(sourcesValid, positionValid, ownerKey, matchCursor, historyProblem, history, disclose, limits, snapshotProblem, acquisitionBytes, slotBytes, fit, snapshotCid, cursorExpiry) =>
  #|  ({sourcesValid, positionValid, ownerKey, matchCursor, historyProblem, history, disclose, limits, snapshotProblem, acquisitionBytes, slotBytes, fit, snapshotCid, cursorExpiry})

///|
#export_name("clientNodeOwnerObservationControl")
pub fn client_node_owner_observation_control() -> NodeOwnerObservationControl {
  node_owner_observation_control(
    @publication_host.client_owner_observation_sources_valid, @publication_host.client_owner_observation_position_valid,
    @publication_host.client_owner_observation_key, @publication_host.client_owner_observation_match_cursor,
    @publication_host.client_owner_observation_history_problem, @publication_host.client_owner_observation_history,
    @publication_host.client_owner_observation_disclose, @publication_host.client_owner_observation_limits,
    @publication_host.client_owner_observation_snapshot_problem, @publication_host.client_owner_observation_acquisition_bytes,
    @publication_host.client_owner_observation_slot_bytes, @publication_host.client_owner_observation_fit,
    @publication_host.client_owner_observation_snapshot_cid, @publication_host.client_owner_observation_cursor_expiry,
  )
}
