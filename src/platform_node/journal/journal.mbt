///|
/// The bound original's existing stamped Store. It owns all three loans.
#external
pub type Journal

///|
#external
pub type ReadRows

///|
#external
pub type WriteRows

///|
type Stamp = @publication_host.ClientJournalOriginalDataStamp

///|
pub extern "js" fn ReadRows::matches_exact(
  self : Self,
  namespace_name : String,
  key : String,
  revision : Int64,
  body : Bytes,
) -> Bool = "(rows, namespace, key, revision, body) => rows.matchExact([{key: {namespace, key}, revision, body}])"

///|
pub fn same_stamp(before : Stamp, current : Stamp) -> Bool {
  before.same_original_data(current)
}

///|
pub type WriteVisitor = (
  (String, String, Double, Double, Bytes) -> Bool,
  (String, String, Bool, Double, Double, Bytes) -> Bool,
) -> Bool

///|
extern "js" fn Journal::borrow_read(
  self : Journal,
  consume : (ReadRows, Stamp) -> Unit,
) -> Unit = "(journal, consume) => { journal.read(consume); }"

///|
fn[T] Journal::read(
  self : Self,
  consume : (ReadRows, Stamp) -> T,
) -> Result[T, HostError] {
  receive(accept => {
    self.borrow_read((rows, stamp) => accept(consume(rows, stamp)))
  })
}

///|
extern "js" fn Journal::borrow_write(
  self : Journal,
  consume : (WriteRows) -> Unit,
  rollback : () -> Unit,
  acknowledged : (Stamp) -> Unit,
) -> Unit = "(journal, consume, rollback, acknowledged) => acknowledged(journal.write(consume, rollback).stamp)"

///|
fn Journal::write(
  self : Self,
  consume : (WriteRows) -> Unit,
  rollback : () -> Unit,
) -> Result[Stamp, HostError] {
  receive(acknowledged => self.borrow_write(consume, rollback, acknowledged))
}

///|
extern "js" fn Journal::borrow_recovery(
  self : Journal,
  cause : HostError,
  consume : (ReadRows) -> Bool,
) -> Bool = "(journal, cause, consume) => journal.recoverConfirmedWrite(cause, consume)"

///|
fn Journal::recover(
  self : Self,
  cause : HostError,
  consume : (ReadRows) -> Bool,
) -> Result[Bool, HostError] {
  attempt(() => self.borrow_recovery(cause, consume))
}

///|
/// Bind one physical Journal and its exact same-attempt recovery to an
/// operation's row decoder and write plan. The producer owns its evidence.
pub fn[Original, Evidence, Change] Journal::bind(
  self : Self,
  read : (ReadRows, Stamp?, @publication_host.ClientStatusReadPurpose) -> Original,
  write : (WriteRows, Change, Evidence) -> Unit,
  rollback : () -> Unit,
  issue : (HostError) -> @publication_host.ClientStatusIssue[HostError],
) -> @publication_host.ClientStatusJournalPort[
  Original,
  Evidence,
  Change,
  HostError,
  HostError,
] {
  let decode = (rows, stamp, purpose) => {
    let original = read(rows, stamp, purpose)
    let decoded : @publication_host.ClientStatusJournalRead[Original] = {
      original,
      stamp,
    }
    decoded
  }
  {
    read_original: purpose => {
      self
      .read((rows, stamp) => decode(rows, Some(stamp), purpose))
      .map_err(issue)
    },
    compare_exchange: (change, evidence) => {
      let issued = Ref(false)
      let reply = self.write(
        rows => {
          write(rows, change, evidence)
          issued.val = true
        },
        () => {
          issued.val = false
          rollback()
        },
      )
      match reply {
        Ok(stamp) =>
          Ok({
            reply: ReturnedSuccess,
            state: Some(NoActiveTransaction),
            stamp: Some(stamp),
            attempt: None,
            cause: None,
          })
        Err(cause) if issued.val =>
          Ok({
            reply: ReturnedFailure(StepReplyLost),
            state: None,
            stamp: None,
            attempt: Some(cause),
            cause: Some(cause),
          })
        Err(cause) => Err(issue(cause))
      }
    },
    read_attempt: (attempt, purpose, confirm) => {
      self
      .recover(attempt, rows => confirm(decode(rows, None, purpose)))
      .map_err(issue)
    },
  }
}
