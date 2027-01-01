///|
/// Host-fixed Local implementation configuration. Entries are private sequence
/// handles, not shared planner payloads or reconstructed checked owners.
struct LocalComputeModule {
  registry : @connector.CapabilityRegistry
  registration : @connector.CapabilityRegistration
  sequences : Array[@execution.GeneratedSequence]
  task_implementations : Array[LocalTaskImplementation]
  selected_capacities : Array[@execution.ExecutionCapacity?]
  // Original constructor selection only, not permission or runtime liveness.
  selected_default : Array[LocalDefaultConstructor]
  managed_capacity : @connector.FixedComputeCapacity
  execution : @execution.SequenceExecutionLimits
  measurement : @execution.FixedInputGuardMeasureLimits
  max_work : Int32
}

///|
/// A capacity quotation does not imply ownership of managed execution.
priv enum LocalTaskImplementation {
  ManagedTask(ManagedProvider)
  CapacityOnly
}

///|
// Original selected constructor DATA. The same module owns the computed
// startup quote; none of these states supplies permission or liveness.
priv enum LocalDefaultConstructor {
  Injected
  OriginalDefault(@execution.ExecutionCapacity?)
}

///|
/// Owned sequence/provider snapshot arrays and original-slot selection arrays.
/// The provider objects and sequence bodies are borrowed, not copied. Each
/// exact-length array owns one header/backing pair and its module link. This
/// inventories all five containers, not provider/kernel construction backing.
pub fn local_module_container_inventory(
  slots : Int32,
  installed_providers : Int32,
) -> @execution.PreparationRepresentationUnits? {
  guard @execution.checked_preparation_add_product(10L, slots.to_int64(), 6L)
    is Some(references) &&
    @execution.checked_preparation_add_product(
      references,
      installed_providers.to_int64(),
      1L,
    )
    is Some(references) else {
    return None
  }
  Some({
    // One original selection carrier, its optional startup value and the
    // retained two-word capacity per slot, alongside all five old containers.
    record_headers: 10L + 3L * slots.to_int64(),
    reference_slots: references,
    scalar_words: 8L + 3L * slots.to_int64(),
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  })
}

///|
/// The added immutable recipe reference on each possible standing task
/// provider. Original task count bounds the selected defaults; installed
/// family fields and their two receipt closures are fixed Host controls.
/// Selection may cohold the eleven existing alternative provider records and
/// two complete capacity/Some pairs while the bounded result is merged.
/// This is constructor DATA on the same Plan, not another provider allowance.
pub fn local_module_provider_field_inventory(
  tasks : Int32,
) -> @execution.ExecutionCapacity? {
  guard tasks >= 0 &&
    @execution.preparation_representation_cost({
      record_headers: 0L,
      reference_slots: tasks.to_int64(),
      scalar_words: 0L,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    })
    is Some(retained) &&
    @execution.checked_preparation_add_product(
      retained,
      if tasks > 0 {
        local_provider_selection_recipe_field_bytes
      } else {
        0L
      },
      1L,
    )
    is Some(execution) else {
    return None
  }
  @execution.execution_capacity(retained, execution)
}

///|
/// The existing Plan owns the selected children until their Task returns.
/// A child cap also covers the largest built-in owner it can keep: its
/// provider record, accepts/quote/start closures and optional numeric start.
/// Installed family recipes are borrowed. Both use the same upper bound.
pub fn local_relation_child_inventory(
  chains : Int64,
  steps : Int64,
) -> @execution.ExecutionCapacity? {
  guard chains >= 0L &&
    steps >= chains &&
    @execution.checked_preparation_add_product(0L, chains, 2L) is Some(headers) &&
    @execution.checked_preparation_add_product(headers, steps, 8L)
    is Some(headers) &&
    @execution.checked_preparation_add_product(0L, chains, 1L)
    is Some(references) &&
    @execution.checked_preparation_add_product(references, steps, 25L)
    is Some(references) &&
    @execution.preparation_representation_cost({
      record_headers: headers,
      reference_slots: references,
      scalar_words: steps,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    })
    is Some(retained) else {
    return None
  }
  @execution.execution_capacity(retained, retained)
}

///|
// Eleven added provider fields plus the callback/merged capacity results:
// each result is a two-word capacity record and its Some (2H/1R/2W).
// The Relation and Group candidates each add a Numeric start header and
// reference to the original four headers and thirteen references.
// The selected child carries its original provider and output funding tag.
// Runtime row chains reserve this transient peak once, not once per child.
let local_provider_selection_recipe_field_bytes : Int64 = @execution.preparation_representation_cost({
    record_headers: 7L,
    reference_slots: 16L,
    scalar_words: 5L,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  },
).unwrap()

///|
pub(all) enum LocalModuleIssue {
  Candidate(@connector.FixedComputeIssue)
  NotSelected
  Capacity
  Execution(@connector.FixedComputeIssue)
  Materializing(LocalMaterializingIssue)
}

