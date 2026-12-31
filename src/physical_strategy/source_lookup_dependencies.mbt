///|
#derive(Eq, Hash)
priv enum SourceDependencySite {
  SourceInputAt(Int32, Int32)
  SourceStepAt(Int32, Int32)
}

///|
/// A declaration ordinal is distinct from a pipeline input position. A Lookup
/// additionally belongs to the specific Join that owns its right access.
#derive(Eq, Hash)
priv enum SourceDecisionSite {
  DirectDeclarationAt(Int32, Int32)
  LookupJoinAt(Int32, Int32)
}

///|
fn bind_source_lookup_dependencies(
  graph : CheckedDAG,
  entries : Array[SourceDecision],
  by_direct : FixedArray[Int32],
  work : Ref[Int32],
) -> Result[Map[Int32, Array[Int32]], SourceDecisionIssue] raise CarrierWorkStop {
  let result = Map([])
  let indexed : Map[SourceDecisionSite, Int32] = Map([])
  guard index_lookup_result_edges(graph, work) is Some(result_inputs) else {
    return Err(ForeignLookupResultEdge)
  }
  for index, entry in entries {
    carrier_work(work)
    let subject = @checked.source_execution_subject(entry.original)
    let site = match entry.delivery {
      Lookup(_, binding, _) =>
        LookupJoinAt(subject.stage, @acquisition.keyed_join_step(binding.join))
      Completed(_, _) | Supply(_) | OrderedCandidate(_) =>
        DirectDeclarationAt(subject.stage, subject.input)
    }
    if indexed.contains(site) {
      return Err(ForeignSourceDecision(index))
    }
    indexed[site] = index
  }
  for index, entry in entries {
    carrier_work(work)
    guard entry.delivery is Lookup(_, binding, _) else { continue }
    let initial = source_dependency_site(
      binding.stage,
      @acquisition.keyed_join_left(binding.join),
    )
    match
      trace_source_lookup_left(
        graph, entries, indexed, result_inputs, initial, work,
      ) {
      Ok(dependencies) => {
        let ordered = Array(capacity=dependencies.length())
        // Trace order is incidental. The retained left set uses the same
        // Direct inventory order as the original captured input lists.
        for direct in by_direct {
          carrier_work(work)
          if dependencies.contains(direct) {
            ordered.push(direct)
          }
        }
        result[index] = ordered
      }
      Err(ForeignLookupLineage) => return Err(ForeignLookupLeft(index))
      Err(PrecedingLookup) => return Err(UnsupportedLookupDependency(index))
    }
  }
  Ok(result)
}

///|
/// The splitter can copy an original imported input edge to several consumer
/// Tasks. Index the checked producer Stage and Result port of that input once.
fn index_lookup_result_edges(
  graph : CheckedDAG,
  work : Ref[Int32],
) -> Map[SourceDependencySite, SourceDependencySite]? raise CarrierWorkStop {
  carrier_work(work, amount=graph.owners.length())
  let task_units = Array::make(graph.owners.length(), -1)
  for unit, tasks in graph.stage_tasks {
    carrier_work(work, amount=tasks.length())
    for task in tasks {
      task_units[task] = unit
    }
  }
  let imports = Map([])
  for edge in graph.data {
    carrier_work(work)
    guard edge.source_input is Some(input) else { continue }
    let unit = task_units[edge.consumer]
    let site = SourceInputAt(unit, input)
    if imports.contains(site) {
      continue
    }
    match checked_graph_result_input_port(graph, edge, unit) {
      Ok(Some(port)) =>
        imports[site] = source_dependency_site(
          task_units[edge.producer],
          @ports.port_target(port),
        )
      Ok(None) => ()
      Err(_) => return None
    }
  }
  Some(imports)
}

///|
/// Size one temporary walk by the authored sites and edges. Earlier Lookup
/// walks keep only their ordinals, never their visited sets or stacks.
fn source_lookup_trace_extent(
  graph : CheckedDAG,
  lookups : Int64,
) -> (Int64, Int64) {
  if lookups == 0L {
    return (0L, 0L)
  }
  let mut sites = 0L
  let mut edges = 0L
  for stage in 0..<@checked.unit_count(graph.program) {
    let pipeline = @checked.unit_pipeline(graph.program, stage).unwrap()
    let steps = @pipeline.step_count(pipeline)
    let inputs = @pipeline.input_count(pipeline).to_int64()
    sites += inputs + steps.to_int64()
    // Each imported input has at most one original producer target.
    edges += inputs
    for index in 0..<steps {
      edges += @pipeline.input_occurrence_count(
        @pipeline.step_at(pipeline, index).unwrap(),
      ).to_int64()
    }
  }
  (sites, edges)
}

///|
fn source_dependency_site(
  stage : Int32,
  target : @pipeline.Target,
) -> SourceDependencySite {
  match target {
    @pipeline.Input(input) => SourceInputAt(stage, input)
    @pipeline.Step(step) => SourceStepAt(stage, step)
  }
}

///|
priv enum SourceLookupTraceIssue {
  ForeignLookupLineage
  PrecedingLookup
}

///|
/// Trace the checked left target before any execution. No other target in the
/// receiving Task or later stage can cause a physical acquisition to start.
fn trace_source_lookup_left(
  graph : CheckedDAG,
  entries : Array[SourceDecision],
  indexed : Map[SourceDecisionSite, Int32],
  imports : Map[SourceDependencySite, SourceDependencySite],
  initial : SourceDependencySite,
  work : Ref[Int32],
) -> Result[Map[Int32, Unit], SourceLookupTraceIssue] raise CarrierWorkStop {
  let pending = [initial]
  let seen : Map[SourceDependencySite, Unit] = Map([])
  let dependencies : Map[Int32, Unit] = Map([])
  while pending.pop() is Some(site) {
    carrier_work(work)
    if seen.contains(site) {
      continue
    }
    seen[site] = ()
    match site {
      SourceInputAt(stage, input) => {
        guard @checked.unit_input_completeness(graph.program, stage, input)
          is Some(original) else {
          return Err(ForeignLookupLineage)
        }
        match original.binding {
          @checked.Local(_) => ()
          @checked.Source(check) => {
            let subject = @checked.source_execution_subject(check)
            guard indexed.get(DirectDeclarationAt(stage, subject.input))
              is Some(entry) &&
              physical_equal(entries[entry].original, check) else {
              return Err(ForeignLookupLineage)
            }
            dependencies[entry] = ()
          }
          @checked.Imported(_, _) => {
            guard imports.get(site) is Some(producer) else {
              return Err(ForeignLookupLineage)
            }
            pending.push(producer)
          }
        }
      }
      SourceStepAt(stage, step) => {
        guard @checked.unit_pipeline(graph.program, stage) is Some(pipeline) &&
          @pipeline.step_at(pipeline, step) is Some(original) else {
          return Err(ForeignLookupLineage)
        }
        // The current Reader only supports materialized Direct ancestors.
        // A Lookup's output would require executing that Lookup first.
        if indexed.contains(LookupJoinAt(stage, step)) {
          return Err(PrecedingLookup)
        }
        for i in 0..<@pipeline.input_occurrence_count(original) {
          carrier_work(work)
          let input = @pipeline.input_occurrence_at(original, i).unwrap()
          pending.push(source_dependency_site(stage, input.target))
        }
      }
    }
  }
  Ok(dependencies)
}
