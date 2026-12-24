///|
/// Remaining work for the provider's nested response shapes.
pub struct ContentBudget {
  priv remaining : Map[String, Int32]
}

///|
pub fn content_budget(limits : Map[String, Int32]) -> ContentBudget {
  { remaining: limits.copy(), }
}

///|
pub fn ContentBudget::fits(self : Self, name : String, amount : Int32) -> Bool {
  amount >= 0 && self.remaining.get(name) is Some(limit) && amount <= limit
}

///|
pub fn ContentBudget::take(self : Self, name : String, amount : Int32) -> Bool {
  guard amount >= 0 &&
    self.remaining.get(name) is Some(limit) &&
    amount <= limit else {
    return false
  }
  self.remaining[name] = limit - amount
  true
}
