///|
priv enum TemporalMergePhase {
  BeginPass
  BeginRun
  Choose
  Compare(Int32, Int32)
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
priv struct TemporalMerge {
  mut source_order : Array[Int32]
  mut target_order : Array[Int32]
  run : @bounded.MergeRun
  mut side : @bounded.MergeSide
  mut phase : TemporalMergePhase
}

///|
fn temporal_merge() -> TemporalMerge {
  {
    source_order: [],
    target_order: [],
    run: @bounded.merge_run(),
    side: @bounded.MergeLeft,
    phase: BeginPass,
  }
}

///|
fn TemporalMerge::select(self : Self, side : @bounded.MergeSide) -> Unit {
  self.side = side
  self.phase = Write
}

///|
// Advance one of the original charged merge transitions. Comparison operands
// remain borrowed; the caller compares exactly one key term on its own turn.
fn TemporalMerge::advance(self : Self, records : Int32) -> TemporalMergeStep {
  match self.phase {
    BeginPass => {
      guard self.run.start_pass(records) else { return MergeFinished }
      self.phase = BeginRun
    }
    BeginRun =>
      if self.run.begin(records) {
        self.phase = Choose
      } else {
        let prior = self.source_order
        self.source_order = self.target_order
        self.target_order = prior
        self.run.finish_pass(records)
        self.phase = BeginPass
      }
    Choose =>
      if self.run.finish_run() {
        self.phase = BeginRun
      } else {
        match self.run.choice() {
          @bounded.DrainSide(side) => self.select(side)
          @bounded.CompareHeads(left, right) => {
            self.phase = Compare(left, right)
            return MergeComparisonStarted
          }
        }
      }
    Compare(left, right) =>
      return MergeCompare(self.source_order[left], self.source_order[right])
    Write => {
      let (source, destination) = self.run.take(self.side)
      self.target_order[destination] = self.source_order[source]
      self.phase = Choose
    }
  }
  MergeProgress
}
