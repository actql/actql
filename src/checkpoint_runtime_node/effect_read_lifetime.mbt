///|
priv struct EffectReadLifetime {
  mut live : Bool
}

///|
fn EffectReadLifetime::open() -> Self {
  { live: true, }
}

///|
fn EffectReadLifetime::stop(self : Self) -> Unit {
  self.live = false
}

///|
priv struct EffectReadAdmission {
  mut original : TargetReadHostValue
  mut entered : Bool
}

///|
fn EffectReadAdmission::new(original : TargetReadHostValue) -> Self {
  { original, entered: false, }
}

///|
fn EffectReadAdmission::enter(
  self : Self,
  required~ : Bool,
) -> Unit raise TargetReadHostFailure {
  if !self.entered {
    if required || !self.original.nullish() {
      ignore(target_read_attempt(() => self.original.invoke("enter", [])))
    }
    self.entered = true
  }
}

///|
priv enum EffectReadGateState {
  Unopened
  Open(TargetReadHostValue)
  Closing(TargetReadHostValue)
  Released
}

///|
priv struct EffectReadGate {
  mut state : EffectReadGateState
}

///|
fn EffectReadGate::unopened() -> Self {
  { state: Unopened, }
}

///|
fn EffectReadGate::install(self : Self, gate : TargetReadHostValue) -> Unit {
  self.state = Open(gate)
}

///|
fn EffectReadGate::original(self : Self) -> TargetReadHostValue? {
  match self.state {
    Open(gate) | Closing(gate) => Some(gate)
    Unopened | Released => None
  }
}

///|
fn EffectReadGate::close(
  self : Self,
  acknowledge_completion~ : Bool,
) -> Unit raise TargetReadHostFailure {
  let (gate, attempted) = match self.state {
    Open(gate) => (gate, false)
    Closing(gate) => (gate, true)
    Unopened | Released => return
  }
  let retry = attempted &&
    acknowledge_completion &&
    target_read_attempt(() => gate.field("cleanup").callable())
  self.state = Closing(gate)
  let operation = if retry { "cleanup" } else { "close" }
  let result = target_read_attempt(() => gate.invoke(operation, []))
  if !result.is_false() &&
    (
      !acknowledge_completion ||
      target_read_attempt(() => {
        !gate.field("cleanupPending").callable() ||
        gate.invoke("cleanupPending", []).is_false()
      })
    ) {
    self.state = Released
  }
}
