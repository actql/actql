///|
// A JS in-process domain cannot hold a native worker process or its FD channel.
type NativeBackedWorkerTransport[T, C] = NativeBackedExecutionView[T, C]?

///|
fn[T, C] new_backed_worker_transport() -> NativeBackedWorkerTransport[T, C] {
  None
}

///|
fn[T, C] worker_transport_has_process_region(
  _self : NativeBackedWorkerTransport[T, C],
) -> Bool {
  false
}

///|
fn[T, C] worker_transport_has_live_channel(
  _self : NativeBackedWorkerTransport[T, C],
) -> Bool {
  false
}
