///|
priv enum GraphNodeMergePhase {
  StartPass
  StartRun
  ChooseNode
  CompareNodes(Int32, Int32)
  CopyPass
}

///|
priv enum GraphNodeMergeStep {
  MergeAdvanced
  MergeCharged
  MergeCompare(Int32, Int32)
  MergeFinished
  MergeWorkLimit
  MergeMissingNode
}

///|
priv struct GraphNodeMerge {
  mut selected : Array[Int32]
  mut scratch : Array[Int32?]
  run : @bounded.MergeRun
  mut phase : GraphNodeMergePhase
  mut copy_index : Int32
}

///|
fn graph_node_merge() -> GraphNodeMerge {
  {
    selected: [],
    scratch: [],
    run: @bounded.merge_run(),
    phase: StartPass,
    copy_index: 0,
  }
}

///|
fn GraphNodeMerge::push(self : Self, node : Int32) -> Unit {
  self.selected.push(node)
  self.scratch.push(None)
}

///|
fn GraphNodeMerge::accept(self : Self, side : @bounded.MergeSide) -> Unit {
  let (source, destination) = self.run.take(side)
  self.scratch[destination] = Some(self.selected[source])
  self.phase = if self.run.finish_run() { StartRun } else { ChooseNode }
}

///|
fn GraphNodeMerge::accept_comparison(self : Self, order : Int32) -> Unit {
  self.accept(if order <= 0 { @bounded.MergeLeft } else { @bounded.MergeRight })
}

///|
/// Each Graph transition retains its original debit. In particular the
/// scratch copy is charged per node and releases each copied entry.
fn GraphNodeMerge::advance(
  self : Self,
  output : @execution.AdmittedOutput?,
) -> GraphNodeMergeStep {
  let count = self.selected.length()
  match self.phase {
    StartPass =>
      if self.run.start_pass(count) {
        self.phase = StartRun
      } else {
        return MergeFinished
      }
    StartRun =>
      if self.run.begin(count) {
        self.phase = ChooseNode
      } else {
        self.copy_index = 0
        self.phase = CopyPass
      }
    ChooseNode => {
      guard output is Some(output) &&
        @execution.admitted_output_charge_control_work(output, 1) else {
        return MergeWorkLimit
      }
      match self.run.choice() {
        @bounded.DrainSide(side) => self.accept(side)
        @bounded.CompareHeads(left, right) =>
          self.phase = CompareNodes(left, right)
      }
      return MergeCharged
    }
    CompareNodes(left, right) =>
      return MergeCompare(self.selected[left], self.selected[right])
    CopyPass =>
      if self.copy_index < count {
        guard output is Some(output) &&
          @execution.admitted_output_charge_control_work(output, 1) else {
          return MergeWorkLimit
        }
        guard self.scratch[self.copy_index] is Some(node) else {
          return MergeMissingNode
        }
        self.selected[self.copy_index] = node
        self.scratch[self.copy_index] = None
        self.copy_index += 1
        return MergeCharged
      } else {
        self.run.finish_pass(count)
        self.phase = StartPass
      }
  }
  MergeAdvanced
}
