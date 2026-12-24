///|
/// Trusted Site configuration, never decoded from Program or dispatch input.
/// The checked logical Source must match before its database is opened.
pub(all) struct ResidentSourceConfiguration {
  source_ref : String
  source_contract_cid : String
  physical : ResidentSourcePhysical
  retained_output_root : String?
  database_path : String
  memory_bytes : Int64
  database_schema : String
  table : String
  query_contract_body : String
  evidence_contract_body : String
  fragment_contract_body : String
  ledger : @resources.LedgerLimits
}

///|
pub type ResidentQueryReceiveLimits = @duckdb_host.ClientQueryReceiveLimits

///|
/// The holder's selected Source and the Query bounds from that installation.
pub(all) struct ResidentQuerySource {
  configuration : ResidentSourceConfiguration
  receive : ResidentQueryReceiveLimits
}

///|
pub(all) enum ResidentSourcePhysical {
  Native(@duckdb_native.NativeSourceOperations)
  Cooperative(ResidentCooperativeSourceRead)
}

///|
pub fn native_resident_source_physical(
  library : @duckdb.Library,
) -> ResidentSourcePhysical {
  Native(@duckdb_native.native_source_operations(library))
}

///|
pub(all) enum ResidentSourceIssue {
  UnsupportedSource
  SourceInstallationMissing
  SourceInstallationInvalid
  ForeignInput
  Query(@local.ClientLocalQueryIssue)
  Acquisition(@duckdb_host.ClientDuckDBAcquisitionIssue)
  Binding(@duckdb_native.NativeReadOnlySourceIssue)
  Task(@host.ClientTaskDispatchIssue)
  Fragment(@host.ClientTaskFragmentIssue)
  Inventory(@publication.PublicationInventoryIssue)
  Standard(@output.NativeRemoteStandardHostIssue)
}

///|
/// Prepare the acquisition requirement from the same checked Effect owner.
/// Trusted Site identity is checked before selection or physical I/O. This
/// grants neither Source read authority nor Effect approval; the executor must
/// still recheck current authority/lifetime and hold its exclusive start claim.
pub fn prepare_resident_effect_source_requirement(
  prepared : @host.PreparedClientEffectComputation,
  task : Int32,
  source_index : Int32,
  installed_contracts : @local.ClientInstalledSequenceContracts,
  values_body : String,
  fragment_body : String?,
  source_ref : String,
  source_contract_cid : String,
  max_rows~ : Int32,
) -> Result[@planning.QueryRequirement, ResidentSourceIssue] {
  let requirement = match
    @local.prepare_effect_local_query_requirement(
      prepared,
      task,
      source_index,
      installed_contracts,
      values_body,
      fragment_body,
      None,
      registered_rows=Some({ source_ref, max_rows, }),
    ) {
    Ok(value) => value
    // The registered bound rejects a foreign ref before a requirement exists.
    // Check the original occurrence to preserve the dispatch refusal type.
    Err(@local.Sequences) if @host.prepare_client_effect_query_acquisition(
        prepared, task, source_index,
      )
      is Ok(query) &&
      @planning.query_acquisition_source_evidence_facts(query) is Some(facts) &&
      facts.source_ref != source_ref => return Err(ForeignInput)
    Err(issue) => return Err(Query(issue))
  }
  match
    require_resident_source_identity(
      requirement, source_ref, source_contract_cid,
    ) {
    Ok(_) => Ok(requirement)
    Err(issue) => Err(issue)
  }
}

///|
fn require_resident_source_identity(
  requirement : @planning.QueryRequirement,
  source_ref : String,
  source_contract_cid : String,
) -> Result[Unit, ResidentSourceIssue] {
  guard @planning.query_requirement_source_evidence_facts(requirement)
    is Some(facts) else {
    return Err(UnsupportedSource)
  }
  let values = @planning.query_source_evidence_fact_values(facts)
  if values[0] != source_ref || values[1] != source_contract_cid {
    return Err(ForeignInput)
  }
  Ok(())
}

///|
/// The role comes from the original checked graph, not a transport-selected
/// task count or a fabricated producer Result definition.
priv enum ResidentSourceDispatchRole {
  PublicSourceResult
  InternalSourceProducer
}

