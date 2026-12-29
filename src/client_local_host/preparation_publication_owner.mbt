///|
/// A typed continuation of the original adopted preparation, not a new lease.
/// No raw Prepared or legacy preparation owner is retained here. The SAME
/// original body borrow controls liveness; retiring this existing controller
/// cuts its semantic aliases before the manager returns that borrow.
struct ClientProgramPublication {
  mut original : ClientProgramPublication?
  mut retiring : Bool
  mut publication_definition : @publication.PublicationContract?
  mut publication_invocation : @publication.PublicationContract?
  row_bound : Int32?
  snapshot_prequoted : Bool
  sealed_replay : Bool
  mut replay_workspace : Int64
  mut replay_live_key_bound : Int32
  mut retained_quote : Int64
  mut execution_quote : Int64
  holder : @resources.PreparationBodyBorrow[
    @publication_host.PreparedClientProgram,
  ]
  mut run : @strategy.CapturedDAG?
  mut snapshot : ClientProgramSnapshot?
  mut snapshot_starting : Bool
  completed_snapshots : Array[@publication.CapturedResultSnapshot]
  mut next_snapshot_index : Int32
  mut capture_started : Bool
  mut capture : ClientProgramCapture?
}

///|
fn publication_original_body(
  value : ClientProgramPublication,
) -> @publication_host.PreparedClientProgram? {
  guard value.original is Some(original) &&
    physical_equal(original, value) &&
    !value.retiring &&
    !@resources.preparation_body_retirement_started(value.holder) else {
    return None
  }
  @resources.preparation_body_borrow_value(value.holder)
}

///|
/// Static pre-quote allowance: snapshot projector H2638/R22166/W22540 =
/// 399856, plus wrapper H32/R64/W64 =1536 for original occurrence/port/Schema
/// Some carriers, running totals, cost results and the returned handle.
/// This is admitted BEFORE any projector constructor, including failed quotes.
let publication_projection_execution : Int64 = 401392L