///|
/// Pure bounded installation. This snapshots only the sequence-handle container;
/// it does not admit values, execute a sequence, or allocate task resources.
pub fn prepare_local_compute_module(
  registry : @connector.CapabilityRegistry,
  registration : @connector.CapabilityRegistration,
  sequences : Array[@execution.GeneratedSequence],
  execution : @execution.SequenceExecutionLimits,
  measurement : @execution.FixedInputGuardMeasureLimits,
  max_work : Int32,
  max_sequences : Int32,
  managed_capacity? : @connector.FixedComputeCapacity,
  managed_providers~ : Array[ManagedProvider] = [],
) -> Result[LocalComputeModule, @connector.FixedComputeIssue] {
  if max_work < 1 || max_sequences < 0 || sequences.length() > max_sequences {
    return Err(InvalidLimits)
  }
  if !@connector.capability_registration_matches(registration, registry) {
    return Err(ForeignCapability(0))
  }
  if !@connector.capability_description(registration).fixed_compute {
    return Err(ComputeUnsupported)
  }
  // Snapshot containers before any accepts/capacity callback can reenter.
  // Provider objects and their declared immutable dependencies remain shared.
  let original_sequences = sequences.copy()
  let original_providers = managed_providers.copy()
  let task_implementations = Array::make(
    original_sequences.length(),
    CapacityOnly,
  )
  let selected_capacities : Array[@execution.ExecutionCapacity?] = Array::make(
    original_sequences.length(),
    None,
  )
  let selected_default : Array[LocalDefaultConstructor] = Array::make(
    original_sequences.length(),
    Injected,
  )
  for slot, sequence in original_sequences {
    let selected = match
      select_unique_managed_provider(original_providers, sequence) {
      Ok(Some(provider)) => Some(provider)
      Err(issue) => return Err(issue)
      Ok(None) => {
        selected_default[slot] = OriginalDefault(None)
        match
          local_default_managed_provider(
            original_providers, execution, measurement, sequence,
          ) {
          Ok(result) => result
          Err(issue) => return Err(issue)
        }
      }
    }
    let capacity = match selected {
      Some(provider) =>
        selected_managed_provider_capacity(
          provider, sequence, execution, measurement,
        )
      None =>
        @execution.generated_sequence_capacity(sequence, execution, measurement)
    }
    if selected is Some(_) && capacity is None {
      return Err(ForeignPreparation)
    }
    if selected is Some(provider) {
      task_implementations[slot] = ManagedTask(provider)
    }
    selected_capacities[slot] = capacity
  }
  let installed : LocalComputeModule = {
    registry,
    registration,
    sequences: original_sequences,
    task_implementations,
    selected_capacities,
    selected_default,
    managed_capacity: managed_capacity.unwrap_or({
      contract_cid: "sha256:7d59718b965451d8a19ccf7095b92777ba0cdd8c3bb71f437ab387801fe7271f",
      max_rows: execution.rows.max_rows,
      max_value_bytes: measurement.max_bytes,
      common_fragment: None,
    }),
    execution,
    measurement,
    max_work,
  }
  // No module handle has escaped. Default constructor quotation is pure and
  // has no external provider/current/IO callback; preserve its result once before the
  // original module reaches dispatch preparation or a Run.
  for slot, sequence in original_sequences {
    if selected_default[slot] is OriginalDefault(_) {
      selected_default[slot] = OriginalDefault(
        local_module_default_output_start_capacity(installed, slot, sequence),
      )
    }
  }
  Ok(installed)
}

///|
/// Pure product preparation for the finite managed Local connection. No
/// representation is opened and no task reservation is started here.
pub fn[T] prepare_local_module_managed_compute(
  installed : LocalComputeModule,
  slot : Int32,
  request : @connector.ManagedFixedComputeRequest[T],
  interval_search_ceilings~ : Array[(Int32, Int64)] = [],
  asof_search_ceilings~ : Array[(Int32, Int64)] = [],
  sequence_match_ceilings~ : Array[(Int32, Int64, Int64)] = [],
) -> Result[
  (
    @connector.PreparedManagedCompute[T, @execution.GeneratedSequence],
    @connector.ManagedFixedComputeChoice[T],
  ),
  LocalModuleIssue,
] {
  prepare_local_module_managed_compute_with_estimates(
    installed,
    slot,
    request,
    [{ work_slots: [0, 1, 2, 3, 4], milliseconds: Some(1L), }],
    interval_search_ceilings~,
    asof_search_ceilings~,
    sequence_match_ceilings~,
  )
}

///|
/// Compatible extension used by Site-aware automatic comparison. The caller
/// supplies connector-owned duration estimates without changing the existing
/// finite Local preparation entrypoint.
pub fn[T] prepare_local_module_managed_compute_with_estimates(
  installed : LocalComputeModule,
  slot : Int32,
  request : @connector.ManagedFixedComputeRequest[T],
  estimates : Array[@cost.SerialEstimateLine],
  interval_search_ceilings~ : Array[(Int32, Int64)] = [],
  asof_search_ceilings~ : Array[(Int32, Int64)] = [],
  sequence_match_ceilings~ : Array[(Int32, Int64, Int64)] = [],
) -> Result[
  (
    @connector.PreparedManagedCompute[T, @execution.GeneratedSequence],
    @connector.ManagedFixedComputeChoice[T],
  ),
  LocalModuleIssue,
] {
  guard installed.sequences.get(slot) is Some(configured) else {
    return Err(Candidate(ComputeUnsupported))
  }
  let mut sequence = configured
  for (step, ceiling) in interval_search_ceilings {
    sequence = match
      @execution.constrain_generated_interval_search(sequence, step, ceiling) {
      Ok(value) => value
      Err(_) => return Err(Candidate(ForeignPreparation))
    }
  }
  for (step, ceiling) in asof_search_ceilings {
    sequence = match
      @execution.constrain_generated_asof_search(sequence, step, ceiling) {
      Ok(value) => value
      Err(issue) => return Err(Candidate(Execution(issue)))
    }
  }
  for (step, matches, output) in sequence_match_ceilings {
    sequence = match
      @execution.constrain_generated_sequence_match_limits(
        sequence, step, matches, output,
      ) {
      Ok(value) => value
      Err(issue) => return Err(Candidate(Execution(issue)))
    }
  }
  let provider = local_module_managed_provider(installed, slot, sequence)
  let candidate = match
    local_managed_fixed_compute_candidate(
      installed.registration,
      request,
      sequence,
      estimates,
      { transfer_bytes: None, retained_bytes: None, money_units: None, },
      installed.max_work,
      provider_supported=provider is Some(_),
    ) {
    Ok(value) => value
    Err(issue) => return Err(Candidate(issue))
  }
  let choice = match
    @connector.choose_managed_fixed_compute_candidate(
      installed.registry,
      request,
      [@connector.prepared_managed_compute_candidate(candidate)],
      Some([0]),
      installed.max_work,
    ) {
    Ok(Proposed(value)) => value
    Ok(_) => return Err(NotSelected)
    Err(issue) => return Err(Candidate(issue))
  }
  Ok((candidate, choice))
}

///|
pub fn local_module_managed_provider(
  installed : LocalComputeModule,
  slot : Int32,
  sequence : @execution.GeneratedSequence,
) -> ManagedProvider? {
  guard installed.sequences.get(slot) is Some(original) &&
    installed.task_implementations.get(slot) is Some(ManagedTask(provider)) else {
    return None
  }
  if @execution.retain_generated_sequence_refinement(original, sequence)
    is Some(_) {
    Some(provider)
  } else {
    None
  }
}

