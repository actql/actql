///|
#derive(Eq, Debug)
pub(all) enum ReconciledIssue {
  InvalidLimits
  ForeignProgram
  StageCount
  ForeignStage(Int32)
  ForeignEvidence(Int32)
  InconsistentUsage
  BudgetExceeded
  MissingSourceViews(Int32)
  ForeignSourceViews(Int32)
  ForeignSourceEnvironment
  SourceViewAttachment(Int32, @sourceviews.PipelineIssue)
  SourceViewUses(Int32, @sourceviews.UseIssue)
}

///|
struct ReconciledContexts {
  wired : WiredStages
  snapshots : @local_inputs.ProgramEnvironmentInputs
  locals : Array[@local_inputs.ReconciledAttachment]
  usage : InputUsage
  sourceviews : @sourceviews.PipelineInputs?
  remote : Array[@sourceviews.PipelineAttachment]
  uses : Array[@sourceviews.PipelineUses]
}

///|
pub fn attach_reconciled_inputs(
  wired : WiredStages,
  snapshots : @local_inputs.ProgramEnvironmentInputs,
  locals : Array[@local_inputs.ReconciledAttachment],
  max_work~ : Int32,
  max_text_bytes~ : Int32,
  max_local_input_nodes~ : Int32,
  sourceviews~ : @sourceviews.PipelineInputs? = None,
) -> Result[ReconciledContexts, ReconciledIssue] {
  if max_work < 0 || max_text_bytes < 0 || max_local_input_nodes < 0 {
    return Err(InvalidLimits)
  }
  let operations = @stages.bound_operations(wired.stages.operations)
  if !physical_equal(
      @local_inputs.environment_program(snapshots),
      @stages.operations_source(operations),
    ) {
    return Err(ForeignProgram)
  }
  let count = wired.stages.contexts.length()
  if locals.length() != count {
    return Err(StageCount)
  }
  let cost = @local_inputs.program_environment_usage(snapshots)
  if wired.work > max_work ||
    cost.work > max_work - wired.work ||
    wired.text > max_text_bytes ||
    cost.text_bytes > max_text_bytes - wired.text ||
    cost.nodes > max_local_input_nodes {
    return Err(BudgetExceeded)
  }
  let mut work = wired.work + cost.work
  if sourceviews is Some(views) {
    if !physical_equal(
        @source_inputs.source(
          @sourceviews.inputs(@sourceviews.pipeline_resolution(views)),
        ),
        @stages.operations_source(operations),
      ) {
      return Err(ForeignProgram)
    }
    if !physical_equal(
        @sourceviews.pipeline_environment(views),
        @local_inputs.program_environment(snapshots),
      ) {
      return Err(ForeignSourceEnvironment)
    }
    let added = @sourceviews.pipeline_inputs_work(views)
    if added > max_work - work {
      return Err(BudgetExceeded)
    }
    work += added
  }
  let remote = []
  let uses = []
  for i in 0..<count {
    let expected = @stages.operations_stage_at(operations, i).unwrap()
    if !physical_equal(@local_inputs.reconciled_stage(locals[i]), expected) {
      return Err(ForeignStage(i))
    }
    let evidence = @local_inputs.program_environment_stage(snapshots, i).unwrap()
    if !physical_equal(@local_inputs.reconciled_inputs(locals[i]), evidence) {
      return Err(ForeignEvidence(i))
    }
    let partition = @local_inputs.sourceview_inputs(
      @local_inputs.snapshot_inputs(
        @local_inputs.environment_assertions(evidence),
      ),
    )
    match (partition, sourceviews) {
      (Some(_), None) => return Err(MissingSourceViews(i))
      (Some(inputs), Some(views)) =>
        if !physical_equal(
            inputs,
            @sourceviews.inputs(@sourceviews.pipeline_resolution(views)),
          ) {
          return Err(ForeignSourceViews(i))
        }
      (None, Some(views)) =>
        if @sourceviews.pipeline_input_count(views, i).unwrap() != 0 {
          return Err(MissingSourceViews(i))
        }
      (None, None) => ()
    }
    if sourceviews is Some(views) {
      let attached = match
        @sourceviews.attach_pipeline_inputs(views, expected, max_work) {
        Ok(v) => v
        Err(e) => return Err(SourceViewAttachment(i, e))
      }
      let mut added = @sourceviews.pipeline_attachment_work(attached)
      // These exact owners are already retained and charged above/in WiredStages.
      for
        shared in [
          @sourceviews.pipeline_inputs_work(views),
          @stages.collection_work(expected),
        ] {
        if shared > added {
          return Err(InconsistentUsage)
        }
        added -= shared
      }
      if added > max_work - work {
        return Err(BudgetExceeded)
      }
      work += added
      let consumers = match
        @sourceviews.collect_pipeline_uses(
          attached,
          wired.stages.results,
          max_work - work,
        ) {
        Ok(v) => v
        Err(e) => return Err(SourceViewUses(i, e))
      }
      work += @sourceviews.pipeline_uses_work(consumers)
      uses.push(consumers)
      remote.push(attached)
    }
    let mut added = @local_inputs.reconciled_work(locals[i])
    // Both immutable owners are already charged by the retained branches.
    for
      shared in [
        @stages.collection_work(expected),
        @local_inputs.environment_usage(evidence).work,
      ] {
      if shared > added {
        return Err(InconsistentUsage)
      }
      added -= shared
    }
    if work == max_work || added > max_work - work - 1 {
      return Err(BudgetExceeded)
    }
    work += 1 + added
  }
  Ok({
    wired,
    snapshots,
    locals: locals.copy(),
    sourceviews,
    remote,
    uses,
    usage: {
      work,
      text_bytes: wired.text + cost.text_bytes,
      local_input_nodes: cost.nodes,
    },
  })
}

///|
pub fn reconciled_sourceview_uses(
  v : ReconciledContexts,
  stage : Int32,
) -> @sourceviews.PipelineUses? {
  v.uses.get(stage)
}

///|
pub fn reconciled_wiring(v : ReconciledContexts) -> WiredStages {
  v.wired
}

///|
pub fn reconciled_snapshots(
  v : ReconciledContexts,
) -> @local_inputs.ProgramEnvironmentInputs {
  v.snapshots
}

///|
pub fn reconciled_local_at(
  v : ReconciledContexts,
  i : Int32,
) -> @local_inputs.ReconciledAttachment? {
  v.locals.get(i)
}

///|
pub fn reconciled_usage(v : ReconciledContexts) -> InputUsage {
  v.usage
}

///|
pub fn reconciled_sourceviews(
  v : ReconciledContexts,
) -> @sourceviews.PipelineInputs? {
  v.sourceviews
}

///|
pub fn reconciled_sourceview_stage(
  v : ReconciledContexts,
  i : Int32,
) -> @sourceviews.PipelineAttachment? {
  v.remote.get(i)
}