///|
priv struct ResidentSourceDispatch {
  role : ResidentSourceDispatchRole
  definition_cid : String
  result_definition_cid : String?
  task_key : String
  task : Int32
  projection : @strategy.CheckedDAG
}

///|
fn resident_source_dispatch_role(
  materials : @host.ClientRunMaterials,
  request : @remote.DispatchRequest,
) -> Result[ResidentSourceDispatchRole, ResidentSourceIssue] {
  guard materials.compilation is @host.Tasks(compilation) else {
    return Err(UnsupportedSource)
  }
  bind_resident_source_dispatch(materials, compilation, request).map(bound => {
    bound.role
  })
}

///|
fn bind_resident_source_dispatch(
  materials : @host.ClientRunMaterials,
  compilation : @host.ClientTaskCompilation,
  request : @remote.DispatchRequest,
) -> Result[ResidentSourceDispatch, ResidentSourceIssue] {
  let prepared = materials.prepared
  let graph = @host.prepared_client_graph(prepared)
  let (definition, task_key) = @remote.dispatch_request_task_scope(request)
  guard @host.bind_client_task_run(
      prepared,
      compilation,
      materials.admission,
      materials.run_definition,
    )
    is Ok(run) else {
    return Err(UnsupportedSource)
  }
  guard definition == run.run_definition_cid &&
    resident_prepared_task_index(prepared, task_key) is Some(task) else {
    return Err(ForeignInput)
  }
  let projection = match
    @strategy.prepare_source_acquisition_task_projection(graph, task) {
    Ok(value) => value
    Err(_) => return Err(UnsupportedSource)
  }
  let result_definition_cid = match
    resident_single_task_result_definition(prepared, task) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  // A dispatch currently installs one output owner. It cannot publish and
  // retain the same acquisition for another task under two release lifetimes.
  if result_definition_cid is Some(_) {
    for index in 0..<@strategy.graph_data_count(graph) {
      if @strategy.graph_data_at(graph, index) is Some(edge) &&
        @strategy.data_edge_producer(edge) == task {
        return Err(UnsupportedSource)
      }
    }
  }
  Ok({
    role: if result_definition_cid is Some(_) {
      PublicSourceResult
    } else {
      InternalSourceProducer
    },
    definition_cid: run.run_definition_cid,
    result_definition_cid,
    task_key,
    task,
    projection,
  })
}

///|
fn admit_resident_acquisition_binding(
  prepared : @host.PreparedClientProgram,
  task : Int32,
  request : @remote.DispatchRequest,
  binding : @remote.RemoteInputBinding,
) -> Result[@host.ClientAcquisitionTaskInput, ResidentSourceIssue] {
  let input = match
    @host.prepare_client_acquisition_task_input(prepared, task) {
    Ok(value) => value
    Err(issue) => return Err(Task(issue))
  }
  if @remote.remote_input_binding_body(binding) !=
    @remote.remote_input_binding_body(input.binding) ||
    !@remote.remote_input_binding_matches_dispatch(binding, request) {
    return Err(ForeignInput)
  }
  Ok(input)
}

///|
fn install_resident_source_executor(
  materials : @host.ClientRunMaterials,
  compilation : @host.ClientTaskCompilation,
  binding : @remote.RemoteInputBinding,
  request : @remote.DispatchRequest,
  execution : ResidentExecution,
  current_time : () -> String,
  observe? : (ResidentSourceComputeEvent) -> Bool,
) -> Result[
  (@output.NativeRemoteStandardTaskExecutor, String?),
  ResidentSourceIssue,
] {
  bind_resident_source_dispatch(materials, compilation, request).bind(bound => {
    install_bound_resident_acquisition_task_executor(
      materials.prepared,
      bound,
      binding,
      request,
      execution,
      current_time,
      observe,
    ).map(executor => (executor, bound.result_definition_cid))
  })
}

