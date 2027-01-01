///|
#export_name("cooperativeJoinSourcesFixture")
pub fn cooperative_join_sources_fixture(
  environment_wire : String,
  environment_cid : String,
  program_wire : String,
  registry_wire : String,
  values_wire : String,
  fragment_wire : String,
  query_wire : String,
  evidence_wire : String,
  left_path : String,
  right_path : String,
  allow_right : Bool,
  native_ms : Int64,
  current : () -> Bool,
  left_read : @node_source.NodeCooperativeSourceRead,
  right_read : @node_source.NodeCooperativeSourceRead,
  compute : @node_source.NodeCooperativeCompute,
  left_planning_wire : String,
  observe_release : (() -> @js_async.Promise[Bool])?,
  source_current : (() -> Bool)?,
  stop_task : Int32,
) -> @js_async.Promise[String] {
  @js_async.Promise::from_async(() => {
    let environment = @publication_host.admit_client_check_environment(
      environment_wire,
      environment_cid,
      { text_time: false, veca: false, },
      { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
    ).unwrap()
    let prepared = @publication_host.prepare_effect_free_client_program(
      program_wire,
      Json,
      environment,
      None,
      @publication_host.client_standard_program_preparation_limits(),
    ).unwrap()
    let source : @resident_host.ResidentSourceConfiguration = {
      source_ref: "connector://crm/main/r#v",
      source_contract_cid: "sha256:ffa240d28d8b7253cd0f9750544576ab92aac05eee6ee95626210b41978e5eb3",
      physical: @resident_host.Cooperative(
        @node_source.node_cooperative_source_read(left_read),
      ),
      retained_output_root: None,
      database_path: left_path,
      memory_bytes: 134217728L,
      database_schema: "main",
      table: "records",
      query_contract_body: query_wire,
      evidence_contract_body: evidence_wire,
      fragment_contract_body: fragment_wire,
      ledger: {
        planning_work: 10000,
        attempts: 10,
        holdings: 10,
        transfer_bytes: 1000000L,
        retained_bytes: 1073741824L,
        execution_bytes: 1073741824L,
      },
    }
    let right = {
      ..source,
      source_ref: "connector://crm/right/r#v",
      source_contract_cid: "sha256:3e9acc1b4279fc56faba3fd1fd060d15305bb0c2f3e4e1bd2de827e4991e6246",
      physical: @resident_host.Cooperative(
        @node_source.node_cooperative_source_read(right_read),
      ),
      database_path: right_path,
    }
    let graph = @publication_host.prepared_client_graph(prepared)
    let count = @strategy.graph_task_count(graph)
    let dispatch = {
      ..fixture_example_dispatch_limits(),
      join_validation: { max_rows: 100, max_work: 1000, max_entries: 1000, },
    }
    let query_receive = @acquisition_host.ClientQueryReceiveLimits::from_source(
      dispatch.capacity.max_rows,
      dispatch.native.physical,
      dispatch.transport,
      dispatch.native.retention,
    )
    let installation : @resident_host.ResidentSourceComputeConfiguration = {
      source,
      installed_contracts: @local_host.prepare_installed_sequence_contracts(
        registry_wire,
        values_wire,
        Some(fragment_wire),
        None,
      ).unwrap(),
      values_body: values_wire,
      dispatch,
      query_receive,
      estimates: fixture_costed_profiles(count - 2, native_ms),
      search: {
        max_offers: 100,
        max_strategies: 100,
        max_work: 10000,
        max_revisions: 10,
      },
      imports: {
        max_rows: 100,
        max_cells: 1000,
        max_parameters: 10,
        max_sql_bytes: 10000,
        max_batch_rows: 100,
      },
      transfer_bytes: 100000L,
      execution_bytes: 134217728L,
      retained: None,
    }
    let selected = @resident_host.prepare_resident_source_occurrences(
      prepared,
      [right, source],
      value => (value.source_ref, value.source_contract_cid),
      value => value.fragment_contract_body,
      installation.installed_contracts,
      values_wire,
      AdoptedRows(query_receive.max_rows),
    ).unwrap()
    let bound = selected.map(selection => {
      let (task, source, requirement) = selection
      let profile : @acquisition_host.ClientInstalledDuckDBProfile = {
        database_schema: source.database_schema,
        table: source.table,
        query_contract_body: query_wire,
        evidence_contract_body: evidence_wire,
      }
      let planning = if source.source_ref == "connector://crm/main/r#v" &&
        left_planning_wire != "" {
        Some(
          (
            source.database_path,
            @acquisition_host.check_installed_duckdb_planning(
              @json.parse(left_planning_wire),
            ).unwrap(),
          ),
        )
      } else {
        None
      }
      let chosen = @acquisition_host.prepare_client_resident_duckdb_acquisition(
        requirement,
        profile,
        installed_planning?=planning,
        receive=query_receive,
      ).unwrap()
      let quote = @acquisition_host.configured_capture_capacity(chosen).unwrap()
      let capacity = @local_host.installed_selected_query_capture_capacity(
        requirement,
        quote.retained_bytes,
        quote.execution_bytes,
        chosen.query_placement().unwrap(),
      ).unwrap()
      let physical = @resident_host.prepare_resident_catalog_query(
        task, source, requirement, capacity, chosen,
      ).unwrap()
      (capacity, physical)
    })
    let captures = bound.map(item => item.0)
    let catalog_sources = bound.map(item => item.1)
    let request = @publication_host.prepare_source_free_client_request_identity(
      prepared,
      "sha256:" + "a".repeat(64),
      "two-local-duckdb-sources",
    ).unwrap()
    let plan = @local_host.prepare_installed_managed_capture_plan(
      prepared,
      request,
      captures,
      selected.map(_ => 0L),
      selected.map(selection => selection.1.memory_bytes),
      installation.installed_contracts,
      values_wire,
      Some(fragment_wire),
      None,
      retained_output=false,
      provider_factory=_ => [],
    ).unwrap()
    let inputs = @resident_host.prepare_resident_source_inputs(
      prepared,
      installation,
      [right, source],
      plan~,
      catalog_sources~,
    ).unwrap()
    let source_authorized = source_current.unwrap_or(() => true)
    let owner = @resident_host.open_resident_source_compute(
      prepared,
      installation,
      "two-local-duckdb-sources",
      inputs~,
      authorize_source=reference => {
        (allow_right || reference != right.source_ref) && source_authorized()
      },
      pending_acquisitions=true,
    ).unwrap()
    let run = owner.execution_graph()
    let first_compute = @strategy.captured_compute_first_task(run)
    let physical_compute = @node_source.node_cooperative_compute(compute)
    let failure : Ref[(Int32, @resident_host.ResidentSourceComputeIssue)?] = Ref(
      None,
    )
    let failed_acquisition_holdings : Ref[(Int64, Int64)?] = Ref(None)
    let attempts_before_compute = Ref(0)
    let holdings_before_compute : Ref[(Int32, Int64)?] = Ref(None)
    let active = Ref(-1)
    let requested_stop = Ref(false)
    let retain_failure = (task, issue) => {
      failure.val = Some((task, issue))
      @local_host.Fenced
    }
    let scope = @local_host.open_local_cooperative_task_scope(
      run,
      () => true,
      index => {
        let task = @strategy.graph_task_original_index(graph, index).unwrap()
        let result = match owner.prepare_acquisition(index) {
          Ok(operation) => {
            let held_before = owner.usage().held_bytes
            let acquired = operation.acquire_cooperative()
            let completed = owner.complete_acquisition(index, acquired)
            if completed
              is Err(CooperativeAcquisition(TransportFailure(Observed(_)))) {
              failed_acquisition_holdings.val = Some(
                (held_before, owner.usage().held_bytes),
              )
            }
            completed
          }
          Err(issue) => Err(issue)
        }
        result.map_err(issue => retain_failure(task, issue))
      },
      () => (),
      () => owner.close(),
      prepare_advance=index => {
        if index < first_compute {
          return Ok(None)
        }
        let task = @strategy.graph_task_original_index(graph, index).unwrap()
        let usage = owner.usage()
        attempts_before_compute.val = usage.attempts
        holdings_before_compute.val = Some((usage.holdings, usage.held_bytes))
        active.val = task
        owner
        .prepare_task_cooperative(task, Some(physical_compute), current, issue => {
          retain_failure(task, issue)
        })
        .map(value => Some(value))
      },
    )
    let authorize : async (Int32) -> Result[Unit, Unit] noraise = _ => Ok(())
    if @local_host.drive_scheduled_local_task_execution(
        scope,
        if stop_task >= 0 {
          1
        } else {
          1024
        },
        authorize,
        () => 0.0,
        () => {
          if stop_task == active.val {
            requested_stop.val = true
            false
          } else {
            true
          }
        },
      )
      is Err(_) {
      if requested_stop.val {
        let stopped = active.val
        let completed : Array[Json] = []
        for checked in 0..<@strategy.graph_task_count(graph) {
          if @strategy.captured_task_completed(run, checked) {
            let original = @strategy.graph_task_original_index(graph, checked).unwrap()
            completed.push(Json::number(original.to_double()))
          }
        }
        let closed = owner.close()
        let usage = owner.usage()
        let result : Json = {
          "stopped_task": Json::number(stopped.to_double()),
          "completed": Json(completed),
          "closed": Json::boolean(closed),
          "settled": Json::boolean(
            usage.held_bytes == 0L &&
            usage.reserved_retention_bytes == 0L &&
            usage.reserved_execution_bytes == 0L &&
            usage.reserved_transfer_bytes == 0L &&
            usage.live_reservations == 0,
          ),
        }
        return result.stringify()
      }
      match failure.val {
        Some((_, ObservationUnrecorded(AcquisitionEntered))) => {
          guard owner.close() && owner.usage().held_bytes == 0L else {
            abort("Source authorization refusal left unsettled physical work")
          }
          return "null"
        }
        Some((_, CooperativeAcquisition(SourceNotCurrent))) => {
          let closed = owner.close()
          let usage = owner.usage()
          let result : Json = {
            "closed": Json::boolean(closed),
            "attempts": Json::number(usage.attempts.to_double()),
            "settled": Json::boolean(
              usage.held_bytes == 0L &&
              usage.reserved_execution_bytes == 0L &&
              usage.reserved_attempts == 0,
            ),
          }
          return result.stringify()
        }
        Some((task, CooperativeAcquisition(TransportFailure(Observed(_))))) => {
          let (held_before, held_after) = failed_acquisition_holdings.val.unwrap()
          let closed = owner.close()
          let usage = owner.usage()
          let result : Json = {
            "failed_task": Json::number(task.to_double()),
            "earlier_capture_preserved": Json::boolean(
              held_before > 0L && held_after == held_before,
            ),
            "closed": Json::boolean(closed),
            "attempts": Json::number(usage.attempts.to_double()),
            "settled": Json::boolean(
              usage.held_bytes == 0L &&
              usage.reserved_retention_bytes == 0L &&
              usage.reserved_execution_bytes == 0L &&
              usage.reserved_attempts == 0,
            ),
          }
          return result.stringify()
        }
        Some(
          (
            task,
            Compute(
              Dispatch(
                Run(Compute(Execution(Rows(_, NestItemLimit(parent_row))))),
              ),
            ),
          ),
        ) => {
          let completed : Array[Json] = []
          for checked in 0..<@strategy.graph_task_count(graph) {
            if @strategy.captured_task_completed(run, checked) {
              let original = @strategy.graph_task_original_index(graph, checked).unwrap()
              completed.push(Json::number(original.to_double()))
            }
          }
          let closed = owner.close()
          let usage = owner.usage()
          let refusal : Json = {
            "failed_task": Json::number(task.to_double()),
            "failure": "nest.item_limit",
            "parent_row": Json::number(parent_row.to_double()),
            "completed": Json(completed),
            "closed": Json::boolean(closed),
            "settled": Json::boolean(
              usage.held_bytes == 0L &&
              usage.reserved_retention_bytes == 0L &&
              usage.reserved_execution_bytes == 0L &&
              usage.reserved_transfer_bytes == 0L &&
              usage.live_reservations == 0,
            ),
          }
          return refusal.stringify()
        }
        Some((_, Compute(InvalidSelection))) => {
          guard owner.close() && owner.usage().held_bytes == 0L else {
            abort("Compute refusal left unsettled Source captures")
          }
          return "null"
        }
        Some((_, Compute(DuckDB(Execution(_))))) if observe_release
          is Some(observe) => {
          let first = owner.close()
          let usage = owner.usage()
          let pending = usage.reserved_execution_bytes > 0L
          guard !first &&
            pending &&
            holdings_before_compute.val is Some((holdings, retained)) &&
            holdings >= 2 &&
            retained > 0L &&
            usage.holdings == holdings &&
            usage.held_bytes == retained &&
            observe().wait() else {
            abort(
              "The unconfirmed physical close did not retain the original reservation",
            )
          }
          let closed = owner.close() && owner.close()
          let usage = owner.usage()
          let settled = usage.held_bytes == 0L &&
            usage.reserved_retention_bytes == 0L &&
            usage.reserved_execution_bytes == 0L &&
            usage.reserved_transfer_bytes == 0L &&
            usage.reserved_attempts == 0 &&
            usage.live_reservations == 0
          let result : Json = {
            "pending": Json::boolean(pending),
            "closed": Json::boolean(closed),
            "settled": Json::boolean(settled),
          }
          return result.stringify()
        }
        Some((task, Compute(DuckDB(Execution(_))))) => {
          let used = owner.usage().attempts
          let closed = owner.close() && owner.close()
          let usage = owner.usage()
          let refusal : Json = {
            "failed_task": Json::number(task.to_double()),
            "compute_attempts": Json::number(
              (used - attempts_before_compute.val).to_double(),
            ),
            "attempts_preserved": Json::boolean(usage.attempts == used),
            "closed": Json::boolean(closed),
            "settled": Json::boolean(
              usage.held_bytes == 0L && usage.live_reservations == 0,
            ),
          }
          return refusal.stringify()
        }
        Some((task, _)) =>
          abort("Cooperative Source or Compute failed at task \{task}")
        None => abort("The original DuckDB task scope did not finish")
      }
    }
    let wire : @execution.RowWireLimits = {
      max_columns: 10,
      max_order_work: 100,
      max_bytes: 10000,
      max_nodes: 1000,
      max_depth: 20,
    }
    let limits : @publication_host.PublicationOutputExportLimits = {
      max_result_fields: 10,
      max_result_mapping_work: 100,
      max_result_order_work: 100,
      max_result_workspace_entries: 100,
      max_rows: 100,
      values: {
        max_nodes: 1000,
        max_text_bytes: 10000,
        max_depth: 20,
        max_work: 10000,
      },
      payload_wire: wire,
      logical_wire: wire,
      schema: {
        max_fields: 10,
        max_bytes: 10000,
        max_nodes: 1000,
        max_depth: 20,
      },
      max_batch_bytes: 64,
    }
    let outputs : Array[Json] = []
    for index = @strategy.graph_result_count(graph) - 1
        index >= 0
        index = index - 1 {
      let result = owner.prepare_result_export(limits, result=index).unwrap()
      let body = StringBuilder()
      while result.next().unwrap() is Some(chunk) {
        body.write_string(chunk)
      }
      body.write_string(result.finish().unwrap())
      outputs.push({
        "name": @strategy.graph_result_name(graph, index).unwrap(),
        "rows": try! @json.parse(body.to_string()),
        "logical_cid": result.logical_relation_cid().unwrap(),
        "schema_cid": result.result_schema_cid().unwrap(),
      })
      result.cancel()
    }
    if observe_release is Some(observe) {
      let first = owner.close()
      let pending = owner.usage().held_bytes > 0L
      guard !first && pending && observe().wait() else {
        abort("The refused release did not keep the completed task's holding")
      }
      for index in 0..<@strategy.graph_result_count(graph) {
        guard owner.prepare_result_export(limits, result=index)
          is Err(Unavailable) else {
          abort("A stopping Work admitted a new Result export")
        }
      }
      let used = owner.usage().attempts
      let closed = owner.close() && owner.close()
      let usage = owner.usage()
      let settled = usage.held_bytes == 0L && usage.live_reservations == 0
      let result : Json = {
        "outputs": Json(outputs),
        "compute_attempts": Json::number(
          (used - attempts_before_compute.val).to_double(),
        ),
        "attempts_preserved": Json::boolean(usage.attempts == used),
        "pending": Json::boolean(pending),
        "closed": Json::boolean(closed),
        "settled": Json::boolean(settled),
      }
      return result.stringify()
    }
    let parent_control = Ref(None)
    guard owner.install_execution_recorder(run => {
        let ledger = @strategy.captured_dag_ledger(run)
        parent_control.val = Some(
          (ledger, @resources.reserve_capacity(ledger, 0L, 32L).unwrap()),
        )
        true
      }) &&
      parent_control.val is Some((ledger, parent)) else {
      abort("The Source Work did not expose its original graph")
    }
    let reader = owner.prepare_result_export(limits).unwrap()
    if owner.close() {
      abort("Source Work closed while its Result was still borrowed")
    }
    reader.cancel()
    guard owner.close() &&
      owner.usage().held_bytes == 0L &&
      owner.usage().live_reservations == 1 &&
      @resources.capacity_reservation_open(parent) else {
      abort("Source Work did not settle independently of its parent allocation")
    }
    @resources.settle_capacity(ledger, parent).unwrap()
    Json(outputs).stringify()
  })
}