///|
/// Borrow the already selected sequence for a checked Local slot. This
/// exposes its immutable compiler owner without opening a provider or Task.
pub fn local_module_selected_sequence(
  installed : LocalComputeModule,
  slot : Int32,
) -> @execution.GeneratedSequence? {
  installed.sequences.get(slot)
}

///|
/// Read only the existing original/refinement association. This does not
/// recalculate capacity, execute a provider or observe external currentness.
pub fn local_module_original_occurrence(
  installed : LocalComputeModule,
  slot : Int32,
  sequence : @execution.GeneratedSequence,
) -> Bool {
  guard installed.sequences.get(slot) is Some(original) else { return false }
  @execution.retain_generated_sequence_refinement(original, sequence) is Some(_)
}

///|
/// Exact original capacity is retained. A genuinely refined sequence follows
/// the same provider's full capacity check and must stay within its original
/// slot envelope; equal step coordinates alone do not create more capacity.
pub fn local_module_capacity_for_sequence(
  installed : LocalComputeModule,
  slot : Int32,
  sequence : @execution.GeneratedSequence,
) -> @execution.ExecutionCapacity? {
  guard local_module_original_occurrence(installed, slot, sequence) &&
    installed.sequences.get(slot) is Some(original) &&
    installed.selected_capacities.get(slot) is Some(Some(admitted)) else {
    return None
  }
  if physical_equal(sequence, original) {
    return Some(admitted)
  }
  guard local_module_managed_provider(installed, slot, sequence)
    is Some(provider) &&
    selected_managed_provider_capacity(
      provider,
      sequence,
      installed.execution,
      installed.measurement,
    )
    is Some(required) &&
    required.retained_bytes <= admitted.retained_bytes &&
    required.execution_bytes <= admitted.execution_bytes else {
    return None
  }
  Some(required)
}

///|
/// Only the original provider can lend its before-commit growth receipt.
/// The complete capacity remains the enforcement bound.
pub fn local_module_metered_output_start_capacity(
  installed : LocalComputeModule,
  slot : Int32,
  sequence : @execution.GeneratedSequence,
) -> @execution.ExecutionCapacity? {
  guard installed.sequences.get(slot) is Some(original) else { return None }
  if physical_equal(sequence, original) {
    return match installed.selected_default.get(slot) {
      Some(OriginalDefault(startup)) => startup
      _ => None
    }
  }
  // A genuinely different checked refinement has different constructor
  // demand. It still passes the old same-owner/full-envelope proof below;
  // equal coordinates cannot read another original's retained quote.
  local_module_default_output_start_capacity(installed, slot, sequence)
}

///|
/// Use the same checked input occurrence for startup and prepaid geometry.
/// Counts are pricing evidence only. They never replace execution limits.
fn local_received_rows(
  bindings : Array[@execution.ManagedInputBinding],
  owner : @lower.BoundPrepared,
  step : Int32,
  port : Int32,
  target : @pipeline.Target,
) -> Int32? {
  let operation = @execution.OperationOperand(step, port)
  let origins = match target {
    @pipeline.Input(index) => [operation, @execution.DeclaredInput(index)]
    @pipeline.Step(_) => [operation]
  }
  for origin in origins {
    let mut original = None
    for binding in bindings {
      if @execution.managed_input_binding_matches_task_input(
          binding, owner, origin,
        ) {
        if original is Some(_) {
          return None
        }
        original = Some(binding)
      }
    }
    if original is Some(binding) {
      return @execution.managed_input_binding_captured_rows(
        binding, owner, step, port,
      )
    }
  }
  None
}

///|
/// Include every live input and output in the constructor envelope. Unknown
/// input geometry cannot price a JOIN using the other occurrence's count.
fn local_received_row_bound(
  sequence : @execution.GeneratedSequence,
  bindings : Array[@execution.ManagedInputBinding],
) -> (Int32, Map[Int32, ManagedInputRowBounds])? {
  let owner = @execution.generated_sequence_owner(sequence)
  let prepared = @lower.bound_preparation(owner)
  let known : Map[Int32, Int32] = Map([])
  let received : Map[Int32, ManagedInputRowBounds] = Map([])
  let mut maximum = 0
  for index in 0..<@execution.generated_sequence_step_count(sequence) {
    guard @execution.generated_sequence_step_index_at(sequence, index)
      is Some(step) &&
      @lower.node_at(prepared, step) is Some(node) else {
      return None
    }
    let inputs = []
    for port in 0..<@lower.node_input_count(node) {
      guard @lower.node_input_target(node, port) is Some(target) else {
        return None
      }
      let value = match target {
        @pipeline.Step(source) if known.get(source) is Some(rows) => Some(rows)
        _ => local_received_rows(bindings, owner, step, port, target)
      }
      guard value is Some(rows) && rows >= 0 else { return None }
      inputs.push(rows)
      maximum = Int32::max(maximum, rows)
    }
    if managed_input_row_bounds(inputs) is Some(bounds) {
      received.set(step, bounds)
    }
    guard local_relation_row_bound(node, inputs) is Some(rows) else {
      return None
    }
    known.set(step, rows)
    maximum = Int32::max(maximum, rows)
  }
  Some((maximum, received))
}

///|
fn local_relation_row_bound(
  node : @lower.PreparedNode,
  inputs : Array[Int32],
) -> Int32? {
  match @lower.node_row_count_bound(node, inputs) {
    Some(rows) => Some(rows)
    None => @lower.node_input_independent_row_count_bound(node)
  }
}

///|
pub(all) struct LocalManagedStartCapacity {
  capacity : @execution.ExecutionCapacity
  operation_entries : Int32
  prepaid_output_nodes : Int32?
}

