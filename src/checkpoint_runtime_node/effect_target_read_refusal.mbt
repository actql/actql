///|
/// Transfer evidence of the same refusal to its cleanup owner. Both handles
/// are physical Node errors; their association is owned by the caller.
#export_name("effectTargetReadRetainRefusal")
pub fn effect_target_read_retain_refusal(
  original_refused : Bool,
  remember : () -> Unit,
) -> Unit {
  if original_refused {
    remember()
  }
}

///|
/// The original Target Read refusal takes precedence over the gate's action.
#export_name("effectTargetReadRequireDispatch")
pub fn effect_target_read_require_dispatch(
  original_refused : Bool,
  action : () -> String,
  raise_original : () -> Unit,
  raise_denied : () -> Unit,
) -> Unit {
  if original_refused {
    raise_original()
  } else if action() != "dispatch" {
    raise_denied()
  }
}