///|
/// Fixed adopted-owner entry. No supplied row count, policy override or bytes.
/// One issued continuation fences the serial Result-publication invocation.
pub fn reserve_program_publication(
  owner : ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientProgram,
  sealed_replay~ : Bool = false,
) -> Result[ClientProgramPublication, ClientClosedValuesPreparationIssue] {
  let holder = match managed_run_publication_body(owner, prepared) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  if owner.publication_started || owner.publication is Some(_) {
    return Err(WrongPhase)
  }
  let plan = match owner.captured_preparation {
    Some(captured) => {
      if !physical_equal(captured.prepared, prepared) ||
        !physical_equal(captured.request, owner.request) {
        return Err(ForeignOriginal)
      }
      captured.capacity_plan
    }
    None => {
      guard owner.source_free_preparation is Some(source_free) else {
        return Err(ForeignOriginal)
      }
      source_free.capacity_plan
    }
  }
  // Sealed replay uses the actual writer extent and maximum row width. The
  // initial phase reserves the same controls and leaves the row quote to the
  // exact Result, before the replay descriptor and its read windows are made.
  let mut snapshot_prequoted = !sealed_replay &&
    !plan.runtime_admission &&
    (plan.scalar_demand is Some(_) || plan.value_node_demand is Some(_))
  let (inventory, rows, text) = match plan.scalar_demand {
    Some(demand) => {
      guard plan.schema_inventory is Some(inventory) &&
        physical_equal(demand.original, inventory) else {
        return Err(ForeignOriginal)
      }
      (Some(inventory), demand.rows, None)
    }
    None =>
      // This SAME Plan already checked its flat Number/Boolean/Text schemas
      // and retained their node demand. Do not repeat schema admission or
      // treat absence of the numeric-only specialization as a foreign Run.
      match plan.value_node_demand {
        Some(demand) => {
          guard plan.demand_inventory is Some(inventory) &&
            physical_equal(demand.original, inventory) else {
            return Err(ForeignOriginal)
          }
          (Some(inventory), demand.rows, Some(plan.values.max_text_bytes))
        }
        None => {
          // Derived outputs need not have an input schema-demand inventory.
          // Their same finished export supplies exact snapshot geometry; the
          // original publication policy still bounds its accepted row count.
          guard plan.publication is Some(publication) else {
            return Err(ForeignOriginal)
          }
          (None, publication.rows, None)
        }
      }
  }
  guard plan.graph is Some(graph) &&
    owner.publication_definition is Some(_) &&
    owner.publication_invocation is Some(_) &&
    !owner.source_free_opening &&
    owner.source_free_captured is Some(captured) &&
    owner.ledger is Some(ledger) &&
    physical_equal(ledger, @strategy.captured_dag_ledger(captured)) else {
    return Err(ForeignOriginal)
  }
  let (baseline, prior_execution) = match
    @resources.preparation_body_borrow_reserved_extents(holder) {
    Err(issue) => return Err(Capacity(issue))
    Ok(value) => value
  }
  owner.publication_started = true
  // The fixed future descriptor/control packet is separate from row payloads:
  // input bag/Plan/extent/empty arrays616, getter112, issued capture handle and
  // result/Option/transition carriers <=512; 808 explicit conservative slack.
  if baseline > 9223372036854775807L - 2048L {
    return Err(Policy)
  }
  let count = @strategy.graph_result_count(graph)
  // Existing publication arrays4K + four token maps3K. Eight growing-array
  // envelopes and seven mapper closures; plus one original completed-snapshot
  // inventory. Shared growing Array recipe (3H,13+3K refs,2W) bounds each
  // backing overlap. Original row payloads are borrowed.
  let node_arrays = 1680L + 192L * count.to_int64()
  if node_arrays > 9223372036854775807L - baseline - 2048L {
    return Err(Policy)
  }
  let controls_retained = baseline + 2048L + node_arrays
  let quote_execution = Int64::max(
    prior_execution, publication_projection_execution,
  )
  match
    reserve_program_publication_growth(
      holder, prepared, controls_retained, quote_execution,
    ) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  guard @resources.preparation_body_borrow_value(holder) is Some(current) &&
    physical_equal(current, prepared) &&
    managed_run_publication_body(owner, prepared) is Ok(_) else {
    return Err(ForeignOriginal)
  }
  let mut retained = 0L
  let mut execution = 0L
  if snapshot_prequoted && inventory is Some(inventory) {
    guard scalar_snapshot_layout(
        inventory.fields,
        inventory.names,
        rows,
        total_text_bytes=text,
      )
      is Some(task) &&
      @execution.preparation_representation_cost(task.retained) is Some(task_r) &&
      @execution.preparation_representation_cost(task.temporary) is Some(task_e) else {
      return Err(Policy)
    }
    retained = task_r
    execution = task_e
    for index in 0..<count {
      guard @strategy.graph_result_occurrence(graph, index) is Some(occurrence) else {
        return Err(Policy)
      }
      let schema = @results.port_schema(
        @execution.managed_result_occurrence_port(occurrence),
      )
      // A node-demand proof also covers bounded ARRAY/STRUCT. Only the
      // original leaf schemas justify this flat snapshot layout. Otherwise
      // keep the same Run/export and fund each recursive copy from its exact
      // completed writer extent before entering that snapshot constructor.
      if !client_local_json_leaf_schema(schema) {
        snapshot_prequoted = false
        retained = 0L
        execution = 0L
        break
      }
      guard scalar_snapshot_layout(
          @schema.field_count(schema),
          @schema.field_reference_name_bytes(schema),
          rows,
          total_text_bytes=text,
        )
        is Some(snapshot) &&
        @execution.preparation_representation_cost(snapshot.retained) is Some(r) &&
        @execution.preparation_representation_cost(snapshot.temporary)
        is Some(e) else {
        return Err(Policy)
      }
      if r > 9223372036854775807L - retained - 96L {
        return Err(Policy)
      }
      retained += r + 96L
      execution = Int64::max(execution, e)
    }
  }
  if retained > 9223372036854775807L - controls_retained ||
    execution > 9223372036854775807L - publication_projection_execution {
    return Err(Policy)
  }
  let mut total_r = controls_retained + retained
  let mut total_e = Int64::max(
    quote_execution,
    execution + publication_projection_execution,
  )
  // Static row demand is an acceptance upper bound, not the constructor's
  // actual completed material. Keep useful prepaid small envelopes, but do
  // not reject a live Result merely because all future maximums cannot fit.
  // This DATA selects the existing exact-writer path; it grants no capacity.
  // Both this grow and every later constructor still check original current.
  let ledger = owner.ledger.unwrap()
  let limits = @resources.ledger_admission_limits(ledger)
  let usage = @resources.ledger_usage(ledger)
  if snapshot_prequoted &&
    (
      total_r - controls_retained >
      limits.retained_bytes - usage.held_bytes - usage.reserved_retention_bytes ||
      total_e - quote_execution >
      limits.execution_bytes - usage.reserved_execution_bytes
    ) {
    snapshot_prequoted = false
    total_r = controls_retained
    total_e = quote_execution
  }
  match reserve_program_publication_growth(holder, prepared, total_r, total_e) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  // Recheck the exact token after imported callbacks, not merely borrower count.
  guard @resources.preparation_body_borrow_value(holder) is Some(current) &&
    physical_equal(current, prepared) &&
    managed_run_publication_body(owner, prepared) is Ok(_) else {
    return Err(ForeignOriginal)
  }
  let value : ClientProgramPublication = {
    original: None,
    retiring: false,
    publication_definition: owner.publication_definition,
    publication_invocation: owner.publication_invocation,
    row_bound: if plan.runtime_admission {
      plan.publication.map(original => original.rows)
    } else {
      Some(rows)
    },
    snapshot_prequoted,
    sealed_replay,
    replay_workspace: 0L,
    replay_live_key_bound: 0,
    retained_quote: total_r,
    execution_quote: total_e,
    holder,
    capture_started: false,
    capture: None,
    run: Some(captured),
    snapshot: None,
    snapshot_starting: false,
    next_snapshot_index: 0,
    completed_snapshots: [],
  }
  value.original = Some(value)
  owner.publication = Some(value)
  Ok(value)
}

