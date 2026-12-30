///|
// Result/member coordinates and grouping holders used by the existing Node
// exporter. Counts come from the original captured inventory, never bytes or
// a Host-selected limit. Source/Result physical holdings remain independent.
fn installed_effect_dependency_index_capacity(
  results : Int32,
  members : Int32,
  names~ : Int64 = 0L,
  tables~ : Int32 = 0,
) -> @execution.ExecutionCapacity? {
  if results < 0 || members < 0 || names < 0L || tables < 0 {
    return None
  }
  let n = results.to_int64()
  let m = members.to_int64()
  let t = tables.to_int64()
  guard @shape.collection_construction_extent({
      // Per Result: manifest coordinate, selected entry, dependency wrapper,
      // two ordered-unit/group pairs and the retained payload association.
      // Original pin materialization: local ports/occurrences, request
      // tuples, source/entry variants, original borrow wrappers and private
      // Table entries. Each physical holding remains an independent slot.
      // The warm Source handle's optional context field is one additional
      // borrowed-reference slot; its checked-context association is cold-only.
      records: 8L + 6L * n + 6L + 8L * n + 7L * m + 7L * t,
      record_references: 20L + 23L * n + 12L + 17L * n + 17L * m + 15L * t,
      record_words: 6L + 9L * n + 4L + 8L * n + 6L * m + 6L * t,
      reference_arrays: 19L + 4L * n,
      reference_items: 14L * n + 10L * m + 3L * t,
      scalar_arrays: 0L,
      scalar_items: 0L,
      maps: 4L,
      map_entries: 5L * n + 2L * m,
    })
    is Some(held) else {
    return None
  }
  let scratch = closed_values_program_arrays(4L, 4L * n + 2L * m, false)
  @execution.preparation_execution_capacity({
    retained: {
      record_headers: held.record_headers,
      reference_slots: held.reference_slots,
      scalar_words: held.scalar_words,
      // Decimal checked Unit index (<=10 units) + slash and retained
      // borrowed name. Co-count concatenation/hash-key old/new text.
      owned_utf16_units: 3L * (names + 11L * (n + m)),
      owned_wire_bytes: 0L,
    },
    workspace: scratch,
    retained_nodes: 0L,
    workspace_nodes: 0L,
    retained_bytes: 0L,
    workspace_bytes: 0L,
  })
}

///|
// Called by the existing retainInputs entrance BEFORE the Host constructs
// Result/group/member vectors. Preserve this original prefix on every later
// row/control/codec resize, including a failed child or stopped export.
fn retain_installed_effect_dependency_index(
  owner : ClientInstalledManagedRun,
  preparation : ClientInstalledManagedRunOriginal,
  admission : @resources.PreparedRunAdmission[ClientInstalledEffectManagedPlan],
  plan : ClientInstalledEffectManagedPlan,
  ledger : @resources.Ledger,
  control : ClientEffectOperationControls,
  inputs : @strategy.CapturedEffectInputs,
) -> Result[Unit, ClientInstalledManagedRunIssue] {
  if control.dependency_inputs is Some(original) {
    if !physical_equal(original, inputs) {
      return Err(ForeignOriginal)
    }
    return check_installed_effect_operation_original(
      owner,
      ledger,
      preparation,
      Some(control),
    )
  }
  let count = @strategy.captured_effect_local_result_count(inputs)
  match @resources.charge_planning(ledger, count) {
    Err(issue) => return Err(Ledger(issue))
    Ok(_) => ()
  }
  if !@strategy.captured_effect_inputs_retained(inputs) {
    return Err(ForeignOriginal)
  }
  for index in 0..<count {
    if @strategy.captured_effect_local_result_at(inputs, index) is None {
      return Err(ForeignOriginal)
    }
  }
  guard installed_effect_dependency_index_capacity(
      count,
      plan.operations.length(),
    )
    is Some(dependency) &&
    installed_effect_control_capacity(
      Some(control),
      plan,
      dependency_capacity=Some(dependency),
    )
    is Some((capacity, idle)) else {
    return Err(InsufficientCapacity)
  }
  match
    @resources.resize_prepared_run_operation_control_construction(
      admission,
      plan,
      ledger,
      () => {
        match
          check_installed_effect_operation_original(
            owner,
            ledger,
            preparation,
            Some(control),
          ) {
          Err(issue) => return Err(issue)
          Ok(_) => ()
        }
        if !@strategy.captured_effect_inputs_retained(inputs) ||
          @strategy.captured_effect_local_result_count(inputs) != count {
          return Err(ForeignOriginal)
        }
        Ok(())
      },
      control.reservation,
      @execution.execution_capacity_retained_bytes(capacity),
      installed_effect_control_execution(Some(control), capacity, idle),
    ).map_err(installed_effect_operation_reservation_issue) {
    Err(issue) => Err(issue)
    Ok(_) => {
      control.dependency_inputs = Some(inputs)
      control.dependency_capacity = Some(dependency)
      Ok(())
    }
  }
}

