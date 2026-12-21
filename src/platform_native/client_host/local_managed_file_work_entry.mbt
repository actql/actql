///|
pub enum NativeLocalFileWorkPreparationIssue {
  Unavailable
  ReadCapacity
  ReadPlacement
  Read(@arena.InstalledArenaOriginalReadIssue)
  WorkCapacity
  Generation
  EntryUnavailable
  Entry(NativeClientRelationFileWorkFailure)
}

///|
pub fn[Failure] NativeLocalHostConnection::prepare_managed_file_work_entry(
  self : Self,
  operation : NativeLocalStoreOperation,
  principal : String,
  connection : String,
  request : @host.ClientRequestIdentity,
  prepared : @host.PreparedClientProgram,
  compiled : @host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  managed : @local.ClientInstalledManagedRun,
  publisher : NativeLocalPublisherBinding,
  sources : NativeLocalManagedFileSources,
  file : NativeLocalFileRun,
  with_work : (() -> Result[Unit, @arena.InstalledArenaRetainedExecutionIssue]) -> Result[
    Unit,
    Failure,
  ],
  refuse : (NativeLocalFileWorkPreparationIssue) -> Failure,
) -> Result[(NativeClientRelationFileWorkEntry, Array[String]), Failure] {
  let receiver = operation.receiver
  guard !file.has_entry() &&
    !file.has_work() &&
    receiver.original is Some(original) &&
    receiver.domain is StoreBusinessDomain(execution) &&
    @local.installed_managed_file_work_graph(
      managed, prepared, request, compiled, definition,
    )
    is Some(graph) else {
    return Err(refuse(Unavailable))
  }
  guard (match sources {
      Query(sources) =>
        native_relation_files_entry_read_capacity(sources, graph)
      WholeSet(sources) =>
        native_relation_whole_files_entry_read_capacity(
          sources,
          graph,
          model=@host.client_compiled_run_has_infers(compiled),
          terminal=@host.client_compiled_run_serialization(compiled) is Some(_),
        )
    })
    is Some(read_capacity) else {
    return Err(refuse(ReadCapacity))
  }
  let result_count = @strategy.graph_result_count(graph)
  guard local_file_generation_capacity(result_count)
    is Some(generation_capacity) &&
    @execution.checked_preparation_add_product(
      @execution.execution_capacity_retained_bytes(read_capacity),
      generation_capacity,
      1L,
    )
    is Some(r) &&
    @execution.checked_preparation_add_product(
      @execution.execution_capacity_execution_bytes(read_capacity),
      generation_capacity,
      1L,
    )
    is Some(e) else {
    return Err(refuse(ReadCapacity))
  }
  let source_count = match sources {
    Query(sources) => sources.length()
    WholeSet(sources) => sources.length()
  }
  guard native_relation_file_entries_read_raw_bytes(
      Int32::max(source_count, result_count),
    )
    is Some(raw) else {
    return Err(refuse(ReadPlacement))
  }
  // Attach backing to the original Read before constructing its File entry.
  match
    original.host.prepare_domain_original_read_construction(
      original.read,
      r,
      e,
      raw,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(refuse(Read(issue)))
  }
  guard (match sources {
      Query(sources) =>
        native_relation_files_work_control_capacity(sources, graph)
      WholeSet(sources) =>
        native_relation_whole_files_work_control_capacity(
          sources,
          graph,
          model=@host.client_compiled_run_has_infers(compiled),
          terminal=@host.client_compiled_run_serialization(compiled) is Some(_),
        )
    })
    is Some(work_capacity) else {
    return Err(refuse(WorkCapacity))
  }
  guard @local.installed_managed_preparation_admission_original(
      managed, prepared, request,
    )
    is Some(admission) else {
    return Err(refuse(Unavailable))
  }
  let retained = @execution.execution_capacity_retained_bytes(work_capacity)
  let working = @execution.execution_capacity_execution_bytes(work_capacity)
  match
    with_work(() => {
      original.host.prepare_domain_nonmodel_prepared_work_backing(
        execution, admission, prepared, retained, working,
      )
    }) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  // The same publisher samples once per checked Result while the Read is
  // still entered. The vector outlives this phase and remains charged above.
  let generations : Array[String] = []
  for _ in 0..<result_count {
    guard publisher.sample_original_generation_cid() is Ok(generation) else {
      return Err(refuse(Generation))
    }
    generations.push(generation)
  }
  guard (match sources {
      Query(sources) =>
        self.prepare_original_managed_relation_files_work_entry(
          operation,
          principal,
          connection,
          request,
          prepared,
          compiled,
          definition,
          managed,
          sources,
          publisher=Some(publisher),
        )
      WholeSet(sources) =>
        self.prepare_original_managed_whole_relation_files_work_entry(
          operation,
          principal,
          connection,
          request,
          prepared,
          compiled,
          definition,
          managed,
          sources,
          publisher=Some(publisher),
        )
    })
    is Some(outcome) else {
    return Err(refuse(EntryUnavailable))
  }
  match outcome {
    Ok(entry) => {
      file.entry = Some(entry)
      Ok((entry, generations))
    }
    Err(failure) => {
      if !failure.close() {
        file.retain_work(Err(failure))
      }
      Err(refuse(Entry(failure)))
    }
  }
}

///|
// The generation vector and every CID survive the original Read. The existing
// Read routing inventory covers the publisher callback; add its per-call
// wrappers, the fixed SHA state/block/schedule and the nonce and digest buffers.
// Account for each sample before any new string or growing vector is built.
fn local_file_generation_capacity(count : Int32) -> Int64? {
  if count <= 0 {
    return None
  }
  let count = count.to_int64()
  guard @execution.preparation_array_representation(1L, count, true)
    is Some(array) &&
    @execution.preparation_representation_cost(array) is Some(vector) &&
    @execution.preparation_representation_cost({
      record_headers: 40L,
      reference_slots: 64L,
      scalar_words: 120L,
      owned_utf16_units: 200L,
      owned_wire_bytes: 320L,
    })
    is Some(sample) else {
    return None
  }
  @execution.checked_preparation_add_product(vector, count, sample)
}