///|
/// Install the checked acquisition task through the existing Runtime. Its
/// internal output can feed a dependent task without inventing a public Result,
/// executing the consumer, or opening the configured Source at installation.
pub fn install_resident_acquisition_task_executor(
  materials : @host.ClientRunMaterials,
  compilation : @host.ClientTaskCompilation,
  binding : @remote.RemoteInputBinding,
  request : @remote.DispatchRequest,
  execution : ResidentExecution,
  current_time : () -> String,
  observe? : (ResidentSourceComputeEvent) -> Bool,
) -> Result[@output.NativeRemoteStandardTaskExecutor, ResidentSourceIssue] {
  bind_resident_source_dispatch(materials, compilation, request).bind(bound => {
    install_bound_resident_acquisition_task_executor(
      materials.prepared,
      bound,
      binding,
      request,
      execution,
      current_time,
      observe,
    )
  })
}

///|
fn install_bound_resident_acquisition_task_executor(
  prepared : @host.PreparedClientProgram,
  bound : ResidentSourceDispatch,
  binding : @remote.RemoteInputBinding,
  request : @remote.DispatchRequest,
  execution : ResidentExecution,
  current_time : () -> String,
  observe : ((ResidentSourceComputeEvent) -> Bool)?,
) -> Result[@output.NativeRemoteStandardTaskExecutor, ResidentSourceIssue] {
  guard execution.source is Some({ configuration: source, receive, }) else {
    return Err(UnsupportedSource)
  }
  let graph = @host.prepared_client_graph(prepared)
  // A dependent consumer must not rely on a process-local capture surviving
  // holder recreation. This is trusted Site configuration, not Run materials.
  if bound.role is InternalSourceProducer && source.retained_output_root is None {
    return Err(UnsupportedSource)
  }
  let output_storage = source.retained_output_root.map(root => {
    () => {
      @retained_file.begin_native_retained_task_file(
        root,
        @remote.dispatch_request_identity(request)[7:].to_owned(),
        execution.limits.output.max_retained_bytes,
      ).map_err(_ => "source-output-storage")
    }
  })
  let input = match
    admit_resident_acquisition_binding(prepared, bound.task, request, binding) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard input.source_ref == source.source_ref &&
    input.source_contract_cid == source.source_contract_cid else {
    return Err(ForeignInput)
  }
  let requirement = match
    @local.prepare_local_query_requirement(
      prepared,
      input.stage,
      input.source_index,
      execution.installed_contracts,
      execution.values_body,
      Some(source.fragment_contract_body),
      None,
      registered_rows=Some({
        source_ref: source.source_ref,
        max_rows: receive.max_rows,
      }),
    ) {
    Ok(value) => value
    Err(issue) => return Err(Query(issue))
  }
  let setup = match
    @duckdb_host.prepare_client_duckdb_acquisition(
      requirement,
      source.database_schema,
      source.table,
      source.query_contract_body,
      source.evidence_contract_body,
      receive~,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Acquisition(issue))
  }
  let configured = @duckdb_host.configured_native_host_source(setup)
  if configured != (source.source_ref, source.source_contract_cid) {
    return Err(ForeignInput)
  }
  let physical = match
    @duckdb_native.prepare_native_read_only_source_binding(
      setup,
      source.database_path,
      source.memory_bytes,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Binding(issue))
  }
  guard @duckdb_host.prepare_native_source_evidence_context(requirement)
    is Ok(context) &&
    @planning.query_requirement_source_evidence_facts(requirement)
    is Some(facts) else {
    return Err(UnsupportedSource)
  }
  let fact_values = @planning.query_source_evidence_fact_values(facts)
  let policy = fact_values[3]
  let authority = @remote.dispatch_request_journal_key(request)[0]
  let failure = fn(code : String, cleanup : () -> Bool) {
    @output.prepare_native_remote_standard_input_failure(code, cleanup).unwrap()
  }
  // Only the common runtime calls this factory, after admission, lifetime
  // recheck, exclusive start claim and the single executor-entry observation.
  let factory = match
    @output.register_native_remote_standard_dispatch_run_factory(
      request,
      binding,
      () => {
        let ledger = match @resources.create_ledger(source.ledger) {
          Ok(value) => value
          Err(_) => return Err(failure("source-retention", () => true))
        }
        let captured = match
          @strategy.open_multi_captured_dag(
            bound.projection,
            [],
            ledger,
            pending_acquisitions=true,
          ) {
          Ok(value) => value
          Err(_) => return Err(failure("source-retention", () => true))
        }
        let discard_with = (release : () -> Bool) => {
          () => {
            @strategy.stop_captured_dag(captured)
            release()
          }
        }
        let discard_unopened = discard_with(() => true)
        guard @strategy.next_captured_task(captured) is Some(task) else {
          return Err(failure("source-retention", discard_unopened))
        }
        if observe is Some(record) && !record(AcquisitionEntered) {
          return Err(failure("source-open", discard_unopened))
        }
        let started = current_time()
        guard source.physical is Native(operations) else {
          return Err(failure("source-open", discard_unopened))
        }
        let (capture, completed, release) = match
          read_resident_native_source(
            operations,
            physical,
            setup,
            @remote.dispatch_request_identity(request),
            current_time,
          ) {
          Ok(value) => value
          Err((issue, release)) => {
            let code = match issue {
              Acquisition(_) => "source-open"
              Execution(_) => "source-acquire"
              _ => "source-capture"
            }
            return Err(failure(code, discard_with(release)))
          }
        }
        let close = release
        let discard = discard_with(close)
        guard @duckdb_host.native_host_source_capture_source(capture)
          is Ok(captured_source) else {
          return Err(failure("source-capture", discard))
        }
        if observe is Some(record) && !record(ProducerCaptured) {
          return Err(failure("source-capture", discard))
        }
        // The public Result may reorder/project the underlying Source.
        // Only an internal task exports the exact Source rows as its output.
        let public_identity = if bound.role is PublicSourceResult {
          let limits = execution.limits.output.output_export
          guard @query.identify_captured_source_relation(
              captured_source,
              limits.max_rows,
              limits.values,
              limits.payload_wire,
              limits.logical_wire,
              limits.schema,
              limits.max_batch_bytes,
            )
            is Ok(identity) else {
            return Err(failure("source-observation", discard))
          }
          Some(identity)
        } else {
          None
        }
        // The enclosing Site operation already reserves the dispatch budget.
        // Keep that lifetime through the output owner instead of reserving it
        // again as though this were an installed Local Source.
        if @strategy.complete_borrowed_captured_acquisition(
            captured, task, captured_source,
          )
          is Err(_) {
          return Err(failure("source-retention", discard))
        }
        let observation = Some(fn(
          dispatch : @remote.DispatchRequest,
          output : @host.PublicationOutputExport,
        ) -> Result[@remote.RemoteSourceObservation, String] {
          let identity = match public_identity {
            Some(original) => original
            None => {
              guard output.captured_source_identity(captured_source)
                is Ok(original) else {
                return Err("source-observation")
              }
              original
            }
          }
          guard @host.issue_captured_source_input_logical(
              graph,
              captured_source,
              identity,
              requirement,
              task=bound.task,
            )
            is Ok(logical) &&
            @duckdb_host.issue_native_host_source_evidence(
              capture, context, identity, logical, authority, policy, completed,
            )
            is Ok(evidence) else {
            return Err("source-observation")
          }
          @remote.prepare_remote_source_observation(
            dispatch,
            bound.task,
            evidence,
            logical,
            started,
            completed,
          ).map_err(_ => "source-observation-rejected")
        })
        // A public Source Result still needs its checked Result projection.
        // A producer feeding another task exports its exact internal task port.
        let owned = if bound.role is PublicSourceResult {
          @output.prepare_native_remote_standard_acquired_run_owner(
            captured,
            0,
            close,
            source_observation=observation,
            output_storage~,
          )
        } else {
          @output.prepare_native_remote_standard_acquired_task_owner(
            captured,
            task,
            captured_source,
            close,
            source_observation=observation,
            output_storage~,
          )
        }
        match owned {
          Ok(value) => Ok(value)
          Err(_) => Err(failure("source-owner", discard))
        }
      },
    ) {
    Ok(value) => value
    Err(issue) => return Err(Standard(issue))
  }
  match
    @output.install_native_remote_standard_bound_task_executor(
      bound.definition_cid,
      bound.task_key,
      bound.task,
      factory,
      execution.limits.output,
    ) {
    Ok(executor) => Ok(executor)
    Err(issue) => Err(Standard(issue))
  }
}
