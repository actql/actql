///|
fn local_runtime_has_command_members() -> Bool {
  false
}

///|
fn native_runtime_command_original_available() -> Bool {
  false
}

///|
fn local_runtime_member_read_current(
  _runtime : NativeLocalPackagedRuntime,
  _sqlite : @filesystem.NativeObservedComponentMember,
) -> Bool {
  false
}

///|
fn local_runtime_bind_command_member(
  _runtime : NativeLocalPackagedRuntime,
  _component : @filesystem.NativeObservedComponentMember,
) -> Bool {
  false
}
