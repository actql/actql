///|
/// The last delivered counters for one bounded operation stage.
struct StageProgress {
  mut progress : Int64
  mut work : Int64
}

///|
pub fn stage_progress() -> StageProgress {
  { progress: 0L, work: 0L, }
}

///|
pub fn StageProgress::reset(self : Self) -> Unit {
  self.progress = 0L
  self.work = 0L
}

///|
/// Read the exact delta without advancing the delivered observation.
pub fn StageProgress::difference(
  self : Self,
  progress : Int64,
  work : Int64,
) -> (Int64, Int64)? {
  guard progress >= self.progress && work >= self.work else { return None }
  Some((progress - self.progress, work - self.work))
}

///|
/// Advance both delivered counters only after both are checked.
pub fn StageProgress::update(
  self : Self,
  progress : Int64,
  work : Int64,
) -> (Int64, Int64)? {
  let delta = self.difference(progress, work)
  if delta is Some(_) {
    self.progress = progress
    self.work = work
  }
  delta
}

///|
pub(all) enum TerminalProgress[E] {
  ProgressStopped
  ProgressFailed(E)
}
