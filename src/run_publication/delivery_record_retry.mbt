///|
pub(all) struct DeliveryRecordCleanup {
  stopped : async () -> Bool
  retry : async () -> Unit
}

///|
pub suberror DeliveryRecordCleanupIssue {
  DeliveryRecordChildPending
}

///|
pub struct DeliveryRecordRetry[Record] {
  records : FixedArray[Record]
  append : async (Record) -> Unit
  child_of : (Error) -> DeliveryRecordCleanup? raise
  first : Error
  mut latest : Error?
  mut child : DeliveryRecordCleanup?
  mut next : Int32
}

///|
pub struct DeliveryRecordRetryStatus {
  pending : Bool
  errors : FixedArray[Error]
}

///|
pub fn[Record] DeliveryRecordRetry::new(
  records : FixedArray[Record],
  append : async (Record) -> Unit,
  original : Error,
  child_of : (Error) -> DeliveryRecordCleanup? raise,
) -> Self[Record] raise {
  {
    records,
    append,
    child_of,
    first: original,
    latest: None,
    child: child_of(original),
    next: 0,
  }
}

///|
pub fn[Record] DeliveryRecordRetry::status(
  self : Self[Record],
) -> DeliveryRecordRetryStatus {
  let errors : FixedArray[Error] = match self.latest {
    None => [self.first]
    Some(latest) => [self.first, latest]
  }
  { pending: self.next < self.records.length(), errors, }
}

///|
/// Reoffer only the original unconfirmed record. A physical cleanup owner
/// must finish before the record that it still holds can be offered again.
pub async fn[Record] DeliveryRecordRetry::retry(self : Self[Record]) -> Unit {
  while self.next < self.records.length() {
    try {
      if self.child is Some(child) {
        if !(child.stopped)() {
          (child.retry)()
          if !(child.stopped)() {
            raise DeliveryRecordChildPending
          }
        }
        self.child = None
      }
      (self.append)(self.records[self.next])
      self.next += 1
    } catch {
      error => {
        if self.child is None {
          self.child = (self.child_of)(error)
        }
        self.latest = Some(error)
        break
      }
    }
  }
}