///|
pub fn local_module_managed_start_capacity(
  installed : LocalComputeModule,
  slot : Int32,
  sequence : @execution.GeneratedSequence,
  inputs~ : Array[@execution.ManagedInputBinding] = [],
) -> LocalManagedStartCapacity? {
  let start = local_module_metered_output_start_capacity(
    installed, slot, sequence,
  )
  let limits = installed.execution
  let entries = limits.rows.operation_entries
  if installed.sequences.get(slot) is Some(original) &&
    physical_equal(original, sequence) &&
    installed.selected_default.get(slot) is Some(OriginalDefault(_)) &&
    local_received_row_bound(sequence, inputs) is Some((rows, received)) &&
    rows <= limits.rows.max_rows {
    let quote = { ..limits, rows: { ..limits.rows, max_rows: rows, }, }
    // The same checked ports prove the output size enforced by the writer.
    // The node proof is also useful when a default receipt already exists.
    let owner = @execution.generated_sequence_owner(sequence)
    let priced_output = local_prepaid_relation_demand(
      sequence,
      limits.rows.output_values,
      () => None,
      (step, port, target) => local_received_rows(inputs, owner, step, port, target),
    ).map(demand => {
      local_prepaid_output_values(limits.rows.output_values, demand).max_nodes
    }).filter(nodes => nodes < limits.rows.output_values.max_nodes)
    let ceiling = if start is Some(_) {
      start
    } else if priced_output is Some(_) {
      local_module_capacity_for_sequence(installed, slot, sequence)
    } else {
      None
    }
    if ceiling is Some(ceiling) &&
      local_module_default_output_start_capacity(
        { ..installed, execution: quote, },
        slot,
        sequence,
        received=Some(received),
        priced_output~,
      )
      is Some(priced) &&
      priced.retained_bytes <= ceiling.retained_bytes &&
      priced.execution_bytes <= ceiling.execution_bytes {
      // A standing startup receipt still owns its original retained amount.
      // Deduct only work made unnecessary by the checked constructor bounds.
      let retained = start.map(value => value.retained_bytes).unwrap_or(
        priced.retained_bytes,
      )
      let repriced = @execution.checked_preparation_add_product(
        priced.execution_bytes, retained - priced.retained_bytes, 1L,
      ).bind(executing => @execution.execution_capacity(retained, executing))
      if repriced is Some(capacity) &&
        capacity.execution_bytes <= ceiling.execution_bytes &&
        (start is Some(_) ||
          capacity.retained_bytes < ceiling.retained_bytes ||
          capacity.execution_bytes < ceiling.execution_bytes) {
        return Some({
          capacity,
          operation_entries: entries,
          prepaid_output_nodes: priced_output,
        })
      }
    }
  }
  start.map(capacity => {
    capacity,
    operation_entries: entries,
    prepaid_output_nodes: None,
  })
}

///|
fn local_module_default_output_start_capacity(
  installed : LocalComputeModule,
  slot : Int32,
  sequence : @execution.GeneratedSequence,
  received~ : Map[Int32, ManagedInputRowBounds]? = None,
  priced_output~ : Int32? = None,
) -> @execution.ExecutionCapacity? {
  let count = @execution.generated_sequence_step_count(sequence)
  guard installed.selected_default.get(slot) is Some(OriginalDefault(_)) &&
    count > 0 &&
    local_module_capacity_for_sequence(installed, slot, sequence) is Some(full) else {
    return None
  }
  let output = installed.execution.rows.output_values
  let output = { ..output, max_nodes: priced_output.unwrap_or(output.max_nodes), }
  let child_execution = {
    ..installed.execution,
    rows: { ..installed.execution.rows, output_values: output, },
  }
  guard @execution.execution_capacity_inventory_bytes([
      {
        unit: @execution.ValueNodeSlots,
        count: output.max_nodes.to_int64(),
        copies: 1,
      },
      {
        unit: @execution.DecodedTextBytes,
        count: output.max_text_bytes.to_int64(),
        copies: 1,
      },
    ])
    is Some(data) else {
    return None
  }
  // Only the receiving provider's own constructor may defer output DATA.
  // A family that has no growth attachment keeps its full receipt.
  guard installed.task_implementations.get(slot) is Some(ManagedTask(provider)) else {
    return None
  }
  let children = provider.relation_children
  let reclaimed = selected_relation_chain_reclaimed_prefix(
    sequence,
    installed.execution,
    installed.measurement,
    children,
  )
  let mut pending_scratch = 0L
  let mut fixed = 0L
  let mut coheld_prefix_peak = 0L
  let mut prepays_family_output = false
  for index in 0..<count {
    guard @execution.generated_sequence_step_index_at(sequence, index)
      is Some(step) &&
      @execution.select_generated_sequence_step(sequence, step)
      is Some(selected) &&
      local_selected_step_provider(installed, slot, sequence, index)
      is Some(receiving) else {
      return None
    }
    let provider = receiving.provider
    let bounded = managed_provider_relation_quote(
      provider,
      selected,
      child_execution,
      installed.measurement,
      observed_output=priced_output is Some(_),
      received_rows=received.bind(rows => rows.get(step)),
    )
    // An injected child without a bounded quote owns its entire recipe.
    if receiving.funding is PrepayFamilyOutput {
      guard bounded is Some(_) else { return None }
      prepays_family_output = true
    }
    let child = match bounded {
      Some(value) => value
      None =>
        match managed_provider_capacity(provider, selected) {
          Some(value) => value
          None => return None
        }
    }
    // A literal Values child may already quote less DATA than the general
    // output allowance. Preserve its WHOLE original recipe; subtract no
    // hypothetical maximum from its fixed metadata or real input storage.
    let deferred_data = match receiving.funding {
      PrepayFamilyOutput => 0L
      MeterBeforeRow if @execution.generated_sequence_step_at(sequence, index)
        is Some(@lower.ValuesStep(_)) => {
        let prepared = @lower.bound_preparation(
          @execution.generated_sequence_owner(sequence),
        )
        match @lower.node_at(prepared, step) {
          // Literal admission may already have selected a smaller exact
          // constructor. Keep that complete quote. Parameter Values retain
          // the original general DATA envelope, which this same before-row
          // charge replaces with actual retained output on the Task.
          Some(node) if @lower.node_relation_schema(node) is Some(schema) &&
            @execution.bounded_values_literal_output_inventory(node, schema)
            is Some(_) => 0L
          _ => data
        }
      }
      MeterBeforeRow => data
    }
    guard child.retained_bytes >= deferred_data &&
      child.execution_bytes >= deferred_data &&
      @execution.checked_preparation_add_product(
        fixed,
        child.retained_bytes - deferred_data,
        1L,
      )
      is Some(next) else {
      return None
    }
    // Before this child starts, only previous completed outputs exist.
    // Its complete E already coholds its own full R and private workspace.
    guard @execution.checked_preparation_add_product(
        fixed,
        child.execution_bytes - deferred_data,
        1L,
      )
      is Some(peak) else {
      return None
    }
    if index < reclaimed {
      coheld_prefix_peak = Int64::max(coheld_prefix_peak, peak)
    } else {
      // A child with no cleanup acknowledgement coholds its private scratch
      // with every later child. Its output still uses the same growth link.
      guard @execution.checked_preparation_add_product(
          pending_scratch,
          child.execution_bytes - child.retained_bytes,
          1L,
        )
        is Some(pending) else {
        return None
      }
      pending_scratch = pending
    }
    fixed = next
  }
  // Child execution already includes its own retained inventory. The
  // acknowledged prefix holds only earlier completions beside the live child.
  let scratch = Int64::max(pending_scratch, coheld_prefix_peak - fixed)
  if count > 1 {
    // The legacy sequence table is never constructed by this path. Retain
    // every child's fixed completion metadata, the largest complete live
    // child scratch, and the original chain handles/input-selection cursors.
    // Every logical output is funded BEFORE commit on the shared growth link;
    // reclaiming scratch never releases an earlier accepted output.
    guard @execution.checked_preparation_add_product(
        512L,
        count.to_int64(),
        256L,
      )
      is Some(handles) &&
      @execution.checked_preparation_add_product(
        handles, local_provider_selection_recipe_field_bytes, 1L,
      )
      is Some(handles) &&
      @execution.checked_preparation_add_product(fixed, handles, 1L)
      is Some(next) else {
      return None
    }
    fixed = next
  }
  // Original chain handles/cursors plus one bounded control envelope per
  // output budget for the existing growth link and funded-usage counter.
  guard @execution.checked_preparation_add_product(fixed, scratch, 1L)
    is Some(total) &&
    @execution.execution_capacity_inventory_add(
      total,
      @execution.CursorRootSlots,
      2L * count.to_int64() + 2L,
      1,
    )
    is Some(total) &&
    total <= full.execution_bytes else {
    return None
  }
  let retained = if priced_output is Some(_) && prepays_family_output {
    guard fixed <= full.retained_bytes else { return None }
    fixed
  } else if !prepays_family_output && full.retained_bytes >= data {
    let prepaid = full.retained_bytes - data
    if count > 1 {
      // The reclaimed built-in chain retains the quoted child completions
      // and its own handles. Its attachment funds output DATA before transfer.
      // The generic sequence's retained root tables are absent here.
      Int64::min(prepaid, fixed)
    } else {
      prepaid
    }
  } else {
    full.retained_bytes
  }
  @execution.execution_capacity(retained, Int64::max(retained, total))
}

