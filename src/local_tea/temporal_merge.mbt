///|
priv enum TemporalMergePhase {
  BeginPass
  BeginRun
  Choose
  Compare
  Write
}

///|
priv enum TemporalMergeStep {
  MergeProgress
  MergeComparisonStarted
  MergeCompare(Int32, Int32)
  MergeFinished
}

///|
priv enum TemporalMergeSide {
  MergeLeft
  MergeRight
}

///|
priv struct TemporalMerge {
  mut source_order : Array[Int32]
  mut target_order : Array[Int32]
  mut width : Int32
  mut run_start : Int32
  mut middle : Int32
  mut run_end : Int32
  mut left : Int32
  mut right : Int32
  mut write : Int32
  mut side : TemporalMergeSide
  mut phase : TemporalMergePhase
}

///|
fn temporal_merge() -> TemporalMerge {
  {
    source_order: [],
    target_order: [],
    width: 1,
    run_start: 0,
    middle: 0,
    run_end: 0,
    left: 0,
    right: 0,
    write: 0,
    side: MergeLeft,
    phase: BeginPass,
  }
}

///|
fn TemporalMerge::select(self : Self, side : TemporalMergeSide) -> Unit {
  self.side = side
  self.phase = Write
}

///|
// Advance one of the original charged merge transitions. Comparison operands
// remain borrowed; the caller compares exactly one key term on its own turn.
fn TemporalMerge::advance(self : Self, records : Int32) -> TemporalMergeStep {
  match self.phase {
    BeginPass => {
      if records < 2 || self.width >= records {
        return MergeFinished
      }
      self.run_start = 0
      self.phase = BeginRun
    }
    BeginRun =>
      if self.run_start >= records {
        let prior = self.source_order
        self.source_order = self.target_order
        self.target_order = prior
        self.width = if self.width > records / 2 {
          records
        } else {
          self.width * 2
        }
        self.phase = BeginPass
      } else {
        self.middle = self.run_start +
          Int32::min(self.width, records - self.run_start)
        self.run_end = self.middle +
          Int32::min(self.width, records - self.middle)
        self.left = self.run_start
        self.right = self.middle
        self.write = self.run_start
        self.phase = Choose
      }
    Choose =>
      if self.write >= self.run_end {
        self.run_start = self.run_end
        self.phase = BeginRun
      } else if self.left >= self.middle {
        self.select(MergeRight)
      } else if self.right >= self.run_end {
        self.select(MergeLeft)
      } else {
        self.phase = Compare
        return MergeComparisonStarted
      }
    Compare =>
      return MergeCompare(
        self.source_order[self.left],
        self.source_order[self.right],
      )
    Write => {
      self.target_order[self.write] = match self.side {
        MergeLeft => {
          let selected = self.source_order[self.left]
          self.left += 1
          selected
        }
        MergeRight => {
          let selected = self.source_order[self.right]
          self.right += 1
          selected
        }
      }
      self.write += 1
      self.phase = Choose
    }
  }
  MergeProgress
}
