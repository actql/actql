///|
// JavaScript uses its managed heap. There is no native extent mapping to
// acquire, transfer or close. MoonBit still owns the logical loan.
let native_domain_operations : (&NativeDomainOperations)? = None

///|
let native_read_operations : (&NativeReadOperations)? = None

///|
let native_root_control_operations : (&NativeRootControlOperations)? = None

///|
type CommandBackingPort

///|
let default_command_backing_port : CommandBackingPort? = None

///|
let native_backing_operations : (&NativeBackingOperations)? = None

///|
let native_region_operations : (&NativeRegionOperations)? = None

///|
priv type NativeBackedWorkerTransport[T, C]

///|
fn[T, C] new_backed_worker_transport() -> NativeBackedWorkerTransport[T, C]? {
  None
}

///|
fn[T, C] worker_transport_has_process_region(
  transport : NativeBackedWorkerTransport[T, C]?,
) -> Bool {
  transport is Some(_)
}

///|
fn[T, C] worker_transport_has_live_channel(
  transport : NativeBackedWorkerTransport[T, C]?,
) -> Bool {
  transport is Some(_)
}
