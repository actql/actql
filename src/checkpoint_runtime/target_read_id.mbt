///|
/// The same ID is derived for the waiting row and its archived approval.
pub fn effect_target_read_checkpoint_id(
  run_id : String,
  index : Int32,
) -> String {
  run_id + "-target-" + index.to_string()
}
