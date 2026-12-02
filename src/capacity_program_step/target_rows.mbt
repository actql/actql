///|
#derive(Eq, Debug)
pub(all) enum TargetRowsIssue {
  InvalidLimits
  InvalidTarget
  WrongUnit
  WorkLimit
  MissingProducer
  UnrelatedBound
}

///|
struct TargetRows {
  pipeline : @pipeline.CheckedPipeline
  target : @pipeline.Target
  bound : StepBound?
  source : SourceInputRows?
  work : Int32
}

///|
/// Attach a checked producer's row upper bound to an actual pipeline target.
/// Does not discharge producer obligations or substitute a Host ceiling.
pub fn check_target_rows(
  pipeline : @pipeline.CheckedPipeline,
  target : @pipeline.Target,
  bound : StepBound,
  max_work : Int32,
) -> Result[TargetRows, TargetRowsIssue] {
  check_target_rows_usage(pipeline, target, bound, max_work).0
}

///|
/// Report traversal cost on rejection as well as success so candidate search
/// cannot reset its shared budget after an unrelated proof. This does not
/// change which target/proof associations are admissible.
pub fn check_target_rows_usage(
  pipeline : @pipeline.CheckedPipeline,
  target : @pipeline.Target,
  bound : StepBound,
  max_work : Int32,
) -> (Result[TargetRows, TargetRowsIssue], Int32) {
  if max_work < 0 {
    return (Err(InvalidLimits), 0)
  }
  if @wire.unit(@wire.program_proof_witness(bound.proof)) != @arithmetic.Rows {
    return (Err(WrongUnit), 0)
  }
  let mut owner = pipeline
  let mut current = target
  let mut work = 0
  while true {
    if work >= max_work {
      return (Err(WorkLimit), work)
    }
    work += 1
    match current {
      @pipeline.Step(i) => {
        let step = match @pipeline.step_at(owner, i) {
          Some(v) => v
          None => return (Err(InvalidTarget), work)
        }
        if physical_equal(owner, bound.pipeline) && i == bound.index {
          break
        }
        current = match forwarded_input(step, @arithmetic.Rows) {
          Some(v) => v
          None => return (Err(UnrelatedBound), work)
        }
      }
      @pipeline.Input(i) => {
        if @pipeline.input_at(owner, i) is None {
          return (Err(InvalidTarget), work)
        }
        let producer = match @pipeline.input_producer(owner, i) {
          Some(v) => v
          None => return (Err(MissingProducer), work)
        }
        owner = @pipeline.producer_pipeline(producer)
        current = @pipeline.producer_target(producer)
      }
    }
  }
  (Ok({ pipeline, target, bound: Some(bound), source: None, work, }), work)
}

///|
pub fn target_rows_pipeline(v : TargetRows) -> @pipeline.CheckedPipeline {
  v.pipeline
}

///|
pub fn target_rows_target(v : TargetRows) -> @pipeline.Target {
  v.target
}

///|
pub fn target_rows_bound(v : TargetRows) -> StepBound? {
  v.bound
}

///|
pub fn target_rows_value(v : TargetRows) -> Int64 {
  match v.bound {
    Some(bound) => @wire.value(@wire.program_proof_witness(bound.proof))
    None => @environment.file_listing_rows_maximum(v.source.unwrap().rows)
  }
}

///|
pub fn target_rows_source(v : TargetRows) -> SourceInputRows? {
  v.source
}

///|
/// Stable candidate ordering within this checked owner, not persistent Unit
/// proof identity. A source ceiling and an ordinary producer remain distinct.
pub fn target_rows_candidate_cid(v : TargetRows) -> String {
  match v.bound {
    Some(bound) => @wire.cid(@wire.program_proof_witness(bound.proof))
    None =>
      @wire.limit_cid(
        @environment.file_listing_rows_claim(v.source.unwrap().rows),
      )
  }
}

///|
/// Trace only non-expanding edges to the exact admitted Source input. A same-
/// named or same-schema input in another pipeline cannot discharge this bound.
pub fn check_source_target_rows_usage(
  pipeline : @pipeline.CheckedPipeline,
  target : @pipeline.Target,
  source : SourceInputRows,
  max_work : Int32,
) -> (Result[TargetRows, TargetRowsIssue], Int32) {
  if max_work < 0 {
    return (Err(InvalidLimits), 0)
  }
  let mut owner = pipeline
  let mut current = target
  let mut work = 0
  while true {
    if work == max_work {
      return (Err(WorkLimit), work)
    }
    work += 1
    match current {
      @pipeline.Step(index) => {
        guard @pipeline.step_at(owner, index) is Some(step) else {
          return (Err(InvalidTarget), work)
        }
        current = match forwarded_input(step, @arithmetic.Rows) {
          Some(target) => target
          None => return (Err(UnrelatedBound), work)
        }
      }
      @pipeline.Input(index) => {
        if @pipeline.input_at(owner, index) is None {
          return (Err(InvalidTarget), work)
        }
        if physical_equal(owner, source.pipeline) && index == source.input {
          break
        }
        guard @pipeline.input_producer(owner, index) is Some(producer) else {
          return (Err(MissingProducer), work)
        }
        owner = @pipeline.producer_pipeline(producer)
        current = @pipeline.producer_target(producer)
      }
    }
  }
  (Ok({ pipeline, target, bound: None, source: Some(source), work, }), work)
}

///|
pub fn check_source_target_rows(
  pipeline : @pipeline.CheckedPipeline,
  target : @pipeline.Target,
  source : SourceInputRows,
  max_work : Int32,
) -> Result[TargetRows, TargetRowsIssue] {
  check_source_target_rows_usage(pipeline, target, source, max_work).0
}

///|
pub fn target_rows_work(v : TargetRows) -> Int32 {
  v.work
}
