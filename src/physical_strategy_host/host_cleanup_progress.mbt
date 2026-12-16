///|
/// Common progression for one Host cleanup invocation. Environment adapters
/// retry physical handles and await close operations; they do not choose the
/// ordering or decide whether unresolved ownership is complete.
#derive(Eq, Debug)
pub(all) enum HostCleanupRuntimeAction {
  HostCleanupRetryKnown
  HostCleanupAwaitCloses
  HostCleanupPending
  HostCleanupFailed
  HostCleanupFinished
}

///|
/// Common invocation state for one Host cleanup pass. Current physical
/// responsibility remains an observation supplied by the environment, while
/// the portable owner fixes when retries and close waits may occur.
struct HostCleanupProgress {
  mut initial_retry_done : Bool
  mut closes_awaited : Bool
  mut final_retry_done : Bool
}

///|
pub fn begin_host_cleanup_progress() -> HostCleanupProgress {
  { initial_retry_done: false, closes_awaited: false, final_retry_done: false, }
}

///|
pub fn record_host_cleanup_retry(progress : HostCleanupProgress) -> Bool {
  if !progress.initial_retry_done {
    progress.initial_retry_done = true
    true
  } else if !progress.final_retry_done {
    progress.final_retry_done = true
    true
  } else {
    false
  }
}

///|
pub fn record_host_cleanup_closes_awaited(
  progress : HostCleanupProgress,
) -> Bool {
  if !progress.initial_retry_done || progress.closes_awaited {
    false
  } else {
    progress.closes_awaited = true
    true
  }
}

///|
pub fn prepare_host_cleanup_progress_step(
  progress : HostCleanupProgress,
  closes_pending : Bool,
  known_cleanup_pending : Bool,
  unconfirmed_ownership : Bool,
  cleanup_failed : Bool,
) -> HostCleanupRuntimeAction {
  prepare_host_cleanup_step(
    progress.initial_retry_done,
    progress.closes_awaited,
    progress.final_retry_done,
    closes_pending,
    known_cleanup_pending,
    unconfirmed_ownership,
    cleanup_failed,
  )
}

///|
pub fn prepare_host_cleanup_step(
  initial_retry_done : Bool,
  closes_awaited : Bool,
  final_retry_done : Bool,
  closes_pending : Bool,
  known_cleanup_pending : Bool,
  unconfirmed_ownership : Bool,
  cleanup_failed : Bool,
) -> HostCleanupRuntimeAction {
  if !initial_retry_done {
    return HostCleanupRetryKnown
  }
  if closes_pending && !closes_awaited {
    return HostCleanupAwaitCloses
  }
  if !final_retry_done {
    return HostCleanupRetryKnown
  }
  if cleanup_failed {
    return HostCleanupFailed
  }
  if closes_pending || known_cleanup_pending || unconfirmed_ownership {
    return HostCleanupPending
  }
  HostCleanupFinished
}

///|
pub fn host_cleanup_runtime_action_code(
  action : HostCleanupRuntimeAction,
) -> Int32 {
  match action {
    HostCleanupRetryKnown => 0
    HostCleanupAwaitCloses => 1
    HostCleanupPending => 2
    HostCleanupFailed => 3
    HostCleanupFinished => 4
  }
}

///|
/// Current physical responsibility, not historical diagnostic errors,
/// determines whether Host cleanup remains pending.
pub fn host_cleanup_pending(
  closes_pending : Bool,
  known_cleanup_pending : Bool,
  unconfirmed_ownership : Bool,
) -> Bool {
  closes_pending || known_cleanup_pending || unconfirmed_ownership
}

///|
/// Hold only the original ports. Environments project reference identity to
/// keys and observe one physical port at a time.
pub struct HostCleanupInventory[Handle, Close] {
  known : Map[Int32, Handle]
  closing : Map[Int32, Close]
  unconfirmed : Map[Int32, Handle]
}

///|
pub fn[Handle, Close] host_cleanup_inventory() -> HostCleanupInventory[
  Handle,
  Close,
] {
  { known: {}, closing: {}, unconfirmed: {}, }
}

///|
pub fn[Handle, Close] HostCleanupInventory::remember_recovery(
  self : Self[Handle, Close],
  key : Int32,
  handle : Handle,
) -> Unit {
  self.known[key] = handle
}

///|
pub fn[Handle, Close] HostCleanupInventory::remember_unconfirmed(
  self : Self[Handle, Close],
  key : Int32,
  owner : Handle,
) -> Unit {
  self.unconfirmed[key] = owner
}

///|
pub fn[Handle, Close] HostCleanupInventory::remember_close(
  self : Self[Handle, Close],
  key : Int32,
  closing : Close,
) -> Unit {
  self.closing[key] = closing
}

///|
pub fn[Handle, Close] HostCleanupInventory::forget_close(
  self : Self[Handle, Close],
  key : Int32,
) -> Unit {
  self.closing.remove(key)
}

///|
pub fn[Handle, Close] HostCleanupInventory::closes(
  self : Self[Handle, Close],
) -> Array[Close] {
  self.closing.iter().map(pair => pair.1).collect()
}