///|
/// Refresh the original admission before any resumed publication constructor.
/// A zero-delta check still rejects stopping, and exact custody is rechecked
/// after the imported callback even while other role borrowers remain live.
fn refresh_publication_original(
  value : ClientProgramPublication,
) -> Result[
  @publication_host.PreparedClientProgram,
  ClientClosedValuesPreparationIssue,
] {
  guard publication_original_body(value) is Some(prepared) else {
    return Err(ForeignOriginal)
  }
  match
    reserve_program_publication_phase(
      value.holder,
      prepared,
      value.retained_quote,
      value.execution_quote,
    ) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  match publication_original_body(value) {
    Some(body) => Ok(body)
    None => Err(ForeignOriginal)
  }
}

///|
/// Internal constructor transition shared by capture and its deterministic
/// capacity tests. Dimensions come only from fixed original-plan recipes.
fn reserve_publication_constructor(
  value : ClientProgramPublication,
  retained_add : Int64,
  temporary : Int64,
) -> Result[Unit, ClientClosedValuesPreparationIssue] {
  guard publication_original_body(value) is Some(prepared) else {
    return Err(ForeignOriginal)
  }
  if retained_add < 0L ||
    temporary < 0L ||
    retained_add > 9223372036854775807L - value.retained_quote ||
    temporary > 9223372036854775807L - publication_projection_execution {
    return Err(Policy)
  }
  let retained = value.retained_quote + retained_add
  let execution = Int64::max(
    value.execution_quote,
    temporary + publication_projection_execution,
  )
  match
    reserve_program_publication_growth(
      value.holder,
      prepared,
      retained,
      execution,
    ) {
    Err(issue) => return Err(issue)
    Ok(_) => {
      value.retained_quote = retained
      value.execution_quote = execution
    }
  }
  guard publication_original_body(value) is Some(_) else {
    return Err(ForeignOriginal)
  }
  Ok(())
}

///|
/// Back only the measured reference-table growth of the current Result.
/// The ordinary publication body still owns retirement of this reservation.
pub fn ClientProgramPublication::reserve_result_reference_growth(
  self : Self,
  retained_add : Int64,
  temporary : Int64,
) -> Result[Unit, ClientClosedValuesPreparationIssue] {
  reserve_publication_constructor(self, retained_add, temporary)
}

