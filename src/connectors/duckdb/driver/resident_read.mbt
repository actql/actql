///|
pub fn borrow_resident_table(
  run : @strategy.CapturedDAG,
  store : DuckDBResidentStore,
  table : @strategy.ResidentTable,
  task : Int32,
  max_entries : Int32,
  max_name_bytes : Int32,
  max_sql_bytes : Int32,
  input_index~ : Int32 = 0,
  view_name~ : String = "owned_input",
) -> Result[@strategy.ResidentRead, @strategy.RunIssue] {
  @strategy.borrow_resident_table(
    run,
    table,
    task,
    max_entries,
    max_name_bytes,
    fn(table, input) {
      guard resident_store_import(store, table) is Some(imported) else {
        return Err(ForeignCandidate)
      }
      @compute.prepare_duckdb_resident_read(
        imported, input, view_name, max_entries, max_sql_bytes,
      )
      .map(_ => ())
      .map_err(issue => preparation_failure(issue))
    },
    input_index~,
  )
}

///|
struct DuckDBResidentInputs {
  run : @strategy.CapturedDAG
  store : DuckDBResidentStore
  leases : @strategy.ResidentInputs
  plans : Array[@compute.DuckDBResidentRead]
}

///|
pub fn resident_inputs_read_plans(
  inputs : DuckDBResidentInputs,
) -> Array[@compute.DuckDBResidentRead] {
  inputs.plans.copy()
}

///|
pub fn cancel_resident_inputs(
  inputs : DuckDBResidentInputs,
) -> Result[Unit, @resources.LedgerIssue] {
  @strategy.cancel_resident_inputs(inputs.leases)
}

///|
pub fn prepare_resident_inputs(
  run : @strategy.CapturedDAG,
  store : DuckDBResidentStore,
  task : Int32,
  tables : Array[@strategy.ResidentTable],
  choice : @connector.FixedComputeChoice,
  prepared : @connector.PreparedCompute[@duckdb.FixedCompute],
  max_entries : Int32,
  max_name_bytes : Int32,
  max_sql_bytes : Int32,
) -> Result[DuckDBResidentInputs, @strategy.RunIssue] {
  guard @connector.fixed_compute_choice_payload(choice, prepared)
    is Some(compute) else {
    return Err(ForeignCandidate)
  }
  let plans = []
  @strategy.prepare_resident_inputs(
    run,
    store.environment,
    task,
    tables,
    @connector.prepared_compute_candidate(prepared),
    max_entries,
    max_name_bytes,
    max_sql_bytes,
    fn(port, table, input, remaining) {
      guard resident_store_import(store, table) is Some(imported) else {
        return Err(ForeignCandidate)
      }
      guard @duckdb.fixed_compute_import(compute, port) is Some(fixed) &&
        @execution.fixed_relation_read_completed(
          @duckdb.fixed_import_input(fixed),
        )
        is Some(bound) &&
        physical_equal(bound, input) else {
        return Err(ForeignCandidate)
      }
      guard @duckdb.fixed_query_input_table(
          @duckdb.fixed_compute_query(compute),
          port,
        )
        is Some(name) else {
        return Err(ForeignCandidate)
      }
      let plan = match
        @compute.prepare_duckdb_resident_read(
          imported, input, name, max_entries, remaining,
        ) {
        Ok(plan) => plan
        Err(issue) => return Err(preparation_failure(issue))
      }
      guard @compute.duckdb_resident_read_matches(plan, imported, input) &&
        @compute.duckdb_resident_read_bytes(plan, remaining) is Some(bytes) else {
        return Err(ForeignCandidate)
      }
      plans.push(plan)
      Ok(bytes)
    },
  ).map(leases => { run, store, leases, plans, })
}

///|
/// Installed driver attests the exact committed, immutable DB generation held
/// by this task. SQL execution remains in the private managed environment.
pub fn resident_input_scan_reuse(
  inputs : DuckDBResidentInputs,
  port : Int32,
  input : @execution.ProducerRead,
) -> @execution.RetainedScanReuse? {
  @execution.prepare_trusted_retained_scan_reuse(input, inputs, fn(
    inputs,
    input,
  ) {
    @strategy.resident_input_content_available(
      inputs.run,
      inputs.leases,
      port,
      input,
    )
  })
}
