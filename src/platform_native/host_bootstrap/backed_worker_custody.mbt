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

///|
fn BackedWorkerCustody::channel_attempted(self : BackedWorkerCustody) -> Bool {
  self.channel.val is Some(_)
}

///|
fn BackedWorkerCustody::retain_channel(
  self : BackedWorkerCustody,
  original : () -> Ref[Unit],
) -> Unit {
  self.channel.val = Some(Some(original))
}

///|
fn BackedWorkerCustody::owns_channel(
  self : BackedWorkerCustody,
  identity : Ref[Unit],
) -> Bool {
  self.channel.val is Some(Some(original)) &&
  physical_equal(original(), identity)
}

///|
// Call only after the selected channel's physical ACK and logical retirement.
fn BackedWorkerCustody::return_channel(
  self : BackedWorkerCustody,
  identity : Ref[Unit],
) -> Result[Unit, NativeBackedExecutionIssue] {
  if !self.owns_channel(identity) {
    return Err(Bootstrap(ForeignOriginal))
  }
  self.channel.val = Some(None)
  Ok(())
}

///|
fn BackedWorkerCustody::retain_process(
  self : BackedWorkerCustody,
  original : () -> Ref[Unit],
) -> Unit {
  self.process.val = Some(original)
}

///|
fn BackedWorkerCustody::owns_process(
  self : BackedWorkerCustody,
  identity : Ref[Unit],
) -> Bool {
  self.process.val is Some(original) && physical_equal(original(), identity)
}

///|
// An unstarted process still owns its preparation until cleanup returns.
fn BackedWorkerCustody::return_process(
  self : BackedWorkerCustody,
  identity : Ref[Unit],
) -> Result[Unit, NativeBackedExecutionIssue] {
  if !self.owns_process(identity) {
    return Err(Bootstrap(ForeignOriginal))
  }
  self.process.val = None
  Ok(())
}