///|
fn installed_effect_dependency_entry_extent(
  entries : Int32,
  units : Int32,
) -> @shape.CollectionConstructionExtent? {
  if entries < 0 || units < 0 {
    return None
  }
  let n = entries.to_int64()
  @shape.collection_construction_extent({
    // Censuses own a9-word geometry, source/role tuple and output pair.
    records: 5L * n,
    record_references: 11L * n,
    record_words: 12L * n,
    // Source payload original vector plus its Core token projection are
    // built after group reserve, before shape/admission construction.
    reference_arrays: 5L,
    reference_items: 5L * n,
    scalar_arrays: 1L,
    scalar_items: units.to_int64(),
    // Frozen Host body aliases are indexed before DTO flattening. A Map
    // quote dominates this Set, including actual candidate-count growth.
    maps: 1L,
    map_entries: n,
  })
}

///|
fn installed_effect_dependency_catalog_entry_capacity() -> @execution.ExecutionCapacity? {
  guard installed_effect_dependency_entry_extent(1, 0) is Some(extent) &&
    @execution.preparation_representation_cost({
      record_headers: extent.record_headers,
      reference_slots: extent.reference_slots,
      scalar_words: extent.scalar_words,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    })
    is Some(bytes) else {
    return None
  }
  @execution.execution_capacity(bytes, bytes)
}

///|
// Initial numeric quote BEFORE the Work view, depth vectors or body selection
// arrays exist. Actual entries/Units and existing JSON depth are quantities,
// never permissions, row credit or max_nodes-per-body precharges.
pub fn installed_effect_dependency_fixed_capacity(
  entries : Int32,
  units : Int32,
  depth : Int32,
) -> @execution.ExecutionCapacity? {
  // A two-pass dependency builder keeps its census alive when it starts
  // the body pass. Charge the full simultaneous extent until retirement.
  guard installed_effect_dependency_construction_capacity(entries, units, depth)
    is Some(capacity) else {
    return None
  }
  let live = @execution.execution_capacity_execution_bytes(capacity)
  @execution.execution_capacity(live, live)
}

