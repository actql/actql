///|
pub(all) struct PreflightBudget {
  mut work : Int32
  mut text : Int32
}

///|
fn PreflightBudget::spend(self : Self, amount : Int32) -> Bool {
  guard amount <= self.work else { return false }
  self.work -= amount
  true
}

///|
fn PreflightBudget::charge_text(self : Self, text : String) -> Bool {
  guard @scalar.admit_utf8_length(text, self.text) is Ok(bytes) else {
    return false
  }
  self.text -= bytes
  true
}

///|
/// Charge an admitted contract tree from the caller's original starting depth.
/// The stack is consumed in reverse insertion order, including schema fields
/// supplied by the caller as separate roots.
pub fn PreflightBudget::charge_contracts(
  self : Self,
  pending : Array[(Contract, Int32)],
  max_depth : Int32,
) -> Bool {
  while pending.pop() is Some((contract, depth)) {
    if !self.spend(1) || depth > max_depth {
      return false
    }
    match contract.shape {
      Array(item, ..) => pending.push((item, depth + 1))
      Object(fields) => {
        let count = field_count(fields)
        if !self.spend(count) {
          return false
        }
        for index in 0..<count {
          let field = field_at(fields, index).unwrap()
          if !self.charge_text(field.name) {
            return false
          }
          pending.push((field.contract, depth + 1))
        }
      }
      ResourceRef(resource_kind~) =>
        if !self.charge_text(resource_kind) {
          return false
        }
      ContentRef(media_type=Some(media)) =>
        if !self.charge_text(media) {
          return false
        }
      _ => ()
    }
  }
  true
}
