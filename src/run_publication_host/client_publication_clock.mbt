///|
struct ClientPublicationClockSample {
  observed_at : String
}

///|
pub(all) enum ClientPublicationClockChange {
  MalformedClock
  ClockRegression
  RetainClock
  WriteClock(ClientJournalPhysicalMutation)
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
) -> ClientPublicationClockChange {
  if prior is Some((_, body)) {
    let earlier = @utf8.decode(body) catch { _ => return MalformedClock }
    if !@publication.trusted_clock_not_before(Some(earlier), self.observed_at) {
      return ClockRegression
    }
    if self.observed_at == earlier {
      return RetainClock
    }
  }
  WriteClock({
    target: { namespace_name: "trusted_clock", key, },
    expected_revision: prior.map(record => record.0),
    body: @utf8.encode(self.observed_at),
  })
}