///|
/// A Values publication check is discharged only by the exact one-step
/// bounded Values provider. Its admitted output and typed row construction
/// enforce the checked source obligation before completion is exposed.
pub fn local_module_bounded_values_publication(
  installed : LocalComputeModule,
  slot : Int32,
) -> Bool {
  guard installed.sequences.get(slot) is Some(sequence) else { return false }
  @execution.generated_sequence_step_index_at(sequence, 0) is Some(_) &&
  @execution.generated_sequence_step_index_at(sequence, 1) is None &&
  local_module_bounded_values_obligation(
    installed,
    slot,
    @execution.generated_sequence_step_index_at(sequence, 0).unwrap(),
  )
}

///|
/// Values publication belongs to the exact bounded source child, including
/// a source-free task executed by the existing linear Relation-chain owner.
pub fn local_module_bounded_values_obligation(
  installed : LocalComputeModule,
  slot : Int32,
  step : Int32,
) -> Bool {
  guard local_module_obligation_step(installed, slot, step)
    is Some((selected, bound)) else {
    return false
  }
  bound.funding is MeterBeforeRow &&
  @execution.generated_sequence_step_at(selected, 0)
  is Some(@lower.ValuesStep(_))
}

///|
/// Capacity, obligations and start borrow the provider assigned to this step.
fn local_selected_step_provider(
  installed : LocalComputeModule,
  slot : Int32,
  sequence : @execution.GeneratedSequence,
  position : Int32,
) -> LocalRelationStepProvider? {
  guard installed.task_implementations.get(slot) is Some(ManagedTask(provider)) else {
    return None
  }
  if @execution.generated_sequence_step_count(sequence) == 1 && position == 0 {
    let funding = match installed.selected_default.get(slot) {
      Some(Injected) => PrepayFamilyOutput
      _ => MeterBeforeRow
    }
    Some({ provider, funding, })
  } else {
    provider.relation_children.get(position)
  }
}

///|
fn local_module_obligation_step(
  installed : LocalComputeModule,
  slot : Int32,
  step : Int32,
) -> (@execution.GeneratedSequence, LocalRelationStepProvider)? {
  guard installed.sequences.get(slot) is Some(sequence) &&
    installed.task_implementations.get(slot) is Some(ManagedTask(provider)) else {
    return None
  }
  if provider.infer_relation_prefix is Some(original) &&
    step < original.boundary {
    guard original.boundary > 0 &&
      physical_equal(
        @execution.generated_sequence_owner(original.prefix),
        @execution.generated_sequence_owner(sequence),
      ) &&
      @execution.select_generated_sequence_step(sequence, original.boundary)
      is Some(model) &&
      @execution.generated_sequence_step_at(model, 0)
      is Some(@lower.InferBoundary(actual)) &&
      actual == original.boundary &&
      @execution.generated_sequence_step_count(original.prefix) ==
      original.boundary &&
      @execution.generated_sequence_step_index_at(original.prefix, step) ==
      Some(step) &&
      original.children.get(step) is Some(child) &&
      @execution.select_generated_sequence_step(original.prefix, step)
      is Some(selected) else {
      return None
    }
    return Some((selected, child))
  }
  for position in 0..<@execution.generated_sequence_step_count(sequence) {
    if @execution.generated_sequence_step_index_at(sequence, position) ==
      Some(step) {
      guard local_selected_step_provider(installed, slot, sequence, position)
        is Some(child) &&
        @execution.select_generated_sequence_step(sequence, step)
        is Some(selected) else {
        return None
      }
      return Some((selected, child))
    }
  }
  None
}

