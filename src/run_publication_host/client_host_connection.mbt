///|
/// The admitted connection must still own the requested namespace and Scope.
/// The physical Host checks connection liveness before projecting the owner.
pub fn client_host_connection_matches(
  principal : String,
  mode : String,
  scope : (String, String),
  actor : String,
  connection_mode : String,
  connection_owner : String,
  requested_scope : (String, String)?,
) -> Bool {
  actor == principal &&
  connection_mode == mode &&
  connection_owner == mode &&
  (requested_scope is None || requested_scope == Some(scope))
}
