///|
pub struct FormHttpUses[Grant] {
  mut remaining : Int32
  mut available : Int32
  mut grant : Grant?
}

///|
pub fn[Grant] FormHttpUses::new(remaining : Int32) -> FormHttpUses[Grant] {
  { remaining, available: 0, grant: None, }
}

///|
pub(all) enum FormHttpUseIssue[Issue] {
  Exhausted
  IssueGrant(Issue)
}

///|
/// Only the existing Form issuer supplies the grant. Keep that exact grant
/// within the current read, spending one occurrence per issued request.
pub async fn[Grant, Issue] FormHttpUses::take(
  self : Self[Grant],
  max_grant_uses : Int32,
  issue : async (Int32) -> Result[Grant, Issue],
) -> Result[Grant, FormHttpUseIssue[Issue]] {
  if self.remaining < 1 {
    return Err(Exhausted)
  }
  if self.available == 0 {
    let cap = self.remaining.min(max_grant_uses)
    let grant = match issue(cap) {
      Ok(grant) => grant
      Err(error) => return Err(IssueGrant(error))
    }
    self.grant = Some(grant)
    self.available = cap
  }
  self.available -= 1
  self.remaining -= 1
  Ok(self.grant.unwrap())
}

///|
pub struct FormHttpOccurrences {
  mut next : Int64
}

///|
pub fn FormHttpOccurrences::new() -> FormHttpOccurrences {
  { next: 0L, }
}

///|
pub fn FormHttpOccurrences::take_index(self : Self, limit : Int64) -> Int64? {
  if self.next >= limit {
    return None
  }
  let index = self.next
  self.next += 1L
  Some(index)
}

///|
pub fn FormHttpOccurrences::take(self : Self, dispatch : String) -> String? {
  self
  .take_index(9007199254740991L)
  .map(index => dispatch + "-kintone-form-" + index.to_string())
}
