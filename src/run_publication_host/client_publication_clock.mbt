///|
struct ClientPublicationClockSample {
  observed_at : String
}

///|
/// Remember a confirmed clock for the lifetime of its original Store owner.
/// A newly opened owner can still observe a clock for the first time.
struct ClientPublicationClockConfirmation {
  confirmed : Map[String, Unit]
}

///|
pub fn ClientPublicationClockConfirmation::new() -> Self {
  { confirmed: Map([]), }
}

///|
pub fn ClientPublicationClockConfirmation::requires_existing(
  self : Self,
  key : String,
) -> Bool {
  self.confirmed.contains(key)
}

///|
pub fn ClientPublicationClockConfirmation::confirm(
  self : Self,
  key : String,
) -> Unit {
  self.confirmed[key] = ()
}

///|
pub(all) enum ClientPublicationClockChange {
  MalformedClock
  ClockRegression
  RetainClock
  WriteClock(ClientJournalPhysicalMutation)
}

///|
priv enum ClientPublicationClockObservation {
  ClockBodyMalformed
  ClockTimeRegressed
  ClockPermitted(String?)
}

///|
fn observe_client_publication_clock(
  prior : Bytes?,
  observed_at : String,
) -> ClientPublicationClockObservation {
  let earlier = match prior {
    Some(body) =>
      Some(@utf8.decode(body) catch { _ => return ClockBodyMalformed })
    None => None
  }
  if @publication.trusted_clock_not_before(earlier, observed_at) {
    ClockPermitted(earlier)
  } else {
    ClockTimeRegressed
  }
}

///|
pub fn client_publication_clock_not_before(
  prior : Bytes?,
  observed_at : String,
) -> Bool {
  observe_client_publication_clock(prior, observed_at) is ClockPermitted(_)
}

///|
pub fn admit_client_publication_clock_sample(
  observed_at : String,
) -> ClientPublicationClockSample? {
  if @publication.trusted_clock_not_before(None, observed_at) {
    Some({ observed_at, })
  } else {
    None
  }
}

///|
pub fn ClientPublicationClockSample::change(
  self : Self,
  key : String,
  prior : (Int64, Bytes)?,
  require_existing~ : Bool = false,
) -> ClientPublicationClockChange {
  if require_existing && prior is None {
    return ClockRegression
  }
  if prior is Some((_, body)) {
    match observe_client_publication_clock(Some(body), self.observed_at) {
      ClockBodyMalformed => return MalformedClock
      ClockTimeRegressed => return ClockRegression
      ClockPermitted(Some(earlier)) if self.observed_at == earlier =>
        return RetainClock
      ClockPermitted(_) => ()
    }
  }
  WriteClock({
    target: { namespace_name: "trusted_clock", key, },
    expected_revision: prior.map(record => record.0),
    body: @utf8.encode(self.observed_at),
  })
}
