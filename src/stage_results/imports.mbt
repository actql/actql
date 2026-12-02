///|
#derive(Eq, Debug)
pub(all) enum ImportIssue {
  InvalidLimits
  InvalidStage
  ForeignPipeline
  ForeignResults
  ForeignTableInputs
  ForeignSource
  NotEarlierStage(Int32)
  DuplicateProducer(String)
  MissingProducer(String)
  MissingResult(String, String)
  ForeignInput(String)
  BudgetExceeded
}

///|
struct StagePorts {
  stage : @parameters.CollectedStage
  ports : @results.ResultPorts
  table_inputs : @results.CheckedTableInputs?
}

///|
/// Bind publication to the exact stage source and source-bound pipeline.
pub fn bind_ports(
  stage : @parameters.CollectedStage,
  ports : @results.ResultPorts,
  table_inputs~ : @results.CheckedTableInputs? = None,
) -> Result[StagePorts, ImportIssue] {
  let checked = @results.publication_orders_results(
    @results.checked_publication_orders(@results.ports_orders(ports)),
  )
  if !physical_equal(
      @results.pipeline(checked),
      @collection.pipeline(@parameters.collection(stage)),
    ) {
    return Err(ForeignPipeline)
  }
  let source = @parameters.source(stage)
  let body = @decode.open_object(
    @syntax.stage_body(
      @parameters.stage_at(source, @parameters.stage_index(stage)).unwrap(),
    ),
  ).unwrap()
  let expected = @decode.required(body, "results").unwrap()
  if @decode.tree_index(expected, @results.source(checked)) !=
    @decode.tree_index(expected, expected) {
    return Err(ForeignResults)
  }
  match (@decode.lookup(body, "table_inputs"), table_inputs) {
    (None, None) => ()
    (Some(expected), Some(inputs)) =>
      if !physical_equal(
          @results.table_inputs_pipeline(inputs),
          @results.pipeline(checked),
        ) ||
        @decode.tree_index(expected, @results.table_inputs_source(inputs)) !=
        @decode.tree_index(expected, expected) {
        return Err(ForeignTableInputs)
      }
    _ => return Err(ForeignTableInputs)
  }
  Ok({ stage, ports, table_inputs, })
}

///|
#derive(Eq, Debug)
pub(all) struct ImportLimits {
  max_work : Int32
  max_imports : Int32
  max_text_bytes : Int32
}

///|
struct ResultImport {
  name : String
  producer : StagePorts
  port : @results.ResultPort
}

///|
struct ResultImports {
  source : @parameters.Source
  stage : Int32
  entries : Array[ResultImport]
  work : Int32
  text_bytes : Int32
}

///|
/// Resolve Result imports only. Receipt and ordinary Input admission are separate.
pub fn resolve_imports(
  source : @parameters.Source,
  stage_index : Int32,
  producers : Array[StagePorts],
  limits : ImportLimits,
) -> Result[ResultImports, ImportIssue] {
  let (entries, work, text_bytes) = match
    resolve_result_references(
      source,
      stage_index,
      producers,
      limits,
      owner_stage=fn(owner) { owner.stage },
      lookup=fn(owner, name) { @results.lookup_port(owner.ports, name) },
    ) {
    Err(e) => return Err(e)
    Ok(v) => v
  }
  Ok({
    source,
    stage: stage_index,
    entries: entries.map(fn(entry) {
      let (name, producer, port) = entry
      { name, producer, port, }
    }),
    work,
    text_bytes,
  })
}

///|
// Resolve the same source-bound Result references for publication and static
// topology. The caller supplies an owner-issued output, never an input schema.
fn[P, I] resolve_result_references(
  source : @parameters.Source,
  stage_index : Int32,
  producers : Array[P],
  limits : ImportLimits,
  owner_stage~ : (P) -> @parameters.CollectedStage,
  lookup~ : (P, String) -> I?,
) -> Result[(Array[(String, P, I)], Int32, Int32), ImportIssue] {
  if limits.max_work < 0 || limits.max_imports < 0 || limits.max_text_bytes < 0 {
    return Err(InvalidLimits)
  }
  let stage = match @parameters.stage_at(source, stage_index) {
    None => return Err(InvalidStage)
    Some(v) => v
  }
  let mut work = limits.max_work
  let mut text = limits.max_text_bytes
  let known : Map[String, P] = Map([])
  // Charge before constructing indexes, including unused supplied producers.
  if producers.length() > work {
    return Err(BudgetExceeded)
  }
  work -= producers.length()
  for producer in producers {
    if !physical_equal(@parameters.source(owner_stage(producer)), source) {
      return Err(ForeignSource)
    }
    let index = @parameters.stage_index(owner_stage(producer))
    if index >= stage_index {
      return Err(NotEarlierStage(index))
    }
    let name = @parameters.stage_at(source, index).unwrap().id
    match @scalar.admit_utf8_length(name, text) {
      Err(_) => return Err(BudgetExceeded)
      Ok(n) => text -= n
    }
    if known.contains(name) {
      return Err(DuplicateProducer(name))
    }
    known[name] = producer
  }
  let count = @syntax.import_count(stage)
  if count > work {
    return Err(BudgetExceeded)
  }
  work -= count
  let entries : Array[(String, P, I)] = []
  for i in 0..<count {
    let (name, reference) = @syntax.import_at(stage, i).unwrap()
    match reference {
      @syntax.Receipt(..) => ()
      @syntax.Result(producer~, result~) => {
        if entries.length() >= limits.max_imports {
          return Err(BudgetExceeded)
        }
        for value in [name, producer, result] {
          match @scalar.admit_utf8_length(value, text) {
            Err(_) => return Err(BudgetExceeded)
            Ok(n) => text -= n
          }
        }
        let owner = match known.get(producer) {
          None => return Err(MissingProducer(producer))
          Some(v) => v
        }
        let port = match lookup(owner, result) {
          None => return Err(MissingResult(producer, result))
          Some(v) => v
        }
        entries.push((name, owner, port))
      }
    }
  }
  Ok((entries, limits.max_work - work, limits.max_text_bytes - text))
}

