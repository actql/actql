///|
// JS has no native spawned worker or retained worker FD channel.
priv enum InstalledArenaWorkerTransport {
  NoNativeWorkerTransport
}

///|
fn new_installed_worker_transport() -> InstalledArenaWorkerTransport {
  NoNativeWorkerTransport
}

///|
fn InstalledArenaWorkerTransport::has_process(
  _self : InstalledArenaWorkerTransport,
) -> Bool {
  false
}

///|
fn InstalledArenaWorkerTransport::has_unclosed_process(
  _self : InstalledArenaWorkerTransport,
) -> Bool {
  false
}

///|
fn InstalledArenaWorkerTransport::has_live_channel(
  _self : InstalledArenaWorkerTransport,
) -> Bool {
  false
}
