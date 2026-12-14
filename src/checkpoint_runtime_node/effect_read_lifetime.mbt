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
fn close_effect_read_gate(
  gate : @checkpoint.EffectReadGate[TargetReadHostValue],
  acknowledge_completion~ : Bool,
) -> Unit raise TargetReadHostFailure {
  match
    gate.release((original, attempted) => {
      try {
        let retry = attempted &&
          acknowledge_completion &&
          target_read_attempt(() => original.field("cleanup").callable())
        let operation = if retry { "cleanup" } else { "close" }
        let result = target_read_attempt(() => original.invoke(operation, []))
        Ok(
          !result.is_false() &&
          (
            !acknowledge_completion ||
            target_read_attempt(() => {
              !original.field("cleanupPending").callable() ||
              original.invoke("cleanupPending", []).is_false()
            })
          ),
        )
      } catch {
        issue => Err(issue)
      }
    }) {
    Ok(_) => ()
    Err(issue) => raise issue
  }
}
