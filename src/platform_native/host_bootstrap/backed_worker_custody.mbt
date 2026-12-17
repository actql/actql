///|
// A worker carrier remains held by the original domain across partial
// capture and uncertain cleanup. The carrier supplies its own identity.
priv struct BackedWorkerCustody {
  process : Ref[(() -> Ref[Unit])?]
  // None is unused, Some(None) is retired, and Some(Some(owner)) is held.
  channel : Ref[(() -> Ref[Unit])??]
}

///|
fn BackedWorkerCustody::empty() -> BackedWorkerCustody {
  { process: Ref(None), channel: Ref(None), }
}

///|
fn BackedWorkerCustody::has_process(self : BackedWorkerCustody) -> Bool {
  self.process.val is Some(_)
}

///|
fn BackedWorkerCustody::has_channel(self : BackedWorkerCustody) -> Bool {
  self.channel.val is Some(Some(_))
}