///|
// Only entries escape a synchronous issuer. Its writer, preflight and
// traversal frames still occupy the same reservation during construction.
fn installed_effect_dependency_construction_capacity(
  entries : Int32,
  units : Int32,
  depth : Int32,
) -> @execution.ExecutionCapacity? {
  if depth < 0 {
    return None
  }
  // This numeric inventory also funds Definition recovery under its existing
  // selected parser depth. Dependency readers retain their own depth policy;
  // no independent depth policy belongs to a quote before construction.
  // Int inputs widen before products; the collection and byte recipes below
  // check all aggregate extents before the SAME parent reserves any vectors.
  let d = depth.to_int64() + 1L
  let preflight = @source.json_source_preflight_control_extent()
  let phase = @resources.preparation_phase_work_continuation64_construction_inventory()
  guard installed_effect_dependency_entry_extent(entries, units) is Some(held) &&
    @encode.measuring_writer_construction_extent(0, depth) is Some(writer) &&
    @shape.collection_construction_extent({
      // Resource view:3Refs, spend/defer contexts and the old/new immutable
      // LedgerUsage overlap9H17R17W. Closed caller: error Ref + two work/live
      // contexts4H14R2W. Work sink+geometry state2H1R7W and finish geometry1H9W.
      // Six exact emitter alternatives own only depth-sized continuations.
      // Contract emission adds <=6 fixed vocabulary member pairs per depth;
      // its borrowed Fields vector never grows with output field width.
      // Three Host DATA-property descriptors coexist during alias checking.
      // Price the shared phase receipt explicitly, alongside the existing
      // Resource/caller/codec frames, so a prepaid receipt is reused exactly.
      records: phase.record_headers + 19L + 24L * d,
      record_references: phase.reference_slots + 5L + 37L + 64L * d,
      record_words: phase.scalar_words + 5L + 44L + 32L * d,
      reference_arrays: 6L,
      reference_items: 12L * d,
      scalar_arrays: 0L,
      scalar_items: 0L,
      maps: 0L,
      map_entries: 0L,
    })
    is Some(controls) else {
    return None
  }
  @execution.preparation_execution_capacity({
    retained: {
      record_headers: held.record_headers,
      reference_slots: held.reference_slots,
      scalar_words: held.scalar_words,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    },
    workspace: {
      record_headers: writer.record_headers +
      controls.record_headers +
      preflight.record_headers,
      reference_slots: writer.reference_slots +
      controls.reference_slots +
      preflight.reference_slots,
      scalar_words: writer.scalar_words +
      controls.scalar_words +
      preflight.scalar_words,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    },
    retained_nodes: 0L,
    workspace_nodes: 0L,
    retained_bytes: 0L,
    workspace_bytes: 0L,
  })
}

///|
// Add a measured DATA extent to the SAME control, retaining every prior
// failed/successful prefix through later operation/codec resizes and cleanup.
fn retain_installed_effect_dependency_capacity(
  owner : ClientInstalledManagedRun,
  preparation : ClientInstalledManagedRunOriginal,
  admission : @resources.PreparedRunAdmission[ClientInstalledEffectManagedPlan],
  plan : ClientInstalledEffectManagedPlan,
  ledger : @resources.Ledger,
  control : ClientEffectOperationControls,
  added : @execution.ExecutionCapacity,
  previous_workspace_retired~ : Bool = false,
) -> Result[Unit, ClientInstalledManagedRunIssue] {
  let next = match control.dependency_capacity {
    None => added
    Some(previous) => {
      let before = @execution.execution_capacity_retained_bytes(previous)
      let after = @execution.execution_capacity_retained_bytes(added)
      let active_workspace = @execution.execution_capacity_execution_bytes(
          added,
        ) -
        after
      let workspace = if previous_workspace_retired {
        active_workspace
      } else {
        Int64::max(
          @execution.execution_capacity_execution_bytes(previous) - before,
          active_workspace,
        )
      }
      guard @execution.checked_preparation_add_product(before, after, 1L)
        is Some(retained) &&
        @execution.checked_preparation_add_product(retained, workspace, 1L)
        is Some(execution) &&
        @execution.execution_capacity(retained, execution) is Some(next) else {
        return Err(InsufficientCapacity)
      }
      next
    }
  }
  guard installed_effect_control_capacity(
      Some(control),
      plan,
      dependency_capacity=Some(next),
    )
    is Some((capacity, idle)) else {
    return Err(InsufficientCapacity)
  }
  let execution = if control.construction_deferred &&
    !control.construction_active {
    // Only this dependency constructor is running. Its own measured scratch
    // coexists with retained DATA; the unrelated generic Effect frame is idle.
    match
      @execution.checked_preparation_add_product(
        idle,
        @execution.execution_capacity_execution_bytes(next) -
        @execution.execution_capacity_retained_bytes(next),
        1L,
      ) {
      Some(value) => value
      None => return Err(InsufficientCapacity)
    }
  } else {
    @execution.execution_capacity_execution_bytes(capacity)
  }
  match
    @resources.resize_prepared_run_operation_control_construction(
      admission,
      plan,
      ledger,
      () => {
        check_installed_effect_operation_original(
          owner,
          ledger,
          preparation,
          Some(control),
        )
      },
      control.reservation,
      @execution.execution_capacity_retained_bytes(capacity),
      execution,
    ).map_err(installed_effect_operation_reservation_issue) {
    Err(issue) => Err(issue)
    Ok(_) => {
      control.dependency_capacity = Some(next)
      Ok(())
    }
  }
}