///|
pub fn[Handle, Close] HostCleanupInventory::pending(
  self : Self[Handle, Close],
  pending : (Handle) -> Bool,
) -> Bool {
  host_cleanup_pending(
    !self.closing.is_empty(),
    self.known.iter().any(pair => pending(pair.1)),
    !self.unconfirmed.is_empty(),
  )
}

///|
pub(all) enum HostCleanupFault[Failure] {
  Recovery(Array[Failure])
  Close(Failure)
}

///|
pub(all) struct HostExecutionPorts[Contribution, Failure] {
  begin : async () -> Result[(Int32, Int32), Failure] noraise
  advance : async (Bool) -> Result[Bool, Failure] noraise
  checkpoint_pending : () -> Bool
  confirm_completion : () -> Result[Unit, Failure]
  stop : () -> Result[Unit, Failure]
  finish : async (Contribution) -> Result[Unit, Failure] noraise
  run_fault : (Failure) -> Unit
  stop_fault : (Failure) -> Unit
  finish_fault : (Contribution, Failure) -> Unit
}

///|
/// Walk the original graph's bounded task slots from its captured prefix.
/// The original DAG selects the next task within this traversal.
pub fn host_task_steps(first : Int32, count : Int32) -> Iter[Int32] {
  let mut index = first
  Iter(() => {
    if index >= count {
      return None
    }
    let step = index
    index += 1
    Some(step)
  })
}

///|
async fn[Contribution, Failure] advance_host_tasks(
  ports : HostExecutionPorts[Contribution, Failure],
) -> Result[Unit, Failure] noraise {
  let (first, count) = match (ports.begin)() {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  for step in host_task_steps(first, count) {
    match (ports.advance)(step == first) {
      Ok(true) => ()
      Ok(false) => break
      Err(issue) => return Err(issue)
    }
  }
  if (ports.checkpoint_pending)() {
    Ok(())
  } else {
    (ports.confirm_completion)()
  }
}

///|
/// Finish each original contribution after the last task or a stop. A
/// committed wait keeps its outcome when a contribution cannot yet finish.
/// The first execution fault stays the primary cause even if several physical
/// owners still need cleanup.
pub async fn[Contribution, Failure] drive_host_execution(
  primary : Ref[Failure?],
  contributions : FixedArray[Contribution],
  ports : HostExecutionPorts[Contribution, Failure],
) -> Unit noraise {
  if advance_host_tasks(ports) is Err(issue) {
    primary.val = Some(issue)
    (ports.run_fault)(issue)
  }
  let waiting = (ports.checkpoint_pending)()
  if (waiting || primary.val is Some(_)) && (ports.stop)() is Err(issue) {
    (ports.stop_fault)(issue)
  }
  for contribution in contributions {
    if (ports.finish)(contribution) is Err(issue) {
      if !waiting && primary.val is None {
        primary.val = Some(issue)
      }
      (ports.finish_fault)(contribution, issue)
    }
  }
}

///|
/// Each recovery is visited at most once in this pass. The second wave
/// handles new responsibilities reported while physical closes were awaited.
/// A later invocation can retry the same unresolved owners.
pub async fn[Handle, Close, Failure] HostCleanupInventory::reclaim(
  self : Self[Handle, Close],
  pending : (Handle) -> Bool,
  recover : async (Handle) -> Result[Bool, Failure] noraise,
  await_closes : async (Array[Close]) -> Result[Unit, Failure] noraise,
) -> Result[Bool, HostCleanupFault[Failure]] noraise {
  let progress = begin_host_cleanup_progress()
  let attempted : Set[Int32] = Set([])
  let errors = []
  for ;; {
    match
      prepare_host_cleanup_progress_step(
        progress,
        !self.closing.is_empty(),
        self.known.iter().any(pair => pending(pair.1)),
        !self.unconfirmed.is_empty(),
        !errors.is_empty(),
      ) {
      HostCleanupRetryKnown => {
        let original = self.known.iter().collect()
        for entry in original {
          let (key, handle) = entry
          if !attempted.contains(key) {
            attempted.insert(key)
            match recover(handle) {
              Ok(true) => self.known.remove(key)
              Ok(false) => ()
              Err(issue) => errors.push(issue)
            }
          }
        }
        ignore(record_host_cleanup_retry(progress))
      }
      HostCleanupAwaitCloses =>
        match await_closes(self.closes()) {
          Ok(_) => ignore(record_host_cleanup_closes_awaited(progress))
          Err(issue) => return Err(Close(issue))
        }
      HostCleanupPending => return Ok(false)
      HostCleanupFailed => return Err(Recovery(errors))
      HostCleanupFinished => return Ok(true)
    }
  }
}

///|
/// Native Local closes synchronously. Its original task table supplies a
/// single reclaim observation for this pass, with no outstanding close wait.
pub fn reclaim_local_host_cleanup(reclaim : () -> Bool) -> Bool {
  let progress = begin_host_cleanup_progress()
  let mut pending = true
  for ;; {
    match
      prepare_host_cleanup_progress_step(progress, false, pending, false, false) {
      HostCleanupRetryKnown => {
        if !progress.initial_retry_done {
          pending = !reclaim()
        }
        ignore(record_host_cleanup_retry(progress))
      }
      HostCleanupFinished => return true
      HostCleanupPending => return false
      HostCleanupAwaitCloses | HostCleanupFailed =>
        abort("invalid local cleanup progress")
    }
  }
}
