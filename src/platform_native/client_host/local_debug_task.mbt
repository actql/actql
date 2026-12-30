///|
/// The Work owns the live driver. The session only hands one checked command
/// to that Work while the original Run Read is on loan.
struct NativeLocalDebugSession {
  mut deadline : @async.Timer?
  changed : @async.Semaphore
  mut next_input : NativeDebugTask?
  mut parked : @host.ClientJournalDebugObservation?
  mut requested : @publication.RunEvidenceValue?
  mut stop_reason : NativeDebugTaskStop?
  mut stopped : Bool
  mut finished : Bool
}

///|
pub fn NativeLocalDebugSession::new() -> NativeLocalDebugSession {
  {
    deadline: None,
    changed: @async.Semaphore::Semaphore(1, initial_value=0),
    parked: None,
    next_input: None,
    requested: None,
    stop_reason: None,
    stopped: false,
    finished: false,
  }
}

///|
pub fn NativeLocalDebugSession::stop(self : Self) -> Unit {
  if !self.stopped {
    self.stopped = true
    if self.deadline is Some(timer) {
      timer.cancel()
    }
  }
}

///|
pub fn NativeLocalDebugSession::finish(self : Self) -> Unit {
  self.finished = true
  self.parked = None
  self.changed.release()
}

///|
pub async fn NativeLocalDebugSession::wait_for_boundary(
  self : Self,
) -> Bool noraise {
  self.changed.acquire()
  !self.finished
}

///|
fn debug_step_command(command : @publication.RunEvidenceValue) -> Bool? {
  let value = @publication.run_evidence_value_data(command)
  guard @canonical.object_field(value, "interval") is Some(interval) else {
    return None
  }
  match @canonical.object_field(interval, "until") {
    Some(@canonical.String("step")) => Some(true)
    Some(@canonical.String("terminal")) => Some(false)
    _ => None
  }
}

///|
pub fn NativeLocalDebugSession::offer(
  self : Self,
  original : NativeClientOriginalRunSelection,
  command : @publication.RunEvidenceValue,
) -> Bool {
  guard !self.stopped &&
    !self.finished &&
    self.requested is None &&
    self.parked is Some(parked) &&
    self.deadline is Some(timer) &&
    @host.client_request_identity_relation(original.request, parked.run.request) ==
    @host.SameRequest &&
    debug_step_command(command) is Some(_) &&
    parked.matches_resume(command) else {
    return false
  }
  self.requested = Some(command)
  timer.cancel()
  true
}

///|
priv enum NativeDebugTaskStop {
  CancelledByControl
  ClosedWhilePaused(NativeClientWorkFirstStart, @host.ClientDebugPark)
  ExpiredWhilePaused(NativeClientWorkFirstStart, @host.ClientDebugPark)
}

///|
priv struct NativeDebugTask {
  mut pending : @local.InstalledRelationSamplePrefix?
  mut refused : Bool
  mut stepping : Bool
  start : NativeClientWorkFirstStart
  entry : NativeDebugEntry
  access : NativeLocalValuesOriginalAccess
  owner : @local.ClientInstalledManagedRun
  run : @strategy.CapturedDAG
  profile : @local.ClientCheckedRelationSampleProfile
  start_revision : Int32
  account : @authorization.AdmittedAccountConfiguration
}

///|
fn NativeDebugTask::boundary(self : Self) -> @host.ClientCombinedDebugBoundary? {
  guard @local.installed_relation_sample_debug_task_pause(
      self.profile,
      self.owner,
      self.run,
      self.start_revision,
    )
    is Ok((revision, step, next, generation)) else {
    return None
  }
  Some({
    step_id: Some(step),
    logical_map_cid: self.entry.boundary.logical_map_cid,
    task: Some({
      start_revision: self.start_revision,
      control_revision: revision,
      committed_generation: generation,
      next_step_id: if next.is_empty() {
        None
      } else {
        Some(next)
      },
    }),
  })
}

