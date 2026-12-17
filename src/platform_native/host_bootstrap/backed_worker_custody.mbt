///|
// Observe the actual carriers. Failed capture and pending cleanup both leave
// the original carrier active until its existing retirement succeeds.
priv struct BackedWorkerCustody {
  mut process_active : (() -> Bool)?
  mut channel : (() -> Bool)?
}

///|
fn BackedWorkerCustody::empty() -> BackedWorkerCustody {
  { process_active: None, channel: None, }
}

///|
fn BackedWorkerCustody::has_process(self : BackedWorkerCustody) -> Bool {
  self.process_active is Some(active) && active()
}

///|
fn BackedWorkerCustody::has_channel(self : BackedWorkerCustody) -> Bool {
  self.channel is Some(active) && active()
}

///|
fn BackedWorkerCustody::clear(self : BackedWorkerCustody) -> Unit {
  self.process_active = None
  self.channel = None
}
