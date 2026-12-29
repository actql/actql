///|
pub fn client_restart_acknowledged(
  acknowledgement : String?,
  actor_valid : Bool,
) -> Bool {
  acknowledgement == Some("possible_prior_execution_and_effects") && actor_valid
}