///|
// The closed public wrapper calls this only after its synchronous constructor
// stack has returned. All emitted wire, typed bodies, pins and cache/control
// records remain in the original retained prefix. Only completed dependency
// scratch is returned; a failed constructor never reaches this cut.
fn complete_installed_effect_dependency_construction(
  owner : ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientEffectComputation,
  request : @publication_host.ClientRequestIdentity,
  expected_plan : ClientInstalledEffectManagedPlan,
) -> Result[Unit, ClientInstalledManagedRunIssue] {
  guard owner.original is Some(original) &&
    physical_equal(original, owner) &&
    owner.preparation is Some(preparation) &&
    preparation is PlannedEffectManaged(admission, plan) &&
    physical_equal(plan, expected_plan) &&
    owner.ledger is Some(ledger) &&
    owner.effect_operation_controls is Some(control) &&
    control.dependency_capacity is Some(previous) else {
    return Err(ForeignOriginal)
  }
  if owner.effect_operation_opening ||
    owner.effect_operation_closing ||
    control.construction_active ||
    control.ledger_codec_active ||
    control.constructor_frame is Some(_) ||
    control.dependency_capture is Some(_) {
    return Err(AlreadyBound)
  }
  match check_installed_effect_managed_run_binding(owner, prepared, request) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  let retained = @execution.execution_capacity_retained_bytes(previous)
  let completed = @execution.execution_capacity(retained, retained).unwrap()
  guard installed_effect_control_capacity(
      Some(control),
      plan,
      dependency_capacity=Some(completed),
    )
    is Some((capacity, idle)) else {
    return Err(InsufficientCapacity)
  }
  owner.effect_operation_opening = true
  defer {
    owner.effect_operation_opening = false
  }
  match
    @resources.resize_prepared_run_operation_control_construction(
      admission,
      plan,
      ledger,
      () => {
        if !owner.effect_operation_opening || owner.effect_operation_closing {
          return Err(ClientInstalledManagedRunIssue::Retired)
        }
        check_installed_effect_operation_original(
          owner,
          ledger,
          preparation,
          Some(control),
        )
      },
      control.reservation,
      @execution.execution_capacity_retained_bytes(capacity),
      installed_effect_control_execution(Some(control), capacity, idle),
    ).map_err(installed_effect_operation_reservation_issue) {
    Err(issue) => Err(issue)
    Ok(_) => {
      control.dependency_capacity = Some(completed)
      Ok(())
    }
  }
}

///|
// Actual emitted geometry includes lowered/generated fields, checked
// contracts/catalog/parameters and final writer bytes, not source JSON size.
fn installed_effect_dependency_body_capacity(
  geometry : @encode.EncodingConstructionGeometry,
) -> @execution.ExecutionCapacity? {
  guard program_artifact_parse_layout(
      @encode.construction_geometry_usage(geometry),
      structure=Some(geometry),
    )
    is Some(parse) &&
    @encode.text_writer_construction_inventory(
      geometry.bytes,
      geometry.nodes,
      geometry.depth,
    )
    is Some(writer) &&
    @shape.collection_construction_extent({
      // The four Cursor emitters allocate only emitted field pairs and
      // arrays on the owned second pass. In-place heap sort owns no scratch.
      records: 2L * geometry.fields.to_int64(),
      record_references: 4L * geometry.fields.to_int64(),
      record_words: 0L,
      reference_arrays: geometry.objects.to_int64(),
      reference_items: geometry.fields.to_int64(),
      scalar_arrays: 0L,
      scalar_items: 0L,
      maps: 0L,
      map_entries: 0L,
    })
    is Some(sort) &&
    @execution.compose_preparation_representation([
      parse.value,
      {
        record_headers: 4L + geometry.nodes.to_int64(),
        reference_slots: 10L + 2L * geometry.nodes.to_int64(),
        scalar_words: 6L,
        owned_utf16_units: geometry.bytes.to_int64(),
        owned_wire_bytes: geometry.bytes.to_int64(),
      },
      closed_values_program_arrays(2L, geometry.nodes.to_int64(), false),
    ])
    is Some(retained) &&
    @execution.compose_preparation_representation([
      parse.temporary,
      {
        record_headers: writer.record_headers + sort.record_headers + 1L,
        reference_slots: writer.reference_slots + sort.reference_slots + 1L,
        scalar_words: writer.scalar_words + sort.scalar_words,
        owned_utf16_units: writer.owned_utf16_units,
        owned_wire_bytes: geometry.bytes.to_int64(),
      },
    ])
    is Some(workspace) else {
    return None
  }
  @execution.preparation_execution_capacity({
    retained,
    workspace,
    retained_nodes: 0L,
    workspace_nodes: 0L,
    retained_bytes: 0L,
    workspace_bytes: 0L,
  })
}

