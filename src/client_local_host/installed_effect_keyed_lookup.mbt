///|
/// Borrow only this Run's opaque keyed binding. The Ledger and its identity
/// remain private to the existing Core owners; every protocol consumer still
/// checks this original's current census and exact request association.
pub fn installed_effect_keyed_original(
  owner : ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientEffectComputation,
  request : @publication_host.ClientRequestIdentity,
) -> Result[
  @publication_host.ClientEffectKeyedOriginal,
  ClientInstalledManagedRunIssue,
] {
  let plan = match
    installed_effect_managed_operation_plan(owner, prepared, request) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  guard plan.model is None &&
    plan.keyed_original is Some(original) &&
    @publication_host.client_effect_keyed_original_current(original) else {
    return Err(ForeignOriginal)
  }
  Ok(original)
}

///|
/// Project the ValueBudget policy retained by this exact installed Effect
/// Plan. This is neither the Ledger planning-work budget nor compiler work;
/// the lookup's row admission and external dependency charges share it.
pub fn installed_effect_keyed_input_work_limit(
  owner : ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientEffectComputation,
  request : @publication_host.ClientRequestIdentity,
) -> Result[Int32, ClientInstalledManagedRunIssue] {
  let (plan, _) = match
    require_installed_effect_operation_plan(owner, prepared, request) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  guard plan.model is None &&
    plan.keyed_original is Some(original) &&
    @publication_host.client_effect_keyed_original_current(original) else {
    return Err(ForeignOriginal)
  }
  Ok(plan.capacity_plan.values.max_work)
}

///|
fn keyed_effect_response_inventory_counts(
  reservations : Int32,
  holdings : Int32,
  rows : Int32,
) -> (Int32, Int32)? {
  // Each distinct response can retain its Content custody reservation and
  // the settled physical attempt that still owns the captured row holding.
  guard rows >= 0 &&
    rows <= (2147483647 - reservations) / 2 &&
    rows <= 2147483647 - holdings else {
    return None
  }
  Some((reservations + 2 * rows, holdings + rows))
}

