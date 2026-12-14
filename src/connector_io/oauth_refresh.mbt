///|
pub(all) enum OAuthRefreshIssue[Issue] {
  CredentialOwner(Issue)
  InvalidClock
  Invalidated
  UnconfirmedRefresh
}

///|
priv struct OAuthRefreshFlight[Token, Issue] {
  ready : @cond_var.Cond
  mut result : Result[Token, OAuthRefreshIssue[Issue]]?
}

///|
/// One in-memory cache belongs to one installed credential owner. The
/// refresh secret and authority remain with that owner's physical port.
pub struct OAuthRefresh[Token, Issue] {
  priv mut generation : Int64
  priv mut cached : (Token, Double)?
  priv mut flight : OAuthRefreshFlight[Token, Issue]?
}

///|
pub fn[Token, Issue] OAuthRefresh::new() -> OAuthRefresh[Token, Issue] {
  { generation: 0L, cached: None, flight: None, }
}

///|
pub fn[Token : Eq, Issue] OAuthRefresh::invalidate(
  self : Self[Token, Issue],
  observed : Token?,
) -> Bool {
  if observed is Some(token) {
    guard self.cached is Some((original, _)) && token == original else {
      return false
    }
  }
  let had_material = self.cached is Some(_) || self.flight is Some(_)
  self.cached = None
  self.generation += 1L
  had_material
}

///|
fn[Issue] oauth_clock(
  clock : () -> Result[Double, Issue],
) -> Result[Double, OAuthRefreshIssue[Issue]] {
  match clock() {
    Ok(now) if now.is_finite() && now >= 0.0 => Ok(now)
    Ok(_) => Err(InvalidClock)
    Err(issue) => Err(CredentialOwner(issue))
  }
}

///|
/// Outstanding borrowers share the same original physical renewal. A
/// cancelled borrower cannot cancel the owner or replace the active flight.
pub async fn[Token, Issue] OAuthRefresh::resolve(
  self : Self[Token, Issue],
  reuse_ms : Double,
  clock : () -> Result[Double, Issue],
  renew : async () -> Result[Token, Issue] noraise,
) -> Result[Token, OAuthRefreshIssue[Issue]] noraise {
  let now = match oauth_clock(clock) {
    Ok(now) => now
    Err(issue) => return Err(issue)
  }
  if self.cached is Some((token, issued)) &&
    now >= issued &&
    now - issued < reuse_ms {
    return Ok(token)
  }
  self.cached = None
  if self.flight is Some(flight) {
    while flight.result is None {
      flight.ready.wait()
    }
    return flight.result.unwrap()
  }
  let generation = self.generation
  let flight = { ready: @cond_var.Cond(), result: None, }
  self.flight = Some(flight)
  let publish = result => {
    flight.result = Some(result)
    self.flight = None
    flight.ready.broadcast()
    result
  }
  @async.protect_from_cancel(async fn() noraise {
    let result = match renew() {
      Err(issue) => Err(CredentialOwner(issue))
      Ok(_) if self.generation != generation => Err(Invalidated)
      Ok(token) =>
        match oauth_clock(clock) {
          Ok(issued) =>
            if self.generation != generation {
              Err(Invalidated)
            } else {
              self.cached = Some((token, issued))
              Ok(token)
            }
          Err(issue) => Err(issue)
        }
    }
    publish(result)
  }) catch {
    _ => publish(Err(UnconfirmedRefresh))
  }
}