///|
fn installed_effect_dependency_key_capacity(
  entries : Int32,
  units : Int64,
) -> @execution.ExecutionCapacity? {
  if entries < 0 || units < 0L {
    return None
  }
  let n = entries.to_int64()
  guard @shape.collection_construction_extent({
      records: 0L,
      record_references: 0L,
      record_words: 0L,
      reference_arrays: 1L,
      reference_items: n,
      scalar_arrays: 1L,
      scalar_items: n,
      // Early exact-wire DATA deduplication precedes the body parser/quote.
      // Its keys/entries are funded here before that staging map exists.
      maps: 3L,
      map_entries: 3L * n,
    })
    is Some(index) else {
    return None
  }
  @execution.preparation_execution_capacity({
    retained: {
      record_headers: index.record_headers,
      reference_slots: index.reference_slots,
      scalar_words: index.scalar_words,
      owned_utf16_units: 2L * units,
      owned_wire_bytes: 0L,
    },
    workspace: {
      record_headers: 0L,
      reference_slots: 0L,
      scalar_words: 0L,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    },
    retained_nodes: 0L,
    workspace_nodes: 0L,
    retained_bytes: 0L,
    workspace_bytes: 0L,
  })
}

///|
fn installed_effect_dependency_shared_body_capacity() -> @execution.ExecutionCapacity? {
  @execution.preparation_execution_capacity({
    retained: {
      record_headers: 2L,
      reference_slots: 5L,
      scalar_words: 2L,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    },
    workspace: {
      record_headers: 0L,
      reference_slots: 0L,
      scalar_words: 0L,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    },
    retained_nodes: 0L,
    workspace_nodes: 0L,
    retained_bytes: 0L,
    workspace_bytes: 0L,
  })
}

///|
// Actual body/root/reference geometry before complete closure indexes and
// encoder ordering vectors. Validation maps, keys and traversal vectors are
// synchronous scratch. The returned preparation retains only borrowed body
// and root vectors with its own limits and measured geometry.
pub fn installed_effect_dependency_graph_capacity(
  entries : Int32,
  roots : Int32,
  references : Int32,
  key_units : Int64,
) -> @execution.ExecutionCapacity? {
  if entries < 0 || roots < 0 || references < 0 || key_units < 0L {
    return None
  }
  let n = entries.to_int64()
  let r = references.to_int64()
  let p = roots.to_int64()
  guard @shape.collection_construction_extent({
      // Kind indexes, normalized edge nodes, root references and the prepared
      // immutable snapshot retain no copied body value trees.
      records: 8L + 3L * n + 2L * r + 2L * p,
      record_references: 20L + 12L * n + 6L * r + 5L * p,
      record_words: 8L + 4L * n + 2L * p,
      reference_arrays: 8L + 3L * n,
      reference_items: 10L * n + 4L * r + 3L * p,
      scalar_arrays: 2L,
      scalar_items: 2L * n,
      // Each actual computation can own its observed position/interface/Model
      // sets. Their entries come from the complete admitted reference count.
      maps: 7L + 4L * n,
      map_entries: 6L * n + 4L * r + 2L * p,
    })
    is Some(index) &&
    @shape.reference_array_retained_extent(2L, n + p) is Some(arrays) else {
    return None
  }
  let retained : @execution.PreparationRepresentationUnits = {
    record_headers: arrays.record_headers + 3L,
    reference_slots: arrays.reference_slots + 4L,
    scalar_words: arrays.scalar_words + 13L,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  }
  @execution.preparation_execution_capacity({
    retained,
    workspace: {
      record_headers: index.record_headers - retained.record_headers,
      reference_slots: index.reference_slots - retained.reference_slots,
      scalar_words: index.scalar_words - retained.scalar_words,
      owned_utf16_units: 4L * key_units,
      owned_wire_bytes: 0L,
    },
    retained_nodes: 0L,
    workspace_nodes: 0L,
    retained_bytes: 0L,
    workspace_bytes: 0L,
  })
}

