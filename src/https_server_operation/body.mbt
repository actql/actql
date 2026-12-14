///|
pub struct BodyBudget {
  priv maximum : Int64
  priv mut received : Int64
}

///|
pub fn BodyBudget::new(maximum : Int64) -> BodyBudget {
  { maximum, received: 0L, }
}

///|
pub fn BodyBudget::received(self : BodyBudget) -> Int64 {
  self.received
}

///|
pub fn BodyBudget::accept(self : BodyBudget, bytes : Int64) -> Bool {
  if bytes < 0L || bytes > self.maximum - self.received {
    return false
  }
  self.received += bytes
  true
}

///|
/// The existing bounded reader profiles require the canonical spelling of an
/// announced length. Accumulate against the limit without rounding it.
fn declared_body_bytes(value : String, maximum : Int64) -> Int64? {
  if value.is_empty() || (value.length() > 1 && value[0] == '0') {
    return None
  }
  let mut length = 0L
  for unit in value {
    if unit < '0' || unit > '9' {
      return None
    }
    let digit = (unit.to_int() - 48).to_int64()
    if digit > maximum || length > (maximum - digit) / 10L {
      return None
    }
    length = length * 10L + digit
  }
  Some(length)
}

///|
pub fn declared_body_fits(value : String, maximum : Int64) -> Bool {
  declared_body_bytes(value, maximum) is Some(_)
}

///|
pub fn declared_body_matches(value : String, actual_bytes : Int64) -> Bool {
  declared_body_bytes(value, actual_bytes) == Some(actual_bytes)
}

///|
pub fn BodyBudget::exact(announced : String, expected : String) -> BodyBudget? {
  if announced == expected {
    declared_body_bytes(expected, 9223372036854775807L).map(BodyBudget::new)
  } else {
    None
  }
}

///|
pub fn BodyBudget::complete(self : BodyBudget) -> Bool {
  self.received == self.maximum
}

///|
/// A prepared Host read can probe one byte past the logical ceiling without
/// admitting it into the retained chunks.
pub fn BodyBudget::read_count(
  self : BodyBudget,
  available : Int64,
  quantum : Int64,
) -> Int64 {
  if available < 0L || quantum <= 0L {
    return -1L
  }
  let observed = if available == 0L { quantum } else { available }
  let remaining = self.maximum - self.received
  let bounded = if remaining >= quantum { quantum } else { remaining + 1L }
  Int64::min(bounded, observed)
}
