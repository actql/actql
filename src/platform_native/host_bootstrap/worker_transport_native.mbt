///|
// The original domain owns FD transport until the same process is retired.
priv struct NativeBackedWorkerTransport[T, C] {
  mut process_region : NativeBackedProcessRegion[T, C]?
  mut live_channel : NativeBackedLiveChannel[T, C]?
  mut live_channel_attempted : Bool
}

///|
fn[T, C] new_backed_worker_transport() -> NativeBackedWorkerTransport[T, C]? {
  Some({
    process_region: None,
    live_channel: None,
    live_channel_attempted: false,
  })
}

///|
fn[T, C] worker_transport_has_process_region(
  transport : NativeBackedWorkerTransport[T, C]?,
) -> Bool {
  transport is Some(selected) && selected.process_region is Some(_)
}

///|
fn[T, C] worker_transport_has_live_channel(
  transport : NativeBackedWorkerTransport[T, C]?,
) -> Bool {
  transport is Some(selected) && selected.live_channel is Some(_)
}
