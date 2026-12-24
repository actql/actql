///|
/// Connector-owned compilation/preflight split. The Host sees the bounded work
/// admission requirement, never the physical table names or join compiler plan.
struct DuckDBDispatchPreparation {
  registry : @connector.CapabilityRegistry
  registration : @connector.CapabilityRegistration
  request : @connector.FixedComputeRequest
  work : DispatchPreparationWork
  max_entries : Int32
  mut bound : Bool
}

///|
priv enum DispatchPreparationWork {
  Ready(@connector.PreparedCompute[@duckdb.FixedCompute])
  Join(DuckDBJoinPreparation, @execution.FixedJoinValidationLimits, Int32)
}

///|
struct DuckDBSelectedCompute {
  choice : @connector.FixedComputeChoice
  candidate : @connector.PreparedCompute[@duckdb.FixedCompute]
}

///|
pub(all) enum DuckDBDispatchIssue {
  Native(DuckDBComputeCandidateIssue)
  Selection(@connector.FixedComputeIssue)
  NotSelected
}

///|
pub fn prepare_duckdb_dispatch_candidate(
  registry : @connector.CapabilityRegistry,
  registration : @connector.CapabilityRegistration,
  request : @connector.FixedComputeRequest,
  compilation : @duckdb.NativeQueryLimits,
  validation : @execution.FixedJoinValidationLimits,
  join_ceiling : Int64?,
  max_entries : Int32,
) -> Result[DuckDBDispatchPreparation, DuckDBComputeCandidateIssue] {
  let owner = @connector.fixed_compute_request_owner(request)
  let prepared = @lower.bound_preparation(owner)
  let work = if @lower.node_at(prepared, 0) is Some(node) &&
    @lower.node_input_target(node, 1) is Some(_) {
    let query = match compile_duckdb_join_candidate(request, compilation) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    // A statically discharged output check may leave no runtime graph
    // obligation. The checked kernel still owns the authored bound.
    let checked_ceiling = match join_ceiling {
      Some(_) => join_ceiling
      None => @duckdb.native_inner_join_output_limit(query.query)
    }
    guard checked_ceiling is Some(required) else {
      return Err(Request(CapacityContract))
    }
    let maximum = @connector.fixed_compute_request_capacity(request).max_rows
    let ceiling = if required < maximum.to_int64() {
      required.to_int()
    } else {
      maximum
    }
    DispatchPreparationWork::Join(query, validation, ceiling)
  } else {
    let candidate = match
      duckdb_fixed_compute_candidate(
        registration,
        request,
        "owned_input",
        compilation,
        [],
        { transfer_bytes: None, retained_bytes: None, money_units: None, },
        max_entries,
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    DispatchPreparationWork::Ready(candidate)
  }
  Ok({ registry, registration, request, work, max_entries, bound: false, })
}

///|
/// The common Host must charge this work before binding scans the fixed inputs.
/// None means this preparation has no join preflight, not an unknown zero cost.
pub fn duckdb_dispatch_preflight_work(
  preparation : DuckDBDispatchPreparation,
) -> Int32? {
  match preparation.work {
    Ready(_) => None
    Join(_, validation, _) => Some(validation.max_work)
  }
}

///|
/// Trusted connector/Host wiring after common work admission. Exact request,
/// registry, physical names, limits and compiled join are not replaceable here.
pub fn bind_duckdb_dispatch_candidate(
  preparation : DuckDBDispatchPreparation,
) -> Result[DuckDBSelectedCompute, DuckDBDispatchIssue] {
  if preparation.bound {
    return Err(NotSelected)
  }
  preparation.bound = true
  let candidate = match preparation.work {
    Ready(candidate) => candidate
    Join(query, validation, ceiling) =>
      match
        bind_duckdb_join_candidate(
          preparation.registration,
          query,
          validation,
          ceiling,
          [],
          { transfer_bytes: None, retained_bytes: None, money_units: None, },
          preparation.max_entries,
        ) {
        Ok(value) => value
        Err(issue) => return Err(Native(issue))
      }
  }
  match
    @connector.choose_fixed_compute_candidate(
      preparation.registry,
      preparation.request,
      [@connector.prepared_compute_candidate(candidate)],
      Some([0]),
      preparation.max_entries,
    ) {
    Ok(Proposed(choice)) => Ok({ choice, candidate, })
    Ok(_) => Err(NotSelected)
    Err(issue) => Err(Selection(issue))
  }
}

///|
pub fn duckdb_selected_compute_choice(
  selected : DuckDBSelectedCompute,
) -> @connector.FixedComputeChoice {
  selected.choice
}

///|
pub fn duckdb_selected_compute_candidate(
  selected : DuckDBSelectedCompute,
) -> @connector.PreparedCompute[@duckdb.FixedCompute] {
  selected.candidate
}