///|
pub(all) enum LocalBoundedTemporalRelationCheck {
  TimeSeries
  CalendarSeries
  CalendarBucket
  IntervalJoin
  AsOfJoin
  SequenceMatch
}

///|
/// Temporal Relation obligations require the registered bounded family child,
/// either alone or inside the selected linear Relation-chain owner.
pub fn local_module_bounded_temporal_relation_obligation(
  installed : LocalComputeModule,
  slot : Int32,
  step : Int32,
  check : LocalBoundedTemporalRelationCheck,
) -> Bool {
  local_module_bounded_family_relation_obligation(installed, slot, step, selected => {
    match (@execution.generated_sequence_step_at(selected, 0), check) {
      (Some(@lower.TimeSeriesStep(_)), TimeSeries)
      | (Some(@lower.IntervalJoinStep(_)), IntervalJoin)
      | (Some(@lower.AsOfJoinStep(_)), AsOfJoin)
      | (Some(@lower.SequenceMatchStep(_)), SequenceMatch) => true
      (Some(@lower.CalendarStep(calendar)), CalendarSeries) =>
        @lower.calendar_row_bound(calendar) is Some(_)
      (Some(@lower.CalendarStep(calendar)), CalendarBucket) =>
        @lower.calendar_row_bound(calendar) is None &&
        @lower.node_at(
          @lower.bound_preparation(
            @execution.generated_sequence_owner(selected),
          ),
          step,
        ).map(node => @lower.operation(node)) ==
        Some("TEA.calendar.bucket")
      _ => false
    }
  })
}

///|
/// Session-only Relation admission leaves the public temporal selector enum
/// unchanged. Events-producing occurrences keep their managed Carrier route.
pub fn local_module_bounded_session_relation_obligation(
  installed : LocalComputeModule,
  slot : Int32,
  step : Int32,
) -> Bool {
  local_module_bounded_family_relation_obligation(installed, slot, step, selected => {
    @execution.generated_sequence_step_at(selected, 0)
    is Some(@lower.EventStep(_)) &&
    @lower.node_at(
      @lower.bound_preparation(@execution.generated_sequence_owner(selected)),
      step,
    ).map(node => @lower.operation(node)) ==
    Some("TEA.window.session_assign")
  })
}

///|
fn local_module_bounded_family_relation_obligation(
  installed : LocalComputeModule,
  slot : Int32,
  step : Int32,
  matches : (@execution.GeneratedSequence) -> Bool,
) -> Bool {
  guard local_module_obligation_step(installed, slot, step)
    is Some((selected, child)) else {
    return false
  }
  child.funding is PrepayFamilyOutput && matches(selected)
}

///|
pub fn local_module_bounded_ranking_obligation(
  installed : LocalComputeModule,
  slot : Int32,
  step : Int32,
) -> Bool {
  local_module_bounded_family_relation_obligation(installed, slot, step, selected => {
    @execution.generated_sequence_step_at(selected, 0)
    is Some(@lower.VectorStep(_)) &&
    @lower.node_at(
      @lower.bound_preparation(@execution.generated_sequence_owner(selected)),
      step,
    ).map(@lower.payload)
    is Some(@lower.RankingValue(_))
  })
}

///|
pub fn local_module_bounded_nearest_obligation(
  installed : LocalComputeModule,
  slot : Int32,
  step : Int32,
) -> Bool {
  local_module_bounded_family_relation_obligation(installed, slot, step, selected => {
    @execution.generated_sequence_step_at(selected, 0)
    is Some(@lower.VectorStep(_)) &&
    @lower.node_at(
      @lower.bound_preparation(@execution.generated_sequence_owner(selected)),
      step,
    ).map(@lower.payload)
    is Some(@lower.NearestValue(_))
  })
}

///|
/// An operation obligation is discharged only by the bounded provider for
/// the exact source step, inside the provider selected for the whole task.
priv enum LocalBinaryRelationOperation {
  Append
  Set
  CrossJoin
}

///|
fn local_bounded_binary_relation_step(
  installed : LocalComputeModule,
  slot : Int32,
  required_step : Int32,
  operation : LocalBinaryRelationOperation,
) -> Bool {
  guard local_module_obligation_step(installed, slot, required_step)
    is Some((selected, child)) &&
    child.funding is MeterBeforeRow else {
    return false
  }
  match @execution.generated_sequence_step_at(selected, 0) {
    Some(@lower.AppendStep(_)) => operation is Append
    Some(@lower.SetStep(_)) => operation is Set
    Some(@lower.CrossJoinStep(_)) => operation is CrossJoin
    _ => false
  }
}

///|
pub fn local_module_bounded_append_obligation(
  installed : LocalComputeModule,
  slot : Int32,
  step : Int32,
) -> Bool {
  local_bounded_binary_relation_step(installed, slot, step, Append)
}

///|
pub fn local_module_bounded_set_obligation(
  installed : LocalComputeModule,
  slot : Int32,
  step : Int32,
) -> Bool {
  local_bounded_binary_relation_step(installed, slot, step, Set)
}

///|
pub fn local_module_bounded_cross_join_obligation(
  installed : LocalComputeModule,
  slot : Int32,
  step : Int32,
) -> Bool {
  local_bounded_binary_relation_step(installed, slot, step, CrossJoin)
}

///|
/// A retained Relation check is discharged by the exact bounded child of the
/// selected task. A registered family provider cannot stand in for that child.
pub(all) enum LocalBoundedRelationCheck {
  Group
  Analytic
  Pivot
  RowWindow
  TopK
  Lag
  JsonPick
  Watermark
  Dedupe
  Assertion
  Expansion
}

