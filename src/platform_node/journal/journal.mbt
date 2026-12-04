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
pub enum JournalFailure[Issue] {
  OriginalChanged(Issue)
  JournalFailed(Issue)
}

///|
fn[Issue] JournalFailure::issue(self : Self[Issue]) -> Issue {
  match self {
    OriginalChanged(issue) | JournalFailed(issue) => issue
  }
}

///|
pub fn[Cause] status_journal_failure(
  issue : @publication_host.ClientStatusIssue[Cause],
) -> JournalFailure[@publication_host.ClientStatusIssue[Cause]] {
  if issue is @publication_host.StatusObservationChanged {
    OriginalChanged(issue)
  } else {
    JournalFailed(issue)
  }
}

///|
priv enum WriteStageIssue {
  GuardsChanged
  EmptyPlan
  PhysicalWriteFailed(HostError)
}

///|
priv enum WriteProgress {
  BeforeWrite
  EnteredWrite
  RejectedWrite(WriteStageIssue)
  StagedWrite
}

///|
extern "js" fn WriteRows::matches_exact(
  self : Self,
  namespace_name : String,
  key : String,
  revision : Int64,
  body : Bytes,
) -> Bool = "(rows, namespace, key, revision, body) => rows.matchExact([{key: {namespace, key}, revision, body}])"

///|
pub extern "js" fn WriteRows::insert(
  self : Self,
  namespace_name : String,
  key : String,
  body : Bytes,
) -> Unit = "(rows, namespace, key, body) => { rows.insert({namespace, key}, body); }"

///|
extern "js" fn WriteRows::replace(
  self : Self,
  namespace_name : String,
  key : String,
  revision : Int64,
  body : Bytes,
) -> Unit = "(rows, namespace, key, revision, body) => { rows.compareExchange({namespace, key}, revision, body); }"

///|
// The existing write loan rolls back when its synchronous body throws.
extern "js" fn refused_write_plan() -> HostError = "() => new Error('SdkDeliveryStoragePlanRefused')"

///|
pub extern "js" fn abort_write(cause : HostError) -> Unit = "(cause) => { throw cause; }"

///|
fn WriteRows::stage(
  self : Self,
  plan : @publication_host.ClientJournalPhysicalWritePlan,
) -> Result[Unit, WriteStageIssue] {
  attempt(() => {
    for exact in plan.guards {
      if !self.matches_exact(
          exact.namespace_name,
          exact.row.key,
          exact.row.revision,
          exact.row.body,
        ) {
        return Err(GuardsChanged)
      }
    }
    guard !plan.mutations.is_empty() else { return Err(EmptyPlan) }
    for mutation in plan.mutations {
      let { namespace_name, key, } = mutation.target
      match mutation.expected_revision {
        None => self.insert(namespace_name, key, mutation.body)
        Some(revision) =>
          self.replace(namespace_name, key, revision, mutation.body)
      }
    }
    Ok(())
  })
  .map_err(cause => PhysicalWriteFailed(cause))
  .bind(result => result)
}

///|
extern "js" fn Journal::borrow_read(
  self : Journal,
  consume : (ReadRows, Stamp) -> Unit,
) -> Unit = "(journal, consume) => { journal.read(consume); }"

///|
pub fn[T] Journal::read(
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
pub fn[Plan, Original, Evidence, Issue] Journal::bind(
  self : Self,
  read : (ReadRows, Stamp?, Plan) -> Original,
  with_write : (Evidence, () -> Unit) -> Unit,
  rollback : () -> Unit,
  issue : (HostError) -> JournalFailure[Issue],
) -> @publication_host.ClientOperationJournal[
  Plan,
  Original,
  Stamp,
  Evidence,
  HostError,
  HostError,
  Issue,
] {
  let decode = (rows, stamp, purpose) => {
    let original = read(rows, stamp, purpose)
    let decoded : @publication_host.ClientJournalReadReply[Original, Stamp] = {
      original,
      stamp,
    }
    decoded
  }
  {
    read_original: purpose => {
      self
      .read((rows, stamp) => decode(rows, Some(stamp), purpose))
      .map_err(cause => issue(cause).issue())
    },
    compare_exchange: (change, evidence) => {
      let mut progress = BeforeWrite
      let reply = self.write(
        rows => {
          progress = EnteredWrite
          with_write(evidence, () => {
            if rows.stage(change) is Err(refusal) {
              progress = RejectedWrite(refusal)
              abort_write(
                match refusal {
                  GuardsChanged | EmptyPlan => refused_write_plan()
                  PhysicalWriteFailed(cause) => cause
                },
              )
            }
          })
          progress = StagedWrite
        },
        () => {
          if progress is StagedWrite {
            progress = EnteredWrite
          }
          rollback()
        },
      )
      match (reply, progress) {
        (Ok(stamp), _) => Committed(Some(stamp))
        (Err(cause), StagedWrite) => OutcomeUnknown(Some(cause), Some(cause))
        (Err(cause), BeforeWrite) => Unavailable(issue(cause).issue())
        (Err(cause), RejectedWrite(GuardsChanged)) =>
          Conflict(issue(cause).issue())
        (
          Err(cause),
          EnteredWrite
          | RejectedWrite(EmptyPlan | PhysicalWriteFailed(_)),
        ) =>
          match issue(cause) {
            OriginalChanged(issue) => Conflict(issue)
            JournalFailed(issue) => DefinitelyNotCommitted(issue)
          }
      }
    },
    read_attempt: (attempt, purpose, confirm) => {
      self
      .recover(attempt, rows => confirm(decode(rows, None, purpose)))
      .map_err(cause => issue(cause).issue())
    },
  }
}
