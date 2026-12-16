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
pub extern "js" fn ReadRows::record_reader(
  self : Self,
) -> @sqlite_scope.SqliteRecordLoan = "(rows) => rows.recordLoan()"

///|
/// Group the results of the same bounded SQL join by their original cursor.
pub fn ReadRows::read_pending_checkpoints(
  self : Self,
  page : @publication_host.ClientCheckpointPendingPage,
  fund : (Int64, Int32) -> Bool,
) -> Result[
  FixedArray[@publication_host.ClientCheckpointPendingRow],
  @sqlite_scope.SqlitePointIssue,
] {
  self
  .record_reader()
  .read_linked_page(page.namespace_name, page.after_key, page.count, fund)
  .bind(linked => {
    let entries : Array[@publication_host.ClientCheckpointPendingRow] = []
    let mut owner_start = 0
    while owner_start < linked.length() {
      let first = linked[owner_start]
      guard first.pointer is Some(pointer) else {
        return Err(@sqlite_scope.PointChanged)
      }
      let rows : Array[@publication_host.ClientJournalPhysicalExactRow] = []
      while owner_start < linked.length() &&
            linked[owner_start].key == first.key {
        let selected = linked[owner_start]
        rows.push({
          namespace_name: selected.owner_namespace,
          row: {
            key: selected.owner_key,
            revision: selected.owner_revision,
            body: selected.owner_body,
          },
        })
        owner_start += 1
      }
      entries.push({
        order: { key: first.key, revision: first.revision, body: pointer, },
        originals: FixedArray::from_array(rows),
      })
    }
    Ok(FixedArray::from_array(entries))
  })
}

///|
pub fn same_stamp(before : Stamp, current : Stamp) -> Bool {
  before.same_original_data(current)
}