///|
/// Both transitions re-read the admitted Submission in the Run CAS. A
/// detached reader cannot supply the driver's actual committed generation.
fn NativeDebugTask::transition(
  self : Self,
  boundary : @host.ClientCombinedDebugBoundary,
  command : @publication.RunEvidenceValue?,
) -> Result[@host.ClientJournalDebugObservation, NativeClientValuesWorkIssue] {
  let entry = { ..self.entry, boundary, resume_command: command, }
  let journal = self.access.host.journal
  self.access.in_original_read((operations, current) => {
    if current() is Err(issue) {
      return Err(issue)
    }
    if command is Some(_) && !self.access.fund_debug_receipt() {
      return Err(Configuration)
    }
    let reads = operations.reads
    journal
    .transaction_with_reads(
      () => {
        guard (entry.current)() else { return Err(AuthorizationDenied) }
        let run = match journal.read_debug_entry_original(entry, reads) {
          Ok(Some(run)) => run
          Ok(None) => return Err(CustodyLost)
          Err(issue) => return Err(issue)
        }
        let next = match command {
          None => {
            let selected = match
              journal.park_reserved_debug_entry(run, entry, reads) {
              Ok(record) => record
              Err(issue) => return Err(issue)
            }
            match journal.save_with_operations(selected, operations~) {
              Ok(saved) => saved
              Err(issue) => return Err(issue)
            }
          }
          Some(command) => {
            let at = match entry.epoch.debug_observed_at(reads) {
              Ok(value) => value
              Err(issue) => return Err(issue)
            }
            match
              journal.consume_debug_entry(
                run,
                entry.accepted.intent,
                command,
                at,
                entry.current,
                operations,
              ) {
              Ok(_) => run
              Err(issue) => return Err(issue)
            }
          }
        }
        Ok(@host.ClientJournalDebugObservation::{
          run: next.journal_encoding(None),
          revision: next.revision,
          intent: entry.accepted.intent,
          state: None,
        })
      },
      reads=Some(reads),
    )
    .map_err(issue => NativeClientValuesWorkIssue::Journal(issue))
    .bind(observed => {
      // Recheck after COMMIT while Work still holds its authenticated Read.
      // Returning that Read also returns the loan used by entry.current.
      guard (entry.current)() else { return Err(AuthorizationDenied) }
      current().map(_ => observed)
    })
  })
}

///|
async fn NativeLocalDebugSession::wait_for_command(
  self : Self,
  observed : @host.ClientJournalDebugObservation,
  driver : NativeDebugTask,
) -> @publication.RunEvidenceValue? noraise {
  guard !self.stopped &&
    observed.run.debug_park is Some(park) &&
    @values.timestamp_epoch_milliseconds(park.expires_at) is Some(expires) else {
    return None
  }
  let operation = driver.access.operation
  operation.project_parked_task_facts()
  // A Step needs its original business scope back, independently of
  // whether any diagnostic was requested, queued or delivered.
  let receiver = operation.receiver
  guard receiver.borrowed_read &&
    !receiver.business_pending &&
    receiver.primary is None &&
    receiver.capture.read_operation_issue is None &&
    receiver.original is Some(original) &&
    !original.interrupted else {
    return None
  }
  self.next_input = Some(driver)
  self.parked = Some(observed)
  defer {
    self.deadline = None
    self.next_input = None
    self.parked = None
    self.requested = None
  }
  while !self.stopped && self.requested is None {
    let now = @env.now().reinterpret_as_int64()
    guard now < expires else { return None }
    // Timer delays are signed Int32. Longer deadlines keep their original expiry.
    let delay = Int64::min(expires - now, 2147483647L)
    let timer = @async.Timer::Timer(delay.to_int())
    // Notify once per park. Enter Timer::wait in this turn, so the observer
    // cannot resume before the deadline is armed by a later child task.
    let first = self.deadline is None
    self.deadline = Some(timer)
    if first {
      self.changed.release()
    }
    defer timer.cancel()
    timer.wait() catch {
      @async.TimerCancelled => ()
      _ => return None
    }
  }
  if self.stopped {
    None
  } else {
    self.requested
  }
}