///|
pub fn stage_port_source(value : StagePorts) -> @parameters.CollectedStage {
  value.stage
}

///|
pub fn stage_port_publications(value : StagePorts) -> @results.ResultPorts {
  value.ports
}

///|
/// Private Table declarations are retained by the same exact stage owner, but
/// never enter its public Result port map or ordinary import/export wiring.
pub fn stage_port_table_inputs(
  value : StagePorts,
) -> @results.CheckedTableInputs? {
  value.table_inputs
}

///|
pub fn import_source(value : ResultImports) -> @parameters.Source {
  value.source
}

///|
pub fn import_stage(value : ResultImports) -> Int32 {
  value.stage
}

///|
pub fn import_count(value : ResultImports) -> Int32 {
  value.entries.length()
}

///|
pub fn import_at(value : ResultImports, index : Int32) -> ResultImport? {
  value.entries.get(index)
}

///|
pub fn import_usage(value : ResultImports) -> (Int32, Int32) {
  (value.work, value.text_bytes)
}

///|
pub fn input_name(value : ResultImport) -> String {
  value.name
}

///|
pub fn input_port(value : ResultImport) -> @results.ResultPort {
  value.port
}

///|
pub fn input_stage(value : ResultImport) -> StagePorts {
  value.producer
}

///|
pub fn input_producer(value : ResultImport) -> @pipeline.ProducedInput {
  @results.port_input(value.port)
}

///|
struct AttachedImports {
  imports : ResultImports
  stage : @parameters.CollectedStage
  work : Int32
}

///|
/// Check that every Result import, used or unused, is the exact resolved input
/// of the source-bound consumer. Ordinary and receipt inputs remain separate.
pub fn attach_imports(
  imports : ResultImports,
  stage : @parameters.CollectedStage,
  max_work~ : Int32,
) -> Result[AttachedImports, ImportIssue] {
  match
    check_import_attachment(
      imports.source,
      imports.stage,
      imports.entries,
      imports.work,
      stage,
      max_work,
      entry_name=input_name,
      entry_input=input_producer,
    ) {
    Err(e) => return Err(e)
    Ok(work) => Ok({ imports, stage, work, })
  }
}

///|
fn[T] check_import_attachment(
  source : @parameters.Source,
  index : Int32,
  entries : Array[T],
  prior_work : Int32,
  stage : @parameters.CollectedStage,
  max_work : Int32,
  entry_name~ : (T) -> String,
  entry_input~ : (T) -> @pipeline.ProducedInput,
) -> Result[Int32, ImportIssue] {
  if max_work < 0 {
    return Err(InvalidLimits)
  }
  if !physical_equal(source, @parameters.source(stage)) {
    return Err(ForeignSource)
  }
  if index != @parameters.stage_index(stage) {
    return Err(InvalidStage)
  }
  if prior_work > max_work || entries.length() > max_work - prior_work {
    return Err(BudgetExceeded)
  }
  let pipeline = @collection.pipeline(@parameters.collection(stage))
  for entry in entries {
    let index = match @pipeline.lookup(pipeline, entry_name(entry)) {
      Some(@pipeline.Input(i)) => i
      _ => return Err(ForeignInput(entry_name(entry)))
    }
    match @pipeline.input_producer(pipeline, index) {
      Some(actual) =>
        if !physical_equal(actual, entry_input(entry)) {
          return Err(ForeignInput(entry_name(entry)))
        }
      None => return Err(ForeignInput(entry_name(entry)))
    }
  }
  Ok(prior_work + entries.length())
}

///|
pub fn attached_imports(value : AttachedImports) -> ResultImports {
  value.imports
}

///|
pub fn attached_stage(value : AttachedImports) -> @parameters.CollectedStage {
  value.stage
}

///|
pub fn attached_work(value : AttachedImports) -> Int32 {
  value.work
}