///|
fn local_bounded_relation_check(
  installed : LocalComputeModule,
  slot : Int32,
  required_step : Int32,
  check : LocalBoundedRelationCheck,
) -> Bool {
  guard local_module_obligation_step(installed, slot, required_step)
    is Some((selected, child)) &&
    child.funding is MeterBeforeRow else {
    return false
  }
  match @execution.generated_sequence_step_at(selected, 0) {
    Some(@lower.RowStep(kernel)) =>
      if @lower.kernel_json_pick(kernel) is Some(_) {
        check is JsonPick
      } else if @lower.kernel_unique_keys(kernel) is Some(_) {
        check is Assertion
      } else if @lower.kernel_bindings(kernel) is Some(_) ||
        @lower.kernel_is_projection(kernel) {
        false
      } else {
        match check {
          Group =>
            (match @lower.kernel_group(kernel) {
              Some(group) =>
                @execution.group_execution_supported_with_numeric(group)
              None => false
            }) ||
            @lower.kernel_count_group(kernel) is Some(_)
          Analytic =>
            match @lower.kernel_analytic(kernel) {
              Some(analytic) =>
                @execution.analytic_execution_supported_with_numeric(analytic)
              None => false
            }
          Pivot =>
            match @lower.kernel_pivot(kernel) {
              Some(pivot) =>
                @execution.pivot_execution_supported_with_numeric(pivot)
              None => false
            }
          RowWindow => false
          TopK =>
            match @lower.kernel_body(kernel) {
              @lower.TopK(_, _) | @lower.PartitionedTopK(_, _) => true
              _ => false
            }
          Lag => @lower.kernel_body(kernel) is @lower.Lag(_, _)
          JsonPick => false
          Watermark =>
            @lower.kernel_body(kernel) is @lower.Watermark(_, _, _, _)
          Dedupe => @lower.kernel_body(kernel) is @lower.DedupeRows
          Assertion =>
            match @lower.kernel_body(kernel) {
              @lower.AssertAll(_) => true
              _ => false
            }
          Expansion =>
            match @lower.kernel_body(kernel) {
              @lower.Unpivot(_, _, _, _) | @lower.Unnest(_, _, _, _, _) => true
              _ => false
            }
        }
      }
    Some(@lower.WindowStep(_)) => check is RowWindow
    _ => false
  }
}

///|
pub fn local_module_bounded_relation_obligation(
  installed : LocalComputeModule,
  slot : Int32,
  step : Int32,
  check : LocalBoundedRelationCheck,
) -> Bool {
  local_bounded_relation_check(installed, slot, step, check)
}

///|
/// Nest output checks belong to the exact bounded child of the selected task.
/// A family provider cannot discharge these retained Relation obligations.
pub fn local_module_bounded_nest_obligation(
  installed : LocalComputeModule,
  slot : Int32,
  step : Int32,
) -> Bool {
  guard local_module_obligation_step(installed, slot, step)
    is Some((selected, child)) else {
    return false
  }
  child.funding is MeterBeforeRow &&
  @execution.generated_sequence_step_at(selected, 0) is Some(@lower.NestStep(_))
}

///|
/// The bounded provider owning `sequence`: a registered family provider first,
/// then the built-in relation providers bound to the module limits.

///|
/// Select the same installed bounded implementation for an acquisition's
/// checked Relation prefix. This grants no task or acquisition authority.
/// Unsupported prefixes return None; there is no synchronous fallback.
pub fn local_bounded_relation_provider(
  execution : @execution.SequenceExecutionLimits,
  measurement : @execution.FixedInputGuardMeasureLimits,
  sequence : @execution.GeneratedSequence,
  family~ : Array[ManagedProvider] = [],
) -> ManagedProvider? {
  local_managed_provider_for(family, execution, measurement, sequence)
}

///|
fn local_managed_provider_for(
  family : Array[ManagedProvider],
  execution : @execution.SequenceExecutionLimits,
  measurement : @execution.FixedInputGuardMeasureLimits,
  sequence : @execution.GeneratedSequence,
) -> ManagedProvider? {
  match select_unique_managed_provider(family, sequence) {
    Ok(Some(provider)) => Some(provider)
    Ok(None) =>
      local_default_managed_provider(family, execution, measurement, sequence)
      .to_option()
      .bind(value => value)
    Err(_) => None
  }
}

///|
fn local_default_managed_provider(
  family : Array[ManagedProvider],
  execution : @execution.SequenceExecutionLimits,
  measurement : @execution.FixedInputGuardMeasureLimits,
  sequence : @execution.GeneratedSequence,
) -> Result[ManagedProvider?, @connector.FixedComputeIssue] {
  if @execution.generated_sequence_step_count(sequence) < 2 {
    return select_unique_managed_provider(
      builtin_relation_providers(sequence, execution, measurement),
      sequence,
    )
  }
  guard selected_relation_ports_supported(sequence) else { return Ok(None) }
  prepare_relation_children(sequence, execution, measurement, family).map(children => {
    children.map(steps => {
      selected_relation_provider(execution, measurement, children=steps)
    })
  })
}

///|
/// Exact installed sequence capability used by candidate estimation. This is
/// the same bounded provider decision used during preparation: managed Local
/// work never falls back to the synchronous whole-sequence evaluator.
pub fn local_module_managed_sequence_supported(
  installed : LocalComputeModule,
  slot : Int32,
) -> Bool {
  installed.task_implementations.get(slot) is Some(ManagedTask(_))
}

///|
/// Exact output kind of the installed physical task, including a selected
/// prefix whose target differs from the final Stage target.
pub fn local_module_sequence_outputs_carrier(
  installed : LocalComputeModule,
  slot : Int32,
) -> Bool {
  guard installed.sequences.get(slot) is Some(sequence) else { return false }
  local_sequence_outputs_carrier(sequence)
}

///|
pub fn local_module_managed_capacity(
  installed : LocalComputeModule,
) -> @connector.FixedComputeCapacity {
  installed.managed_capacity
}

///|
pub fn local_module_execution_limits(
  installed : LocalComputeModule,
) -> @execution.SequenceExecutionLimits {
  installed.execution
}

///|
pub fn local_module_measurement_limits(
  installed : LocalComputeModule,
) -> @execution.FixedInputGuardMeasureLimits {
  installed.measurement
}

///|
pub fn local_module_max_work(installed : LocalComputeModule) -> Int32 {
  installed.max_work
}

///|
/// The slot is this module's bounded configuration index, not a semantic task
/// identity. Candidate preparation still verifies the exact request owner.
pub fn prepare_local_module_compute(
  installed : LocalComputeModule,
  slot : Int32,
  request : @connector.FixedComputeRequest,
  join_output_ceiling : (Int32, Int64)?,
  join_output_ceilings~ : Array[(Int32, Int64)] = [],
) -> Result[@connector.SynchronousCompute, LocalModuleIssue] {
  let (candidate, choice) = match
    local_module_candidate(installed, slot, request) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  match
    prepare_local_compute_execution(
      choice,
      candidate,
      installed.execution,
      installed.measurement,
      join_output_ceiling~,
      join_output_ceilings~,
    ) {
    Ok(compute) => Ok(compute)
    Err(InvalidLimits) => Err(Capacity)
    Err(issue) => Err(Execution(issue))
  }
}