///|
// issue_prepared_captured_effect_dependency_inventory emits the SAME admitted
// CanonicalValue bodies. No Source parser, normalization, new value tree or
// wire buffer is constructed here. Existing body/index holdings stay charged.
pub fn installed_effect_dependency_envelope_capacity(
  geometry : @encode.EncodingConstructionGeometry,
  entries : Int32,
  key_units : Int64,
) -> @execution.ExecutionCapacity? {
  if entries < 0 || key_units < 0L || geometry.bytes < 0 || geometry.depth < 0 {
    return None
  }
  let n = entries.to_int64()
  let d = geometry.depth.to_int64()
  guard @encode.text_writer_construction_inventory(
      geometry.bytes,
      geometry.nodes,
      geometry.depth,
    )
    is Some(writer) &&
    @shape.reference_array_retained_extent(1L, n) is Some(output) &&
    @shape.collection_construction_extent({
      // One (key,body) pair and key String per entry. Heap sort is in-place;
      // map returns a separate array while ordered pairs/keys still coexist.
      records: 2L * n + 3L,
      record_references: 2L * n + 3L,
      record_words: 0L,
      reference_arrays: 1L,
      reference_items: n,
      scalar_arrays: 0L,
      scalar_items: 0L,
      maps: 0L,
      map_entries: 0L,
    })
    is Some(ordering) &&
    @shape.collection_construction_extent({
      // Canonical emit_value borrows every value/key. Its synchronous stack
      // owns one cursor1H1R1W plus parent variant1H1R1W per open container.
      records: 2L * d + 2L,
      record_references: 2L * d + 2L,
      record_words: 2L * d,
      reference_arrays: 1L,
      reference_items: d,
      scalar_arrays: 0L,
      scalar_items: 0L,
      maps: 0L,
      map_entries: 0L,
    })
    is Some(emission) &&
    @execution.checked_preparation_add_product(0L, key_units, 2L) is Some(keys) else {
    return None
  }
  let bytes = geometry.bytes.to_int64()
  @execution.preparation_execution_capacity({
    // Final String, inventory and Result plus its returned body-reference
    // vector. These are additional roots; body value trees are only borrowed.
    retained: {
      record_headers: output.record_headers + 3L,
      reference_slots: output.reference_slots + 4L,
      scalar_words: output.scalar_words,
      owned_utf16_units: bytes,
      owned_wire_bytes: 0L,
    },
    workspace: {
      // The writer recipe ALREADY includes its final String. Split that one
      // header/text domain into returned holding, leaving old/new builder
      // backing and all writer controls live until this constructor returns.
      record_headers: writer.record_headers -
      1L +
      ordering.record_headers +
      emission.record_headers +
      1L,
      reference_slots: writer.reference_slots +
      ordering.reference_slots +
      emission.reference_slots +
      3L,
      scalar_words: writer.scalar_words +
      ordering.scalar_words +
      emission.scalar_words +
      2L,
      owned_utf16_units: writer.owned_utf16_units - bytes + keys,
      owned_wire_bytes: 0L,
    },
    retained_nodes: 0L,
    workspace_nodes: 0L,
    retained_bytes: 0L,
    workspace_bytes: 0L,
  })
}

///|
fn registered_effect_capture_codec(
  demand : ClientInstalledEffectOperationDemand,
) -> (Int32, @source.ParseLimits)? {
  for index, extent in demand.member_extents {
    if extent.host_input_limits is Some(limits) {
      return Some((index, limits))
    }
  }
  None
}

///|
/// Borrow the selected registered capture codec's original bounds. The same
/// member slot owns the measured proposal reservation below.
pub fn installed_effect_registered_capture_codec(
  plan : ClientInstalledEffectManagedPlan,
  member_index~ : Int32 = 0,
) -> @source.ParseLimits? {
  guard plan.operations.get(member_index) is Some(demand) &&
    demand.member_index == member_index &&
    registered_effect_capture_codec(demand) is Some((_, limits)) else {
    return None
  }
  Some(limits)
}