///|
/// Start the existing lookup from this Run's exact captured left. The actual
/// count grows the same original census before allocating response receivers;
/// it neither predicts unseen rows nor grants their read/Effect permission.
pub fn start_installed_effect_keyed_capture_input(
  owner : ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientEffectComputation,
  request : @publication_host.ClientRequestIdentity,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  keyed_plan : @publication_host.ClientEffectKeyedPlanGraph,
  keyed : @publication_host.ClientKeyedAcquisition,
  host : @strategy.CapturedEffectRunDAG,
  captures : Array[@row_source_host.RowCapturedInput],
  max_entries : Int32,
  max_name_bytes : Int32,
  max_bytes : Int32,
  max_work : Int32,
  borrow_managed : @strategy.CapturedManagedRelationRead?,
) -> Result[
  @publication_host.ClientKeyedLookupInput,
  ClientInstalledManagedRunIssue,
] {
  let plan = match
    installed_effect_managed_operation_plan(owner, prepared, request) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  let ledger = match require_installed_managed_run(owner) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  guard max_work > 0 &&
    max_work <= plan.capacity_plan.values.max_work &&
    plan.model is None &&
    plan.keyed_original is Some(original) &&
    plan.keyed_inventory is Some(inventory) &&
    !inventory.started &&
    @publication_host.client_effect_keyed_original_matches(
      original, prepared, compiled, definition, request, keyed_plan, keyed, ledger,
    ) &&
    owner.preparation_retirement is Some(EffectPlanPreparation(retirement)) &&
    retirement.holder is Some(holder) &&
    @resources.preparation_body_borrow_value(holder) is Some(body) &&
    physical_equal(body, plan) &&
    owner.source_free_captured is Some(dag) &&
    physical_equal(dag, @strategy.captured_effect_run_dag(host)) &&
    @publication_host.bound_client_keyed_source_port(
      keyed,
      @strategy.captured_dag_graph(dag),
    )
    is Some((lookup, port, decisions)) &&
    decisions.lookup_left_acquisitions(lookup) is Some(left_sources) &&
    captures.length() == left_sources.length() &&
    plan.sequences.get(port.consumer) is Some(sequence) &&
    @row_source_host.borrow_row_captured_input_originals(
      captures, ledger, max_entries,
    )
    is Some(loan) else {
    return Err(ForeignOriginal)
  }
  for rank, acquisition in left_sources {
    guard @row_source_host.row_captured_inputs_source_at(loan, rank)
      is Some(source) &&
      decisions.at(acquisition) is Some(decision) &&
      decision.direct_read_index() is Some(index) &&
      plan.whole_sources.get(index) is Some(whole) else {
      return Err(ForeignOriginal)
    }
    if whole is Some((_, capacity)) {
      guard @query.captured_source_matches_input_acquisition(
        source,
        capacity.original,
      ) else {
        return Err(ForeignOriginal)
      }
    } else {
      guard @row_source_host.row_captured_input_requirement_at(loan, rank)
        is Some(requirement) &&
        prepared_installed_effect_managed_query_requirement(plan, index)
        is Ok(original_requirement) &&
        physical_equal(requirement, original_requirement) else {
        return Err(ForeignOriginal)
      }
    }
  }
  guard @publication_host.prepare_client_effect_bound_keyed_left(
      original, host, loan, sequence, max_entries, max_name_bytes, borrow_managed,
    )
    is Ok(left) &&
    @publication_host.client_effect_keyed_prefix_rows(original, left)
    is Some(rows) &&
    owner.preparation is Some(PlannedEffectManaged(_, after)) &&
    physical_equal(after, plan) &&
    plan.keyed_inventory is Some(current) &&
    physical_equal(current, inventory) &&
    !inventory.started &&
    @publication_host.client_effect_keyed_original_current(original) else {
    return Err(ForeignOriginal)
  }
  guard keyed_effect_response_inventory_counts(
      inventory.reservations,
      inventory.holdings,
      rows,
    )
    is Some((reservations, holdings)) &&
    @resources.preparation_inventory_initial_control_slots(
      inventory.reservations,
      inventory.holdings,
      0,
    )
    is Some(before) &&
    @resources.preparation_inventory_initial_control_slots(
      reservations, holdings, 0,
    )
    is Some(after) &&
    @publication_host.client_effect_keyed_capture_start_construction_inventory(
      original,
      captures.length(),
    )
    is Some(start) &&
    @execution.preparation_array_representation(
      1L,
      captures.length().to_int64(),
      false,
    )
    is Some(vector) &&
    @execution.compose_preparation_representation([
      start,
      vector,
      {
        record_headers: after.0 - before.0 + 3L * captures.length().to_int64(),
        reference_slots: after.1 - before.1 + 3L * captures.length().to_int64(),
        scalar_words: after.2 - before.2 + captures.length().to_int64(),
        owned_utf16_units: 0L,
        owned_wire_bytes: 0L,
      },
      // The Source-only Row receiver reuses the existing read record and
      // spent-request history fields. Its retained callback captures the
      // original parent/Plan/binding/request; no additional read field exists.
      {
        record_headers: 10L * rows.to_int64(),
        reference_slots: 19L * rows.to_int64(),
        scalar_words: 3L * rows.to_int64(),
        owned_utf16_units: 0L,
        owned_wire_bytes: 0L,
      },
    ])
    is Some(units) &&
    @execution.preparation_representation_cost(units) is Some(bytes) else {
    return Err(InsufficientCapacity)
  }
  let (r, e) = match
    @resources.preparation_body_borrow_reserved_extents(holder) {
    Err(issue) => return Err(Preparation(issue))
    Ok(value) => value
  }
  guard @execution.checked_preparation_add_product(r, bytes, 1L) is Some(r) &&
    @execution.checked_preparation_add_product(e, bytes, 1L) is Some(e) else {
    return Err(InsufficientCapacity)
  }
  // A refused or reentrant start cannot open a fresh assembly on retry.
  inventory.started = true
  match
    @resources.grow_preparation_body_inventory(
      holder,
      plan,
      inventory.identity,
      r,
      e,
      reservations,
      holdings,
      0,
    ) {
    Err(issue) => return Err(Preparation(issue))
    Ok(_) => ()
  }
  inventory.reservations = reservations
  inventory.holdings = holdings
  guard owner.preparation is Some(PlannedEffectManaged(_, selected)) &&
    physical_equal(selected, plan) &&
    owner.ledger is Some(actual) &&
    physical_equal(actual, ledger) &&
    !@resources.preparation_body_retirement_started(holder) else {
    return Err(Retired)
  }
  @publication_host.start_client_effect_keyed_prefix_lookup_input(
    original,
    left,
    max_bytes,
    max_work,
    Int32::min(max_work, 1000000),
  ).map_err(_ => ForeignOriginal)
}
