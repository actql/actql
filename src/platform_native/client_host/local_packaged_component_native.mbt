///|
// The Native executable supplies its existing initial command original.
extern "C" fn native_runtime_command_original_available() -> Bool = "actql_native_command_platform_available"

///|
fn local_runtime_command_original_available(
  _owner : @bootstrap.CommandComponentOwner?,
) -> Bool {
  native_runtime_command_original_available()
}

///|
#borrow(runtime, sqlite)
extern "C" fn local_runtime_member_read_current(
  runtime : NativeLocalPackagedRuntime,
  sqlite : @filesystem.NativeObservedComponentMember,
) -> Bool = "actql_native_filesystem_component_runtime_read_current"

///|
#borrow(runtime, component)
extern "C" fn local_runtime_bind_command_member(
  runtime : NativeLocalPackagedRuntime,
  component : @filesystem.NativeObservedComponentMember,
) -> Bool = "actql_native_client_bind_component_runtime"