///|
async fn NativeLocalDebugStart::after_commit(self : Self) -> Bool noraise {
  guard self.live is Some(driver) else { return true }
  if driver.pending is Some(_) || driver.refused {
    return false
  }
  if !driver.stepping {
    return true
  }
  let session = self.requested.session
  guard driver.boundary() is Some(boundary) &&
    boundary.task is Some(task) &&
    boundary.step_id is Some(step) &&
    driver.transition(boundary, None) is Ok(parked) else {
    return false
  }
  driver.start.observed_revision = parked.revision
  let (command, stopped) = driver.access.operation.with_original_run_control(
    self.requested.namespace_id,
    self.policy.scope,
    @publication.publication_contract_identity(parked.run.definition),
    () => session.wait_for_command(parked, driver),
    stop=Some(() => session.stop()),
  )
  if stopped {
    session.stop_reason = Some(CancelledByControl)
    return false
  }
  if command is None && parked.run.debug_park is Some(original) {
    if session.stopped {
      session.stop_reason = Some(ClosedWhilePaused(driver.start, original))
    } else if @values.timestamp_epoch_milliseconds(original.expires_at)
      is Some(expires) &&
      @env.now().reinterpret_as_int64() >= expires {
      session.stop_reason = Some(ExpiredWhilePaused(driver.start, original))
    }
    return false
  }
  guard command is Some(command) &&
    debug_step_command(command) is Some(stepping) &&
    driver.boundary() == Some(boundary) &&
    driver.transition(boundary, Some(command)) is Ok(_) &&
    @local.resume_installed_relation_sample_debug_task(
      driver.profile,
      driver.owner,
      driver.run,
      driver.account,
      self.policy.principal,
      self.policy.connection,
      task.start_revision,
      task.control_revision,
      step,
      task.next_step_id.unwrap_or(""),
      task.committed_generation,
      stepping,
    )
    is Ok(_) else {
    return false
  }
  driver.stepping = stepping
  true
}

///|
/// Borrow the paused controller only during its synchronous observation.
/// A saved park alone cannot identify the producer of a live input.
fn NativeLocalDebugSession::bind_sample_input(
  self : Self,
  observation : @host.ClientJournalDebugObservation,
  selection : @publication.ClientRunSamplePortSelection,
  revision : Int32,
  at : String,
  work : Int32,
  current : () -> Bool,
) -> Result[(Int32, Int32)?, @local.InstalledRelationSampleNextInputIssue] {
  guard !self.finished &&
    !self.stopped &&
    self.requested is None &&
    self.parked is Some(live) &&
    self.next_input is Some(driver) &&
    live.revision == observation.revision &&
    live.run.debug_park == observation.run.debug_park &&
    @host.client_request_identity_relation(
      live.run.request,
      observation.run.request,
    ) ==
    @host.SameRequest &&
    observation.read_park(at, current) is Ok(Some((observed, park))) &&
    observed == revision &&
    park.task is Some(task) &&
    task.start_revision == driver.start_revision &&
    selection.read_coordinates()
    is {
      "stepId": String(step),
      "inputOrdinal": Number(ordinal, ..),
      "logicalMapCid": String(map),
      ..
    } &&
    park.logical_map_cid == Some(map) &&
    task.next_step_id == Some(step) else {
    return Err(NextInputStalePause)
  }
  match
    @local.installed_relation_sample_debug_next_input(
      driver.profile,
      driver.owner,
      driver.run,
      task.start_revision,
      task.control_revision,
      task.committed_generation,
      step,
      ordinal.to_int(),
      work,
    ) {
    Ok(Some((producer, port, contract, generation, attempt))) => {
      guard selection.bind_producer(producer, port, contract) else {
        return Err(NextInputForeignOriginal)
      }
      Ok(Some((generation, attempt)))
    }
    Ok(None) => Ok(None)
    Err(issue) => Err(issue)
  }
}