///|
// The existing publication failure stays ForeignOriginal when its exact
// manager borrow was returned during currentness. This is one typed Result
// projection, not another check/current call or an error-code whitelist.
fn reserve_program_publication_phase(
  holder : @resources.PreparationBodyBorrow[
    @publication_host.PreparedClientProgram,
  ],
  prepared : @publication_host.PreparedClientProgram,
  retained : Int64,
  execution : Int64,
  refusal? : Ref[@resources.PublicationByteRefusal?],
) -> Result[Unit, ClientClosedValuesPreparationIssue] {
  @resources.reserve_preparation_publication_phase(
    holder,
    prepared,
    retained,
    execution,
    refusal?,
  ).map_err(issue => {
    match issue {
      BorrowReturned => ForeignOriginal
      _ => Capacity(issue)
    }
  })
}

///|
// Capture quantities only for a constructor growth. Currentness-only
// refreshes continue to use the same reserve without a diagnostic slot.
fn reserve_program_publication_growth(
  holder : @resources.PreparationBodyBorrow[
    @publication_host.PreparedClientProgram,
  ],
  prepared : @publication_host.PreparedClientProgram,
  retained : Int64,
  execution : Int64,
) -> Result[Unit, ClientClosedValuesPreparationIssue] {
  let refusal = Ref(None)
  reserve_program_publication_phase(
    holder,
    prepared,
    retained,
    execution,
    refusal~,
  ).map_err(issue => {
    match refusal.val {
      Some(value) => PublicationCapacityExceeded(value)
      None => issue
    }
  })
}

///|
/// Carry the reached capacity refusal without sampling a later Ledger state.
pub fn publication_capacity_failure(
  refusal : @resources.PublicationByteRefusal,
) -> (String, String)? {
  let dimension = match refusal.dimension {
    RetentionLimit => "retained_bytes"
    ExecutionLimit => "execution_bytes"
    _ => return None
  }
  Some(
    (
      "ACTQL_E_EXECUTION_LIMIT",
      "Publication capacity exceeded: \{dimension} limit (requested \{refusal.requested} additional bytes, \{refusal.available} bytes available, limit \{refusal.limit} bytes)",
    ),
  )
}

///|
/// Fund the Journal's original Model material on the same adopted Run. Each
/// returned constructor retains its output on this body through retirement.
pub fn prepare_installed_node_infer_journal_materials(
  owner : ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientProgram,
  request : @publication_host.ClientRequestIdentity,
  material : @publication_host.ClientCapturedInferRunMaterials,
  current : () -> Bool,
) -> Result[
  @publication_host.ClientLocalNodeInferFirstWriteMaterials,
  @publication_host.ClientJournalEncodingIssue,
] {
  guard current() &&
    physical_equal(owner.request, request) &&
    installed_managed_run_compilation_original(owner, prepared)
    is Some(compilation) &&
    @publication_host.client_local_node_infer_first_write_matches_run(
      material, prepared, request, compilation,
    ) &&
    managed_run_publication_body(owner, prepared) is Ok(holder) else {
    return Err(@publication_host.Encoding)
  }
  @publication_host.prepare_client_local_node_infer_first_write_materials(
    material,
    installed_node_journal_material_funding(owner, prepared, holder, current),
    current,
  )
}

///|
pub fn prepare_installed_node_captured_task_journal_materials(
  owner : ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientProgram,
  request : @publication_host.ClientRequestIdentity,
  material : @publication_host.ClientCapturedTaskRunMaterials,
  current : () -> Bool,
) -> Result[
  @publication_host.ClientLocalNodeCapturedTaskFirstWriteMaterials,
  @publication_host.ClientJournalEncodingIssue,
] {
  guard current() &&
    physical_equal(owner.request, request) &&
    managed_run_publication_body(owner, prepared, keyed_content=true)
    is Ok(holder) else {
    return Err(@publication_host.Encoding)
  }
  @publication_host.prepare_client_local_node_captured_task_first_write_materials(
    material,
    installed_node_journal_material_funding(
      owner,
      prepared,
      holder,
      current,
      keyed_content=true,
    ),
    current,
  )
}

