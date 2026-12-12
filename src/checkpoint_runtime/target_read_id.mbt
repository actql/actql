///|
/// The same ID is derived for the waiting row and its archived approval.
pub fn effect_target_read_checkpoint_id(
  run_id : String,
  index : Int32,
) -> String {
  run_id + "-target-" + index.to_string()
}

///|
/// Source reads use the reviewed scope and the original Run, independently of
/// the Target read's ordinal and the length of the Run ID.
pub fn effect_source_read_checkpoint_id(
  run_id : String,
  scope_cid : String,
) -> String? {
  guard valid_cid(scope_cid) else { return None }
  let limits = installed_checkpoint_wire_limits()
  canonical_of(
    Json::object({
      "read_scope_cid": Json::string(scope_cid),
      "run_id": Json::string(run_id),
    }),
    limits,
  )
  .bind(value => cid_of(value, limits))
  .map(cid => "source-" + cid[7:].to_owned())
}
