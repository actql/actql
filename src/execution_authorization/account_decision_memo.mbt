///|
/// A bounded set of pure decisions for one immutable admitted Account.
/// The caller retains responsibility for observing the original.
struct AccountDecisionMemo {
  account : AdmittedAccountConfiguration
  decisions : Array[(AccessTuple, AccountOutcome)]
  mut evaluations : Int32
}

///|
pub fn AccountDecisionMemo::new(account : AdmittedAccountConfiguration) -> Self {
  { account, decisions: [], evaluations: 0, }
}

///|
pub fn AccountDecisionMemo::belongs_to(
  self : Self,
  account : AdmittedAccountConfiguration,
) -> Bool {
  physical_equal(self.account, account)
}

///|
pub fn AccountDecisionMemo::evaluate(
  self : Self,
  tuple : AccessTuple,
) -> AccountOutcome {
  for decision in self.decisions {
    if decision.0 == tuple {
      return decision.1
    }
  }
  let outcome = evaluate_account(self.account, tuple)
  self.evaluations += 1
  if self.decisions.length() < 4 {
    self.decisions.push((tuple, outcome))
  }
  outcome
}

///|
pub fn AccountDecisionMemo::evaluation_count(self : Self) -> Int32 {
  self.evaluations
}
