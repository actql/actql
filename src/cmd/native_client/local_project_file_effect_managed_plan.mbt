///|
// One checked STORE member has separate captured construction, prospective
// request construction and physical output coordinates. The captured Plan
// only uses the early geometry until its original bodies are observed. Cold
// approval funds the actual retained receipt on its own restored Journal.
fn local_project_file_store_plan_operations(
  prepared : @run_host.PreparedClientEffectComputation,
  installation : LocalRunInstallation,
  diagnostics : Int,
) -> Result[
  (
    Array[@local_values.ClientInstalledEffectOperationDemand],
    Array[@execution.ExecutionCapacity],
  ),
  @local_values.ClientInstalledManagedRunIssue,
] {
  guard installation.record_wire_bytes() is Some(record_bytes) else {
    return Err(@local_values.Unsupported)
  }
  // The captured ContentRef stores an Int byte count. That exact object
  // must fit the original Store quota before its file can be offered to STORE.
  let file_bytes = Int64::min(installation.store_capacity_bytes, 2147483647L)
  let physical = match
    @row_file.native_file_store_operation_extent(
      diagnostics, diagnostics, 65536, file_bytes,
    ) {
    Ok(value) => value
    Err(_) => return Err(@local_values.InsufficientCapacity)
  }
  let storage = @local_host.native_client_effect_storage_limits()
  let policy = @run_host.client_standard_effect_computation_limits().effects
  let maximum = match
    @local_values.installed_physical_write_recipe_capacities(
      record_bytes,
      storage.receipt.max_nodes,
      storage.receipt.max_depth,
      record_bytes,
      policy.max_admission_nodes,
      policy.max_admission_depth,
      record_bytes,
      record_bytes,
      storage.receipt.max_wire_bytes,
      storage.response_bytes,
      Int::max(storage.ledger.max_nodes, storage.receipt.max_nodes),
      Int::max(storage.ledger.max_depth, storage.receipt.max_depth),
      @local_values.installed_effect_operation_extent_capacity(physical),
      control_wire_bytes=Some(
        Int::max(storage.ledger.max_wire_bytes, storage.receipt.max_wire_bytes),
      ),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let start = @local_values.installed_local_file_store_initial_constructor_capacities()
  let initial = maximum.copy()
  initial[0] = start[0]
  initial[1] = start[1]
  let capture = match
    @local_values.prepare_installed_effect_capture_recipe_extent(
      "files.write.capture", initial,
    ).bind(initial => {
      @local_values.prepare_installed_effect_capture_recipe_extent(
        "files.write.capture", maximum,
      ).bind(maximum => {
        @local_values.prepare_installed_effect_staged_extent(initial, maximum)
      })
    }) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let request = match
    @local_values.prepare_installed_effect_operation_extent(
      "files.write.request",
      start[2],
      0L,
      false,
    ).bind(initial => {
      @local_values.prepare_installed_effect_operation_extent(
        "files.write.request",
        maximum[2],
        0L,
        false,
      ).bind(maximum => {
        @local_values.prepare_installed_effect_staged_extent(initial, maximum)
      })
    }) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let headers = @checked.effect_program_static_headers(
    @run_host.prepared_client_effect_computation_candidate(prepared),
  )
  let demands = []
  for index in 0..<@syntax.effect_header_count(headers) {
    let header = @syntax.effect_header_at(headers, index).unwrap()
    guard @syntax.effect_header_published_store_target(header) is Some(_) else {
      return Err(@local_values.ForeignOriginal)
    }
    match
      @local_values.prepare_installed_effect_operation_demand(
        prepared,
        @syntax.effect_header_stage(header),
        @syntax.effect_header_id(header),
        [capture],
        [request, physical],
      ) {
      Ok(value) => demands.push(value)
      Err(issue) => return Err(issue)
    }
  }
  Ok((demands, initial))
}

///|
// Core admits the one checked Direct listing occurrence against the original
// declaration and the installed Runtime's exact protocol assets. Keyed file
// content has its own admitted Read after the captured left side exists.
fn LocalCommandBusinessPreparation::project_file_effect_managed_plan(
  self : Self,
  prepared : @run_host.PreparedClientEffectComputation,
  request : @run_host.ClientRequestIdentity,
  declaration : @row_host.RowDeclaration,
  protocol : (String, String),
  installation : LocalRunInstallation,
) -> Result[
  (
    @local_values.ClientInstalledEffectManagedPlan,
    Array[@execution.ExecutionCapacity],
  ),
  @local_values.ClientInstalledManagedRunIssue,
] {
  let (operations, capture_basis) = match
    local_project_file_store_plan_operations(
      prepared,
      installation,
      self.original.profile.diagnostic_ceiling,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  // The installed directory emits canonical MIME names. Fund the complete
  // ordered report records on the same acquisition under its authored row
  // ceiling. Native inventory and page constructors have separate live costs.
  guard @row_host.row_listing_canonical_report_capacity(
      local_project_file_declaration_limits.max_files,
    )
    is Some(report) else {
    return Err(@local_values.InsufficientCapacity)
  }
  let page_bytes = local_project_file_declaration_limits.max_page_bytes
  guard local_project_file_directory_page_workspace(page_bytes) is Some(writer) &&
    @execution.checked_preparation_add_product(
      writer,
      page_bytes.to_int64(),
      1L,
    )
    is Some(transport_execution) else {
    return Err(@local_values.InsufficientCapacity)
  }
  let source = match
    @local_values.prepare_installed_effect_row_source_input(
      declaration,
      Some(report),
    ) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  @local_values.prepare_installed_effect_managed_source_plan(
    prepared,
    request,
    [source],
    protocol.0,
    protocol.1,
    [local_project_file_declaration_limits.max_listing_bytes.to_int64()],
    [transport_execution],
    self.installed_contracts,
    self.assets.values,
    Some(self.assets.fragment),
    self.assets.ordered,
    operations,
    provider_factory=native_request_provider_factory,
    runtime_admission=true,
  ).map(plan => (plan, capture_basis))
}
