///|
/// Read authorization ceases when the owner stops, independently of whether
/// its physical children have acknowledged retirement.
pub struct EffectReadLifetime {
  priv mut live : Bool
}

///|
pub fn EffectReadLifetime::open() -> Self {
  { live: true, }
}

///|
pub fn EffectReadLifetime::is_live(self : Self) -> Bool {
  self.live
}

///|
pub fn EffectReadLifetime::stop(self : Self) -> Unit {
  self.live = false
}

///|
priv enum EffectReadGateState[A] {
  Unopened
  Open(A)
  Closing(A)
  Released
}

///|
/// Retain the original across an incomplete or refused physical release.
pub struct EffectReadGate[A] {
  priv mut state : EffectReadGateState[A]
}

///|
pub fn[A] EffectReadGate::unopened() -> EffectReadGate[A] {
  { state: Unopened, }
}

///|
pub fn[A] EffectReadGate::hold(original : A) -> EffectReadGate[A] {
  { state: Open(original), }
}

///|
pub fn[A] EffectReadGate::install(
  self : EffectReadGate[A],
  original : A,
) -> Unit {
  self.state = Open(original)
}

///|
pub fn[A] EffectReadGate::original(self : EffectReadGate[A]) -> A? {
  match self.state {
    Open(original) | Closing(original) => Some(original)
    Unopened | Released => None
  }
}

///|
pub fn[A] EffectReadGate::open_original(self : EffectReadGate[A]) -> A? {
  match self.state {
    Open(original) => Some(original)
    Unopened | Closing(_) | Released => None
  }
}

///|
pub fn[A, E] EffectReadGate::release(
  self : EffectReadGate[A],
  physical : (A, Bool) -> Result[Bool, E],
) -> Result[Bool, E] {
  let (original, retry) = match self.state {
    Open(original) => (original, false)
    Closing(original) => (original, true)
    Unopened | Released => return Ok(true)
  }
  self.state = Closing(original)
  let outcome = physical(original, retry)
  if outcome is Ok(true) {
    self.state = Released
  }
  outcome
}