///|
/// Both execution forms select the exact installed sequence and request. A
/// conversion changes representation, never the selected computation or owner.
fn local_module_candidate(
  installed : LocalComputeModule,
  slot : Int32,
  request : @connector.FixedComputeRequest,
) -> Result[
  (
    @connector.PreparedCompute[@execution.GeneratedSequence],
    @connector.FixedComputeChoice,
  ),
  LocalModuleIssue,
] {
  guard installed.sequences.get(slot) is Some(sequence) else {
    return Err(Candidate(ForeignPreparation))
  }
  let candidate = match
    local_fixed_compute_candidate(
      installed.registration,
      request,
      sequence,
      [],
      { transfer_bytes: None, retained_bytes: None, money_units: None, },
      installed.max_work,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Candidate(issue))
  }
  let choice = match
    @connector.choose_fixed_compute_candidate(
      installed.registry,
      request,
      [@connector.prepared_compute_candidate(candidate)],
      Some([0]),
      installed.max_work,
    ) {
    Ok(Proposed(choice)) => choice
    Ok(_) => return Err(NotSelected)
    Err(issue) => return Err(Candidate(issue))
  }
  Ok((candidate, choice))
}

///|
/// Pure preparation for an installed Local implementation receiving retained
/// inputs. The common Host must reserve and start the returned execution before
/// a Store reader is invoked. No file or transport implementation is selected here.
pub fn[E] prepare_local_module_materializing_compute(
  installed : LocalComputeModule,
  slot : Int32,
  request : @connector.FixedComputeRequest,
  imports : LocalImportLimits,
  issue : (LocalMaterializingIssue) -> E,
  join_output_ceiling : (Int32, Int64)?,
  output_limits~ : LocalExportLimits? = None,
  join_output_ceilings~ : Array[(Int32, Int64)] = [],
  expansion_output_ceilings~ : Array[(Int32, Int64)] = [],
  session_output_ceilings~ : Array[(Int32, Int64)] = [],
  interval_search_ceilings~ : Array[(Int32, Int64)] = [],
  asof_search_ceilings~ : Array[(Int32, Int64)] = [],
  sequence_match_ceilings~ : Array[(Int32, Int64, Int64)] = [],
  aggregate_output_ceilings~ : Array[@connector.AggregateOutputCeiling] = [],
  analytic_envelopes~ : Array[@connector.AnalyticEnvelope] = [],
) -> Result[
  @connector.PreparedExecution[LocalMaterializingAttempt, E],
  LocalModuleIssue,
] {
  let (candidate, choice) = match
    local_module_candidate(installed, slot, request) {
    Ok(value) => value
    Err(error) => return Err(error)
  }
  guard installed.task_implementations.get(slot) is Some(ManagedTask(provider)) else {
    return Err(NotSelected)
  }
  let startup = local_module_materializing_start_capacity(installed, slot)
  prepare_local_materializing_execution_with_startup(
    choice,
    candidate,
    installed.execution,
    imports,
    issue,
    join_output_ceiling~,
    output_limits~,
    join_output_ceilings~,
    expansion_output_ceilings~,
    session_output_ceilings~,
    interval_search_ceilings~,
    asof_search_ceilings~,
    sequence_match_ceilings~,
    aggregate_output_ceilings~,
    analytic_envelopes~,
    provider,
    provider_capacity=Some(installed.managed_capacity),
    startup~,
  ).map_err(error => Materializing(error))
}

///|
/// Local transport funds each actual prefix independently of the provider.
/// Only the original default constructor receives the optional before-commit
/// output recipe; all injected/unknown providers keep their entire full quote.
pub fn local_module_materializing_start_capacity(
  installed : LocalComputeModule,
  slot : Int32,
) -> (@execution.ExecutionCapacity, Bool?)? {
  guard installed.sequences.get(slot) is Some(sequence) &&
    local_module_capacity(installed, slot) is Some(full) else {
    return None
  }
  let quoted = local_module_metered_output_start_capacity(
    installed, slot, sequence,
  )
  let startup = match quoted {
    Some(value) if value.retained_bytes <= full.retained_bytes &&
      value.execution_bytes <= full.execution_bytes &&
      (
        value.retained_bytes < full.retained_bytes ||
        value.execution_bytes < full.execution_bytes
      ) => Some(value)
    _ => None
  }
  // The importer and file writer are this module's own constructors even
  // when computation is an injected family. Keep that provider's ENTIRE
  // original quote and do not attach a provider output-growth capability.
  let base = startup.unwrap_or(full)
  // Standing growth: the copied GeneratedSequence (22 borrowed references),
  // WorkspaceGrowth and its option/counter, reserve closures, typed failure
  // Ref and same-task completion closure. The transport link adds seven
  // peak/reentry/cumulative Refs, the summed-growth and importer/exporter
  // callbacks and their options. Include old/new Result/Some and quantity
  // carriers at the refusal/current fence. Per-port/export state is quoted
  // separately before those original transfer closures are constructed.
  guard @execution.preparation_representation_cost({
      record_headers: 43L,
      reference_slots: 84L,
      scalar_words: 49L,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    })
    is Some(controls) &&
    @execution.checked_preparation_add_product(
      base.retained_bytes,
      controls,
      1L,
    )
    is Some(retained) &&
    @execution.checked_preparation_add_product(
      base.execution_bytes,
      controls,
      1L,
    )
    is Some(execution) else {
    return None
  }
  @execution.execution_capacity(retained, execution).map(capacity => {
    (capacity, startup.map(value => value.retained_bytes < full.retained_bytes))
  })
}

///|
/// Capacity for the module's actual fixed sequence and selected limits, not an
/// estimate derived from output cardinality or an exported mutable sequence.
pub fn local_module_capacity(
  installed : LocalComputeModule,
  slot : Int32,
) -> @execution.ExecutionCapacity? {
  match installed.selected_capacities.get(slot) {
    Some(value) => value
    None => None
  }
}