///|
/// The adopted keyed Plan carries the original parameter cursor into the
/// first Write. The existing captured Task envelope names the same Run.
pub fn issue_installed_keyed_serialization_journal_materials(
  owner : ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientProgram,
  request : @publication_host.ClientRequestIdentity,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  current : () -> Bool,
  fund : (String, Int32, Int32, Int32) -> Bool,
) -> Result[
  @publication_host.ClientCapturedTaskRunMaterials,
  @publication_host.ClientTaskRunMaterialsIssue,
] {
  fn same_run() -> Bool {
    current() &&
    installed_managed_serialization_run_matches(
      owner, request, prepared, compiled, definition,
    ) &&
    managed_run_publication_body(owner, prepared, keyed_content=true) is Ok(_)
  }
  guard same_run() &&
    owner.content is KeyedContent(selected, _) &&
    selected.journal_parameters is Some(parameters) &&
    @publication_host.client_compiled_run_serialization(compiled)
    is Some(component) else {
    return Err(RunMismatch)
  }
  @publication_host.issue_original_client_captured_task_run_materials(
    request,
    compiled,
    definition,
    parameters,
    (purpose, bytes, nodes, depth) => {
      same_run() && fund(purpose, bytes, nodes, depth) && same_run()
    },
    serialization=Some(component),
  )
}

///|
fn journal_material_funding_extent(
  extent : (Int64, Int64),
  retained : Int64,
  scratch : Int64,
) -> (Int64, Int64)? {
  let (held, peak) = extent
  guard @execution.checked_preparation_add_product(held, retained, 1L)
    is Some(next_held) &&
    @execution.checked_preparation_add_product(next_held, scratch, 1L)
    is Some(next_peak) else {
    return None
  }
  Some((next_held, Int64::max(peak, next_peak)))
}

///|
fn installed_node_journal_material_funding(
  owner : ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientProgram,
  holder : @resources.PreparationBodyBorrow[
    @publication_host.PreparedClientProgram,
  ],
  current : () -> Bool,
  keyed_content~ : Bool = false,
) -> (Int64, Int64) -> Bool {
  (retained, scratch) => {
    guard current() &&
      managed_run_publication_body(owner, prepared, keyed_content~)
      is Ok(actual) &&
      physical_equal(holder, actual) &&
      @resources.preparation_body_borrow_reserved_extents(holder) is Ok(extent) &&
      journal_material_funding_extent(extent, retained, scratch)
      is Some((next_held, next_peak)) &&
      reserve_program_publication_phase(holder, prepared, next_held, next_peak)
      is Ok(_) &&
      current() &&
      managed_run_publication_body(owner, prepared, keyed_content~)
      is Ok(actual) &&
      physical_equal(holder, actual) else {
      return false
    }
    true
  }
}

///|
/// The fixed actual Run supplies its existing private body holder. No caller
/// provides a substitute borrow, raw preparation input or second owner. This
/// is original correspondence DATA; the later Resource grow owns currentness.
fn managed_run_publication_body(
  value : ClientInstalledManagedRun,
  prepared : @publication_host.PreparedClientProgram,
  keyed_content~ : Bool = false,
) -> Result[
  @resources.PreparationBodyBorrow[@publication_host.PreparedClientProgram],
  ClientClosedValuesPreparationIssue,
] {
  guard value.original is Some(original) &&
    physical_equal(original, value) &&
    value.ledger is Some(_) &&
    value.preparation
    is Some(
      PureManaged(_, original_prepared)
      | PreparationContentManaged(_, original_prepared),
    ) &&
    (
      value.preparation is Some(PureManaged(_, _)) ||
      (keyed_content && value.content is KeyedContent(_, Some(_)))
    ) &&
    physical_equal(original_prepared, prepared) &&
    value.preparation_retirement is Some(PurePreparation(custody)) &&
    custody.holder is Some(holder) &&
    !@resources.preparation_body_retirement_started(holder) &&
    @resources.preparation_body_borrow_value(holder) is Some(body) &&
    physical_equal(body, prepared) else {
    return Err(ForeignOriginal)
  }
  Ok(holder)
}

///|
/// Semantic alias retirement only, before returning the Run's same body role.
fn clear_managed_run_publication(value : ClientInstalledManagedRun) -> Unit {
  if value.publication is Some(publication) {
    clear_program_publication(publication)
  }
  value.publication = None
  value.publication_definition = None
  value.publication_invocation = None
}
