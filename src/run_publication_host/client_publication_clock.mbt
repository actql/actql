///|
struct ClientPublicationClockSample {
  observed_at : String
}

///|
/// Remember a confirmed clock for the lifetime of its original owner.
/// Borrowed Stores share the live Journal's owner. A new Journal or standalone
/// Store observes the durable clock without inheriting another owner's memory.
struct ClientPublicationClockConfirmation {
  confirmed : Map[String, String]
}

///|
pub fn ClientPublicationClockConfirmation::new() -> Self {
  { confirmed: Map([]), }
}

///|
pub fn ClientPublicationClockConfirmation::confirm(
  self : Self,
  key : String,
  observed_at : String,
) -> Unit {
  if @publication.trusted_clock_not_before(self.confirmed.get(key), observed_at) {
    self.confirmed[key] = observed_at
  }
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
  confirmed_floor~ : String? = None,
) -> ClientPublicationClockObservation {
  let earlier = match prior {
    Some(body) =>
      Some(@utf8.decode(body) catch { _ => return ClockBodyMalformed })
    None => None
  }
  if confirmed_floor is Some(_) &&
    !(earlier is Some(at) &&
    @publication.trusted_clock_not_before(confirmed_floor, at)) {
    return ClockTimeRegressed
  }
  if @publication.trusted_clock_not_before(earlier, observed_at) {
    ClockPermitted(earlier)
  } else {
    ClockTimeRegressed
  }
}

///|
pub fn ClientPublicationClockConfirmation::permits_observation(
  self : Self,
  key : String,
  prior : Bytes?,
  observed_at : String,
) -> Bool {
  observe_client_publication_clock(
    prior,
    observed_at,
    confirmed_floor=self.confirmed.get(key),
  )
  is ClockPermitted(_)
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
  clock_owner~ : ClientPublicationClockConfirmation? = None,
) -> ClientPublicationClockChange {
  let confirmed_floor = clock_owner.bind(owner => owner.confirmed.get(key))
  match
    observe_client_publication_clock(
      prior.map(row => row.1),
      self.observed_at,
      confirmed_floor~,
    ) {
    ClockBodyMalformed => return MalformedClock
    ClockTimeRegressed => return ClockRegression
    ClockPermitted(Some(earlier)) if self.observed_at == earlier =>
      return RetainClock
    ClockPermitted(_) => ()
  }
  WriteClock({
    target: { namespace_name: "trusted_clock", key, },
    expected_revision: prior.map(record => record.0),
    body: @utf8.encode(self.observed_at),
  })
}
