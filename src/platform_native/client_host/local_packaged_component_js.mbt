///|
extern "js" fn component_owner_available_ffi(
  owner : @bootstrap.CommandComponentOwner,
) -> Bool =
  #|(owner) => owner.port.component_owner_status(owner.handle) === 1

///|
fn local_runtime_command_original_available(
  owner : @bootstrap.CommandComponentOwner?,
) -> Bool {
  owner is Some(original) && component_owner_available_ffi(original)
}

///|
extern "js" fn component_member_current_ffi(
  owner : @bootstrap.CommandComponentOwner,
  member : @filesystem.NativeObservedComponentMember,
) -> Bool =
  #|(owner, member) => owner.port.component_member_runtime_current(owner.handle, member) === 1

///|
fn local_runtime_member_read_current(
  runtime : NativeLocalPackagedRuntime,
  component : @filesystem.NativeObservedComponentMember,
) -> Bool {
  runtime.component_scope is Some((owner, identity)) &&
  owner.owns_runtime(identity) &&
  component_member_current_ffi(owner, component)
}

///|
extern "js" fn component_member_bind_ffi(
  owner : @bootstrap.CommandComponentOwner,
  member : @filesystem.NativeObservedComponentMember,
) -> Bool =
  #|(owner, member) => owner.port.component_member_bind(owner.handle, member) === 1

///|
fn local_runtime_bind_command_member(
  runtime : NativeLocalPackagedRuntime,
  component : @filesystem.NativeObservedComponentMember,
) -> Bool {
  runtime.component_scope is Some((owner, identity)) &&
  owner.owns_runtime(identity) &&
  component_member_bind_ffi(owner, component)
}