///|
pub(all) enum JournalFailure[Issue] {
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
  WriteConflict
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
pub extern "js" fn WriteRows::record_writer(
  self : Self,
) -> @sqlite_scope.SqliteRecordWriteLoan = "(rows) => rows.recordWriteLoan()"

///|
pub extern "js" fn WriteRows::record_reader(
  self : Self,
) -> @sqlite_scope.SqliteRecordLoan = "(rows) => rows.recordLoan()"

///|
pub extern "js" fn WriteRows::insert(
  self : Self,
  namespace_name : String,
  key : String,
  body : Bytes,
) -> Unit = "(rows, namespace, key, body) => { rows.insert({namespace, key}, body); }"

///|
// The existing write loan rolls back when its synchronous body throws.
extern "js" fn refused_write_plan() -> HostError = "() => new Error('SdkDeliveryStoragePlanRefused')"

///|
pub extern "js" fn abort_write(cause : HostError) -> Unit = "(cause) => { throw cause; }"

///|
fn WriteRows::stage(
  self : Self,
  plan : @publication_host.ClientJournalPhysicalWritePlan,
  retire : @publication_host.ClientJournalPhysicalExactRow?,
) -> Result[Unit, WriteStageIssue] {
  attempt(() => stage_write_records(self.record_writer(), plan, retire))
  .map_err(cause => PhysicalWriteFailed(cause))
  .bind(result => result)
}

///|
fn stage_write_records(
  records : @sqlite_scope.SqliteRecordWriteLoan,
  plan : @publication_host.ClientJournalPhysicalWritePlan,
  retire : @publication_host.ClientJournalPhysicalExactRow?,
  allow_guards_only~ : Bool = false,
) -> Result[Unit, WriteStageIssue] {
  for exact in plan.guards {
    if !records.matches(exact.namespace_name, exact.row.key, {
        revision: exact.row.revision,
        body: exact.row.body,
      }) {
      return Err(WriteConflict)
    }
  }
  match plan.exact_replacement {
    Some({ original: { namespace_name, row, }, revision, body, }) =>
      if !records.replace_exact_at(
          namespace_name,
          row.key,
          { revision: row.revision, body: row.body, },
          revision,
          body,
        ) {
        return Err(WriteConflict)
      }
    None =>
      if plan.mutations.is_empty() &&
        !(allow_guards_only && !plan.guards.is_empty()) {
        return Err(EmptyPlan)
      }
  }
  if @publication_host.stage_client_journal_mutations(
      plan.mutations,
      mutation => {
        let { namespace_name, key, } = mutation.target
        Ok(
          match mutation.expected_revision {
            None => records.insert_if_absent(namespace_name, key, mutation.body)
            Some(_) =>
              records.stage(
                namespace_name,
                key,
                mutation.expected_revision,
                mutation.body,
              )
          },
        )
      },
      original => {
        Ok(
          records.matches(original.namespace_name, original.row.key, {
            revision: original.row.revision,
            body: original.row.body,
          }),
        )
      },
      WriteConflict,
    )
    is Err(issue) {
    return Err(issue)
  }
  if retire is Some({ namespace_name, row, }) &&
    !records.remove_exact(namespace_name, row.key, {
      revision: row.revision,
      body: row.body,
    }) {
    return Err(WriteConflict)
  }
  Ok(())
}

///|
/// Stage the original Run inside an already adopted publication Write.
pub fn stage_publication_run_write(
  records : @sqlite_scope.SqliteRecordWriteLoan,
  plan : @publication_host.ClientJournalPhysicalWritePlan,
) -> Bool {
  stage_write_records(records, plan, None, allow_guards_only=true) is Ok(_)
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
extern "js" fn Journal::borrow_snapshot(
  self : Journal,
  consume : (ReadRows) -> Unit,
) -> Unit = "(journal, consume) => { journal.readSnapshot(consume); }"

///|
pub fn[T] Journal::read_snapshot(
  self : Self,
  consume : (ReadRows) -> T,
) -> Result[T, HostError] {
  receive(accept => self.borrow_snapshot(rows => accept(consume(rows))))
}

///|
extern "js" fn Journal::borrow_write(
  self : Journal,
  consume : (WriteRows, @publication_host.ClientJournalStampedWrite) -> Unit,
  rollback : () -> Unit,
  acknowledged : (Stamp) -> Unit,
) -> Unit = "(journal, consume, rollback, acknowledged) => acknowledged(journal.write(consume, rollback).stamp)"

///|
pub fn Journal::write(
  self : Self,
  consume : (WriteRows, @publication_host.ClientJournalStampedWrite) -> Unit,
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
pub fn Journal::recover(
  self : Self,
  cause : HostError,
  consume : (ReadRows) -> Bool,
) -> Result[Bool, HostError] {
  attempt(() => self.borrow_recovery(cause, consume))
}

///|
/// Stage a Common plan in one physical Write and report the observed COMMIT.
pub fn[Issue] Journal::drive_write(
  self : Self,
  with_write : (
    WriteRows,
    (@publication_host.ClientJournalPhysicalWritePlan) -> Unit,
  ) -> Unit,
  rollback : () -> Unit,
  issue : (HostError) -> JournalFailure[Issue],
  retire~ : @publication_host.ClientJournalPhysicalExactRow? = None,
) -> @publication_host.ClientJournalCommitObservation[
  Stamp,
  HostError,
  HostError,
  Issue,
] {
  let mut progress = BeforeWrite
  let reply = self.write(
    (rows, _) => {
      progress = EnteredWrite
      with_write(rows, change => {
        if rows.stage(change, retire) is Err(refusal) {
          progress = RejectedWrite(refusal)
          abort_write(
            match refusal {
              WriteConflict | EmptyPlan => refused_write_plan()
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
    (Err(cause), RejectedWrite(WriteConflict)) => Conflict(issue(cause).issue())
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
}

///|
/// After an uncertain COMMIT, recognize its exact saved successors. A
/// caller may also offer the complete predecessor of an update-only plan.
pub fn Journal::commit_run_write(
  self : Self,
  prepare : (WriteRows) -> @publication_host.ClientJournalPhysicalWritePlan?,
  assert_current : () -> Unit,
  retire~ : @publication_host.ClientJournalPhysicalExactRow? = None,
  observe_unchanged~ : (() -> Unit)? = None,
) -> @publication_host.ClientJournalCommitObservation[
  Stamp,
  HostError,
  HostError,
  HostError,
] {
  let mut staged = None
  let outcome = self.drive_write(
    (rows, stage) => {
      assert_current()
      if prepare(rows) is Some(change) {
        assert_current()
        stage(change)
        staged = Some(change)
      }
    },
    () => (),
    cause => JournalFailed(cause),
    retire~,
  )
  if outcome is OutcomeUnknown(Some(attempt), _) && staged is Some(change) {
    let mut committed = false
    let observed = self.recover(attempt, rows => {
      assert_current()
      let reader = rows.record_reader()
      committed = change.matches_successor((namespace_name, key, revision, body) => {
          reader.matches(namespace_name, key, Some({ revision, body, }))
        }) &&
        (match retire {
          Some({ namespace_name, row, }) =>
            reader.matches(namespace_name, row.key, None)
          None => true
        })
      if committed {
        return true
      }
      // Only compare complete before-images for pure updates. Never
      // infer absence from the rollback result or a partially changed plan.
      observe_unchanged is Some(_) &&
      retire is None &&
      change.exact_replacement is None &&
      !change.mutations.is_empty() &&
      change.mutations.all(mutation => {
        mutation.expected_revision is Some(revision) &&
        change.guards.any(original => {
          original.namespace_name == mutation.target.namespace_name &&
          original.row.key == mutation.target.key &&
          original.row.revision == revision
        })
      }) &&
      change.guards.all(original => {
        reader.matches(
          original.namespace_name,
          original.row.key,
          Some({ revision: original.row.revision, body: original.row.body, }),
        )
      })
    })
    if observed is Ok(true) {
      if committed {
        return Committed(None)
      }
      if observe_unchanged is Some(observe) {
        observe()
      }
      return DefinitelyNotCommitted(attempt)
    }
  }
  outcome
}

///|
/// Bind one physical Journal and its exact same-attempt recovery to an
/// operation's row decoder and write plan. The producer owns its evidence.
pub fn[Plan, Original, Evidence, Issue] Journal::bind(
  self : Self,
  read : (ReadRows, Stamp?, Plan) -> Result[Original, Issue],
  with_write : (
    Evidence,
    WriteRows,
    @publication_host.ClientJournalPhysicalWritePlan,
    () -> Unit,
  ) -> Unit,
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
    read(rows, stamp, purpose).map(original => {
      let decoded : @publication_host.ClientJournalReadReply[Original, Stamp] = {
        original,
        stamp,
      }
      decoded
    })
  }
  {
    read_original: purpose => {
      self
      .read((rows, stamp) => decode(rows, Some(stamp), purpose))
      .map_err(cause => issue(cause).issue())
      .bind(result => result)
    },
    compare_exchange: (change, evidence) => {
      self.drive_write(
        (rows, stage) => with_write(evidence, rows, change, () => stage(change)),
        rollback,
        issue,
      )
    },
    read_attempt: (attempt, purpose, confirm) => {
      let mut refusal = None
      self
      .recover(attempt, rows => {
        match decode(rows, None, purpose) {
          Ok(original) => confirm(original)
          Err(error) => {
            refusal = Some(error)
            false
          }
        }
      })
      .map_err(cause => issue(cause).issue())
      .bind(confirmed => {
        match refusal {
          Some(error) => Err(error)
          None => Ok(confirmed)
        }
      })
    },
  }
}