///|
/// Grow the existing capture DATA reservation. Registered provider slots
/// keep their own physical work and are never selected by this constructor.
pub fn reserve_installed_effect_registered_capture_capacity(
  owner : ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientEffectComputation,
  request : @publication_host.ClientRequestIdentity,
  expected : ClientInstalledEffectManagedPlan,
  inputs : @strategy.CapturedEffectInputs,
  added : @execution.ExecutionCapacity,
  workspace_returned~ : Bool = false,
) -> Result[Unit, ClientInstalledManagedRunIssue] {
  if owner.effect_operation_opening || owner.effect_operation_closing {
    return Err(AlreadyBound)
  }
  guard owner.preparation is Some(preparation) &&
    preparation is PlannedEffectManaged(admission, plan) &&
    physical_equal(plan, expected) &&
    !plan.operations.is_empty() &&
    plan.operations.length() == @strategy.captured_effect_inputs_count(inputs) &&
    owner.ledger is Some(ledger) &&
    owner.source_free_captured is Some(captured) &&
    owner.effect_operation_controls is Some(control) &&
    control.dependency_inputs is Some(original) &&
    physical_equal(original, inputs) &&
    @strategy.captured_effect_inputs_match_captured_run(inputs, captured) &&
    @strategy.captured_effect_inputs_retained(inputs) &&
    !control.construction_active &&
    !control.ledger_codec_active &&
    control.constructor_frame is None else {
    return Err(ForeignOriginal)
  }
  // Both Content routes must have completed the selected task on this DAG
  // before exporting its pinned Result. The publication issuer separately
  // verifies the generation and its original invocation.
  if plan.content is Some(content) &&
    !(@publication_host.prepared_client_effect_published_store_selected(
      prepared,
    ) &&
    @strategy.captured_task_completed(captured, content.component.task)) {
    return Err(ForeignOriginal)
  }
  // The reservation covers the shared Result export. No member may also
  // retain a live individual capture borrow while growing that reservation.
  for member_index, demand in plan.operations {
    guard demand.member_index == member_index &&
      registered_effect_capture_codec(demand) is Some((capture, _)) else {
      return Err(ForeignOriginal)
    }
    let coordinate : ClientEffectOperationCoordinate = {
      member_index,
      per_row: false,
      operation_index: capture,
      row_index: 0,
      lookup_probes: None,
    }
    if control.coordinates.get(coordinate) is Some(slot) &&
      owner.effect_operations.get(slot) is Some(Some(_)) {
      return Err(AlreadyBound)
    }
  }
  match check_installed_effect_managed_run_binding(owner, prepared, request) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  if workspace_returned {
    return complete_installed_effect_dependency_construction(
      owner, prepared, request, plan,
    )
  }
  owner.effect_operation_opening = true
  defer {
    owner.effect_operation_opening = false
  }
  retain_installed_effect_dependency_capacity(
    owner, preparation, admission, plan, ledger, control, added,
  )
}

///|
/// Price the exact pinned Result view on that same capture reservation.
pub fn reserve_installed_effect_registered_capture_result(
  owner : ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientEffectComputation,
  request : @publication_host.ClientRequestIdentity,
  plan : ClientInstalledEffectManagedPlan,
  inputs : @strategy.CapturedEffectInputs,
  index : Int32,
  limits : @publication_host.PublicationOutputExportLimits,
) -> Result[Unit, ClientInstalledManagedRunIssue] {
  guard @strategy.captured_effect_local_result_at(inputs, index)
    is Some(original) else {
    return Err(ForeignOriginal)
  }
  let borrow = @strategy.captured_effect_local_result_borrow(original)
  guard @strategy.captured_any_result_borrow_row_count(borrow) is Some(rows) &&
    completed_unit_result_export_capacity(borrow, rows, limits, 0L, None)
    is Some(capacity) else {
    return Err(InsufficientCapacity)
  }
  reserve_installed_effect_registered_capture_capacity(
    owner, prepared, request, plan, inputs, capacity,
  )
}
