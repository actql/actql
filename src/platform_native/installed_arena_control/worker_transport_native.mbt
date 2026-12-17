///|
// Both child records belong to this original domain until checked retirement.
priv struct InstalledArenaWorkerTransport {
  mut process : InstalledArenaProcess?
  mut live_channel : @bootstrap_worker.NativeBackedLiveChannel[
    InstalledArenaHost,
    InstalledArenaDomain,
  ]?
}

///|
fn new_installed_worker_transport() -> InstalledArenaWorkerTransport {
  { process: None, live_channel: None, }
}

///|
fn InstalledArenaWorkerTransport::has_process(
  self : InstalledArenaWorkerTransport,
) -> Bool {
  self.process is Some(_)
}

///|
fn InstalledArenaWorkerTransport::has_unclosed_process(
  self : InstalledArenaWorkerTransport,
) -> Bool {
  self.process is Some(process) && !process.closed
}

///|
fn InstalledArenaWorkerTransport::has_live_channel(
  self : InstalledArenaWorkerTransport,
) -> Bool {
  self.live_channel is Some(_)
}
