///|
#derive(Debug)
pub(all) enum ClientRequestStaticContextIssue {
  Preparation(ClientRequestPreparationIssue)
  Context(@publication_host.ClientStaticExplanationSourceIssue)
  Facts(@publication_host.ClientExplanationFactsIssue)
  Encoding(@encode.EncodeFailure)
  Contract(@publication.PublicationContractIssue)
  Presentation(@publication_host.ClientExplanationNarrativeIssue)
}

///|
/// Preserve the preparation diagnostic used by the original Plan projection.
pub fn ClientRequestStaticContextIssue::plan_terminal_issue(
  self : Self,
) -> ClientRequestTerminalIssue {
  match self {
    Preparation(issue) => Preparation(issue)
    _ => Preparation(Policy)
  }
}

///|
// The deepest Context branch is root/items/Effect set/members/member/
// declaration/contract. Its simultaneous object keys are bounded by the
// complete records: root(5), set(3), member(2), declaration(8), contract(4).
// Siblings reuse the frames. Ordinary measuring output still uses key Maps.
let static_context_measurement_bytes : Int64 = {
  let writer = @encode.measuring_writer_construction_extent(22, 7).unwrap()
  @execution.preparation_representation_cost({
    // Geometry sink and its counters, the nine-word result, and live original
    // source/step/port and output/Effect lookup frames. Include the bound
    // measurement call, remaining-work Ref, typed Options and Result carriers.
    // Include the import, predecessor and exact output lookup frames.
    // Loops borrow each checked item in order.
    record_headers: writer.record_headers + 40L,
    reference_slots: writer.reference_slots + 84L,
    scalar_words: writer.scalar_words + 60L,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  }).unwrap()
}

///|
// Use the same working reservation, including the still-live Plan/Map and
// previous measurement. Current callbacks cannot replace the input or owner
// while the enclosing Request has its existing Selecting latch.
fn[I, P] reserve_static_context_construction(
  capacity : @resources.PreparationCapacity[I, P],
  input : I,
  bytes : Int64,
) -> Result[Unit, ClientRequestStaticContextIssue] {
  let (retained, execution) = match
    @resources.preparation_capacity_working_extents(capacity, input) {
    Ok(value) => value
    Err(issue) => return Err(Preparation(Capacity(issue)))
  }
  guard @execution.checked_preparation_add_product(retained, bytes, 1L)
    is Some(r) &&
    @execution.checked_preparation_add_product(execution, bytes, 1L) is Some(e) else {
    return Err(Preparation(Policy))
  }
  @resources.reserve_working_preparation_phase(capacity, input, r, e).map_err(issue => {
    Preparation(Capacity(issue))
  })
}

///|
fn[I, T] with_request_static_effect_view(
  owner : ClientRequestPreparation[I],
  input : I,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_work : Int32,
  project : (
    @resources.PreparationCapacity[I, ClientInstalledEffectManagedPlan],
    @publication_host.PreparedClientEffectComputation,
    () -> Bool,
    (Int32, Int32, Int32),
  ) -> Result[T, ClientRequestStaticContextIssue],
) -> Result[T, ClientRequestStaticContextIssue] {
  guard owner.input is Some(held) && physical_equal(held, input) else {
    return Err(Preparation(ForeignOriginal))
  }
  let phase = owner.phase
  guard (
      phase == EffectCompiled ||
      (phase == EffectPlanReserved && owner.effect_plan is None)
    ) &&
    owner.effect_capacity is Some(capacity) &&
    owner.compiled_effect is Some(prepared) else {
    return Err(Preparation(WrongPhase))
  }
  if max_bytes < 1 || max_nodes < 1 || max_depth < 1 || max_work < 1 {
    return Err(Preparation(Policy))
  }
  let bytes = Int32::min(max_bytes, 65536)
  let nodes = Int32::min(max_nodes, 8192)
  let depth = Int32::min(max_depth, 64)
  owner.phase = Selecting
  let original_current = () => {
    owner.phase == Selecting &&
    owner.input is Some(held) &&
    physical_equal(held, input) &&
    owner.effect_capacity is Some(working) &&
    physical_equal(working, capacity) &&
    owner.compiled_effect is Some(checked) &&
    physical_equal(checked, prepared)
  }
  preparation_module_call(
    () => {
      let value = match
        project(capacity, prepared, original_current, (bytes, nodes, depth)) {
        Err(issue) => return Err(issue)
        Ok(result) => result
      }
      match
        @resources.check_working_preparation_capacity_current(capacity, input) {
        Err(issue) => Err(Preparation(Capacity(issue)))
        Ok(_) =>
          if original_current() {
            Ok(value)
          } else {
            Err(Preparation(ForeignOriginal))
          }
      }
    },
    () => if owner.phase == Selecting { owner.phase = phase },
  )
}

///|
fn[I] construct_static_effect_context_working(
  capacity : @resources.PreparationCapacity[I, ClientInstalledEffectManagedPlan],
  input : I,
  original : @publication_host.ClientStaticEffectExplanationOriginal,
  prepared : @publication_host.PreparedClientEffectComputation,
  compiled : @publication_host.ClientEffectCompilation,
  source_details : @publication_host.ClientExplanationSourceDetails,
  original_current : () -> Bool,
  limits : (Int32, Int32, Int32),
  max_work : Int32,
) -> Result[String, ClientRequestStaticContextIssue] {
  construct_static_context_working(
    capacity,
    input,
    EffectProjection(original, prepared, compiled),
    source_details,
    original_current,
    limits,
    max_work,
  )
}

///|
fn[I, P] construct_static_context_working(
  capacity : @resources.PreparationCapacity[I, P],
  input : I,
  projection : StaticExplanationProjection,
  source_details : @publication_host.ClientExplanationSourceDetails,
  original_current : () -> Bool,
  limits : (Int32, Int32, Int32),
  max_work : Int32,
) -> Result[String, ClientRequestStaticContextIssue] {
  let (bytes, nodes, depth) = limits
  let entry = static_context_measurement_bytes +
    client_static_plan_quote_construction_bytes()
  match reserve_static_context_construction(capacity, input, entry) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  if !original_current() {
    return Err(Preparation(ForeignOriginal))
  }
  let measured = try {
    let writer = @encode.construction_measuring_writer(bytes, nodes, depth)
    match
      write_static_context_projection(
        projection, source_details, writer, max_work,
      ) {
      Err(issue) => Err(issue)
      Ok(_) => Ok(@encode.finish_construction_measurement(writer))
    }
  } catch {
    issue => Err(@publication_host.Encoding(issue))
  }
  let geometry = match measured {
    Err(issue) => return Err(Context(issue))
    Ok(value) => value
  }
  let (bytes, nodes, depth) = @encode.construction_geometry_usage(geometry)
  guard explanation_read_codec_cost("explanation_context", bytes, nodes, depth)
    is Some(codec) &&
    @encode.text_writer_construction_inventory(bytes, nodes, depth)
    is Some(writer) &&
    @execution.preparation_representation_cost({
      record_headers: writer.record_headers + 1L,
      reference_slots: writer.reference_slots,
      scalar_words: writer.scalar_words,
      owned_utf16_units: writer.owned_utf16_units + bytes.to_int64(),
      owned_wire_bytes: 0L,
    })
    is Some(emission) &&
    @execution.checked_preparation_add_product(codec, emission, 1L)
    is Some(output) else {
    return Err(Preparation(Policy))
  }
  match reserve_static_context_construction(capacity, input, output) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  if !original_current() {
    return Err(Preparation(ForeignOriginal))
  }
  let wire = try {
    let writer = @encode.writer(bytes, nodes, depth)
    match
      write_static_context_projection(
        projection, source_details, writer, max_work,
      ) {
      Err(issue) => return Err(Context(issue))
      Ok(_) => ()
    }
    @encode.finish(writer)
  } catch {
    issue => return Err(Encoding(issue))
  }
  match
    @publication.parse_interactive_run_control_shape(
      "explanation_context", wire, bytes, nodes, depth,
    ) {
    Err(issue) => return Err(Contract(issue))
    Ok(_) => ()
  }
  Ok(wire)
}

///|
fn write_static_context_projection(
  projection : StaticExplanationProjection,
  source_details : @publication_host.ClientExplanationSourceDetails,
  writer : @encode.Writer,
  max_work : Int32,
) -> Result[Unit, @publication_host.ClientStaticExplanationSourceIssue] {
  match projection {
    EffectProjection(original, prepared, compiled) =>
      @publication_host.write_client_static_effect_explanation_context(
        original, prepared, compiled, source_details, writer, max_work,
      )
    PureProjection(original) =>
      @publication_host.write_client_static_pure_explanation_context(
        original, source_details, writer, max_work,
      )
  }
}

///|
/// Construct Context from the retained original static Plan, under the same
/// working Effect Request. The calling Host retains the original Plan backing
/// and authorizes disclosure before entry and again before egress. No payload
/// authority, second compiler, Task, Run or persistence is supplied here.
pub fn[I] construct_request_static_effect_context(
  owner : ClientRequestPreparation[I],
  input : I,
  original : @publication_host.ClientStaticEffectExplanationOriginal,
  compiled : @publication_host.ClientEffectCompilation,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_work : Int32,
) -> Result[String, ClientRequestStaticContextIssue] {
  with_request_static_effect_view(
    owner,
    input,
    max_bytes,
    max_nodes,
    max_depth,
    max_work,
    (capacity, prepared, current, limits) => {
      construct_static_effect_context_working(
        capacity,
        input,
        original,
        prepared,
        compiled,
        ProjectCheckedAcquisitions(static_explanation_effect_graph(prepared)),
        current,
        limits,
        max_work,
      )
    },
  )
}

///|
priv enum StaticExplanationProjection {
  EffectProjection(
    @publication_host.ClientStaticEffectExplanationOriginal,
    @publication_host.PreparedClientEffectComputation,
    @publication_host.ClientEffectCompilation,
  )
  PureProjection(@publication_host.ClientStaticPureExplanationOriginal)
}

///|
fn static_explanation_effect_graph(
  prepared : @publication_host.PreparedClientEffectComputation,
) -> @strategy.CheckedDAG {
  @strategy.checked_effect_computation_graph(
    @publication_host.prepared_client_effect_computation_graph(prepared),
  )
}

///|
// Facts keep their existing closed envelope and storage identity. The paired
// Context remains charged after its construction while both Facts writers,
// admitted geometry and sealed bytes are allocated on the same Request.
fn[I, P] construct_static_facts_working(
  capacity : @resources.PreparationCapacity[I, P],
  input : I,
  projection : StaticExplanationProjection,
  original_current : () -> Bool,
  limits : (Int32, Int32, Int32),
) -> Result[String, ClientRequestStaticContextIssue] {
  let (bytes, nodes, depth) = limits
  guard explanation_capture_measurement_bytes(bytes) is Some(measurement) &&
    @execution.checked_preparation_add_product(
      explanation_capture_entry_control_bytes, measurement, 1L,
    )
    is Some(entry) else {
    return Err(Preparation(Policy))
  }
  match reserve_static_context_construction(capacity, input, entry) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  if !original_current() {
    return Err(Preparation(ForeignOriginal))
  }
  let measured = match projection {
    EffectProjection(original, prepared, compiled) =>
      @publication_host.measure_client_static_effect_explanation_facts(
        original, prepared, compiled, bytes, nodes, depth,
      )
    PureProjection(original) =>
      @publication_host.measure_client_static_pure_explanation_facts(
        original, bytes, nodes, depth,
      )
  }
  let geometry = match measured {
    Err(issue) => return Err(Facts(issue))
    Ok(value) => value
  }
  guard explanation_capture_codec_layout(geometry) is Some(codec) &&
    @execution.preparation_representation_cost(codec.retained) is Some(retained) &&
    @execution.preparation_representation_cost(codec.scratch) is Some(scratch) &&
    @execution.preparation_representation_cost({
      record_headers: 1L,
      reference_slots: 0L,
      scalar_words: 0L,
      owned_utf16_units: geometry.body.0.to_int64(),
      owned_wire_bytes: 0L,
    })
    is Some(body) &&
    @execution.checked_preparation_add_product(retained, scratch, 1L)
    is Some(codec_bytes) &&
    @execution.checked_preparation_add_product(codec_bytes, body, 1L)
    is Some(needed) else {
    return Err(Preparation(Policy))
  }
  match reserve_static_context_construction(capacity, input, needed) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  if !original_current() {
    return Err(Preparation(ForeignOriginal))
  }
  let (bytes, nodes, depth) = geometry.complete
  let result = match projection {
    EffectProjection(original, prepared, compiled) =>
      @publication_host.seal_client_static_effect_explanation_facts(
        original, prepared, compiled, bytes, nodes, depth,
      )
    PureProjection(original) =>
      @publication_host.seal_client_static_pure_explanation_facts(
        original, bytes, nodes, depth,
      )
  }
  result
  .map(@publication.run_evidence_value_json)
  .map_err(issue => Facts(issue))
}

///|
/// Construct Facts and Context from one original Plan projection. This is an
/// internal component, with no public wire envelope. The Host retains the
/// already backed Plan and applies its authorization and complete egress
/// limit before consuming these two closed wires.
pub fn[I] construct_request_static_effect_explanation(
  owner : ClientRequestPreparation[I],
  input : I,
  original : @publication_host.ClientStaticEffectExplanationOriginal,
  compiled : @publication_host.ClientEffectCompilation,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_work : Int32,
) -> Result[(String, String), ClientRequestStaticContextIssue] {
  with_request_static_effect_view(
    owner,
    input,
    max_bytes,
    max_nodes,
    max_depth,
    max_work,
    (capacity, prepared, current, limits) => {
      construct_static_effect_explanation_working(
        capacity,
        input,
        original,
        prepared,
        compiled,
        ProjectCheckedAcquisitions(static_explanation_effect_graph(prepared)),
        current,
        limits,
        max_work,
      )
    },
  )
}

///|
fn[I] construct_static_effect_explanation_working(
  capacity : @resources.PreparationCapacity[I, ClientInstalledEffectManagedPlan],
  input : I,
  original : @publication_host.ClientStaticEffectExplanationOriginal,
  prepared : @publication_host.PreparedClientEffectComputation,
  compiled : @publication_host.ClientEffectCompilation,
  source_details : @publication_host.ClientExplanationSourceDetails,
  current : () -> Bool,
  limits : (Int32, Int32, Int32),
  max_work : Int32,
) -> Result[(String, String), ClientRequestStaticContextIssue] {
  let context = match
    construct_static_effect_context_working(
      capacity, input, original, prepared, compiled, source_details, current, limits,
      max_work,
    ) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  construct_static_facts_working(
    capacity,
    input,
    EffectProjection(original, prepared, compiled),
    current,
    limits,
  ).map(facts => (facts, context))
}

///|
/// Closed structural wires returned together from the original preparation.
/// The Host still owns its disclosure and total transport-byte policy.
pub struct ClientRequestStaticEffectExplanation {
  plan : String
  facts : String
  context : String
}

///|
// During capture both original codecs and their returned wires can coexist.
// Count the retained Map/declared members as part of the same inner value,
// plus fixed capture/return wrappers. The legacy Plan writer has its own
// earlier quote; this is the held projection/validation overlap.
fn static_effect_plan_capture_construction(
  limits : (Int32, Int32, Int32),
) -> Int64? {
  let (bytes, nodes, depth) = limits
  guard explanation_read_codec_cost("plan_view", bytes, nodes, depth)
    is Some(plan) &&
    explanation_read_codec_cost(
      "effectful_static_plan_view", bytes, nodes, depth,
    )
    is Some(effect) &&
    // Seven root keys and eight capability keys can overlap. The
    // quantity object's three keys also fit within the same three frames.
    @encode.measuring_writer_construction_extent(15, 3) is Some(measure) &&
    @execution.preparation_representation_cost(
      // Original computation wire and bounded map accounting stay live
      // while measuring the whole view over the sealed map's exact geometry.
      static_plan_quote_units(
        measure.record_headers + 12L,
        measure.reference_slots + 29L,
        measure.scalar_words + 18L,
      ),
    )
    is Some(controls) &&
    @execution.checked_preparation_add_product(plan, effect, 1L) is Some(codecs) else {
    return None
  }
  @execution.checked_preparation_add_product(codecs, controls, 1L)
}

///|
let static_explanation_context_prefix = "{\"context\":"

///|
let static_explanation_facts_prefix = ",\"facts\":"

///|
let static_explanation_plan_prefix = ",\"plan\":"

///|
let static_explanation_version_suffix = ",\"version\":\"actql-static-explanation/0.1\"}"

///|
fn static_explanation_shell_bytes() -> Int32 {
  static_explanation_context_prefix.length() +
  static_explanation_facts_prefix.length() +
  static_explanation_plan_prefix.length() +
  static_explanation_version_suffix.length()
}

///|
// Count the UTF-8 wire without allocating another copy of any facet.
fn static_explanation_utf8_bytes(wire : String) -> Int32 {
  let mut bytes = 0
  for character in wire {
    let value = character.to_int()
    bytes += if value < 128 {
      1
    } else if value < 2048 {
      2
    } else if value < 65536 {
      3
    } else {
      4
    }
  }
  bytes
}

///|
/// Plan-only and explanation reads prepare the same original. The selected
/// presentation controls only which projection is emitted.
pub(all) enum ClientRequestStaticPresentation {
  StaticPlan(@publication_host.ClientStaticPlanInspection)
  StaticExplanation(
    @publication_host.ClientStaticPlanInspection,
    @publication_host.ClientExplanationLanguage?,
  )
}

///|
pub(all) struct ClientRequestStaticReadOptions {
  limits : (Int32, Int32, Int32)
  max_work : Int32
  model_content_policy_wire : String?
  infers : Array[@publication_host.ClientInferPlanGraph]
  debug_entry_installed : Bool
  sources : ClientStaticSourcePlanning
}

///|
/// A borrowed catalog plans the original acquisitions without acquiring a
/// physical reader. Configuration-only requests have no installed catalog.
pub(all) enum ClientStaticSourcePlanning {
  StaticSourcesUnavailable
  StaticInstalledSources(ClientStaticSourcePlanner)
}

///|
pub type ClientStaticPureSourcePlanner = (
  @publication_host.PreparedClientProgram,
  @publication_host.ClientDirectAcquisitionOccurrences,
  ArrayView[@sourceviews.SourceAcquisitionRoute],
  @planning.QueryEvidenceContracts?,
) -> Result[ClientInstalledCapturePlanSources, ClientInstalledManagedRunIssue]

///|
pub(all) struct ClientStaticModelSourcePlanner {
  requirement : (
    @checked.SourceExecutionSubject,
    @planning.QuerySourceEvidenceFacts,
  ) -> ModelSourceRequirement?
  select : ClientStaticPureSourcePlanner
}

///|
pub(all) struct ClientStaticSourcePlanner {
  protocols : (String, String)?
  contracts : ClientInstalledSequenceContracts
  pure : ClientStaticPureSourcePlanner
  model : (@publication_host.PreparedClientProgram) -> ClientStaticModelSourcePlanner?
  effect : (
    @publication_host.PreparedClientEffectComputation,
    @publication_host.ClientDirectAcquisitionOccurrences,
  ) -> Result[
    (Array[ClientInstalledEffectSourceInput], Array[Int64]),
    ClientInstalledManagedRunIssue,
  ]
}

///|
/// Borrow the exact already-checked computation on its original Request.
/// This prepares metadata only and neither admits a Run nor starts a port.
pub fn[I] request_prepared_static_view(
  owner : ClientRequestPreparation[I],
  input : I,
  manifests : @publication_host.ClientCompilationManifests,
  presentation : ClientRequestStaticPresentation,
  options : ClientRequestStaticReadOptions,
) -> Result[String, ClientRequestStaticContextIssue] {
  guard owner.input is Some(original) && physical_equal(original, input) else {
    return Err(Preparation(ForeignOriginal))
  }
  let (bytes, nodes, depth) = options.limits
  if bytes < 1 || nodes < 1 || depth < 1 || options.max_work < 1 {
    return Err(Preparation(Policy))
  }
  let delivery = (
    Int32::min(bytes, 65536),
    Int32::min(nodes, 8192),
    Int32::min(depth, 64),
  )
  match owner.phase {
    EffectCompiled | EffectPlanReserved =>
      project_request_static_effect(
        owner, input, manifests, presentation, options, delivery,
      )
    ProgramCompiled | ProgramPlanReserved | ModelPlanReserved =>
      project_request_static_pure(
        owner, input, manifests, presentation, options, delivery,
      )
    _ => Err(Preparation(WrongPhase))
  }
}

///|
fn[I] plan_request_static_effect_sources(
  capacity : @resources.PreparationCapacity[I, ClientInstalledEffectManagedPlan],
  input : I,
  prepared : @publication_host.PreparedClientEffectComputation,
  planner : ClientStaticSourcePlanner,
) -> Result[@strategy.CheckedDAG, ClientRequestStaticContextIssue] {
  let original = static_explanation_effect_graph(prepared)
  if @strategy.graph_source_free_inputs_complete(original) {
    return Ok(original)
  }
  guard planner.protocols is Some((query, evidence)) else {
    return Ok(original)
  }
  guard @publication_host.client_effect_direct_acquisition_count(
      prepared, 1000000,
    )
    is Ok(count) &&
    installed_direct_occurrences_layout(count) is Some((_, selectors)) else {
    return Err(Preparation(Policy))
  }
  reserve_static_context_construction(capacity, input, selectors).bind(_ => {
    let direct = match installed_direct_occurrences_owned(Effect(prepared)) {
      Ok(value) => value
      Err(InsufficientCapacity) => return Err(Preparation(Policy))
      Err(_) => return Ok(original)
    }
    guard static_effect_source_workspace(prepared, direct, query, evidence)
      is Some(workspace) else {
      return Err(Preparation(Policy))
    }
    match reserve_static_context_construction(capacity, input, workspace) {
      Err(issue) => return Err(issue)
      Ok(_) => ()
    }
    let (inputs, execution) = match (planner.effect)(prepared, direct) {
      Ok(value) => value
      Err(InsufficientCapacity) => return Err(Preparation(Policy))
      Err(_) => return Ok(original)
    }
    let contracts = planner.contracts
    let (values, fragment, ordered) = installed_sequence_bodies(contracts)
    let (_, _, _, bindings) = match
      prepare_installed_effect_source_inputs(
        prepared,
        inputs,
        query,
        evidence,
        contracts,
        values,
        fragment,
        ordered,
        Some(direct),
        execution,
        None,
      ) {
      Ok(value) => value
      Err(ForeignOriginal) => return Err(Preparation(ForeignOriginal))
      Err(InsufficientCapacity) => return Err(Preparation(Policy))
      Err(_) => return Ok(original)
    }
    let plan = match
      plan_installed_effect_source_decisions(prepared, direct, bindings) {
      Ok(value) => value
      Err(ForeignOriginal) => return Err(Preparation(ForeignOriginal))
      Err(InsufficientCapacity) => return Err(Preparation(Policy))
      Err(_) => return Ok(original)
    }
    reserve_static_context_construction(capacity, input, plan.extent().1).bind(_ => {
      match plan.bind().map_err(installed_source_decision_issue) {
        Ok(value) => Ok(value)
        Err(ForeignOriginal) => Err(Preparation(ForeignOriginal))
        Err(InsufficientCapacity) => Err(Preparation(Policy))
        Err(_) => Ok(original)
      }
    })
  })
}

///|
fn static_effect_source_workspace(
  prepared : @publication_host.PreparedClientEffectComputation,
  direct : @publication_host.ClientDirectAcquisitionOccurrences,
  query : String,
  evidence : String,
) -> Int64? {
  let graph = static_explanation_effect_graph(prepared)
  let count = @publication_host.client_direct_acquisition_occurrence_count(
    direct,
  )
  guard request_whole_source_observer_bytes() is Some(observer) &&
    @row_source_host.row_acquisition_contracts_construction_capacity(
      query.length(),
      evidence.length(),
    )
    is Some(protocols) else {
    return None
  }
  let protocol_bytes = @execution.execution_capacity_execution_bytes(protocols)
  let mut total = observer
  for index in 0..<count {
    guard @publication_host.client_direct_acquisition_occurrence_at(
        direct, index,
      )
      is Some((stage, source, _)) else {
      return None
    }
    let quote = if @publication_host.client_direct_acquisition_binding_at(
        direct, index,
      )
      is Some(@publication_host.CaptureTask(_)) {
      request_checked_query_construction_bytes(graph, stage, source).bind(bytes => {
        @execution.checked_preparation_add_product(bytes, protocol_bytes, 1L)
      })
    } else {
      Some(observer)
    }
    guard quote is Some(bytes) &&
      @execution.checked_preparation_add_product(total, bytes, 1L) is Some(next) else {
      return None
    }
    total = next
  }
  Some(total)
}

///|
fn[I] project_request_static_effect(
  owner : ClientRequestPreparation[I],
  input : I,
  manifests : @publication_host.ClientCompilationManifests,
  presentation : ClientRequestStaticPresentation,
  options : ClientRequestStaticReadOptions,
  delivery : (Int32, Int32, Int32),
) -> Result[String, ClientRequestStaticContextIssue] {
  guard owner.program_data is Some(data) else {
    return Err(Preparation(WrongPhase))
  }
  let (_, nodes, depth) = delivery
  // The original compiler's artifact ceiling is independent of the selected
  // presentation's output bound.
  let limits = (65536, nodes, depth)
  with_request_static_effect_view(
    owner,
    input,
    limits.0,
    nodes,
    depth,
    options.max_work,
    (capacity, prepared, current, bounded) => {
      let graph = static_explanation_effect_graph(prepared)
      match
        reserve_native_static_plan_capacity(
          capacity,
          input,
          data,
          graph,
          bounded.0,
          bounded.1,
          bounded.2,
        ) {
        Err(issue) => return Err(Preparation(issue))
        Ok(_) => ()
      }
      guard current() else { return Err(Preparation(ForeignOriginal)) }
      let source_free_policy = match
        prepare_static_content_policy(
          capacity,
          input,
          graph,
          options.model_content_policy_wire,
          bounded,
        ) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      let compiled = match
        issue_request_static_effect_plan_compilation(
          prepared,
          manifests,
          bounded,
          options.infers,
          source_free_policy,
        ) {
        Err(issue) => return Err(Preparation(issue))
        Ok(value) => value
      }
      guard current() else { return Err(Preparation(ForeignOriginal)) }
      match presentation {
        StaticPlan(_) =>
          @publication_host.client_effectful_static_plan_view(
            prepared,
            compiled,
            delivery.0,
            delivery.1,
            delivery.2,
          ).map_err(_ => Preparation(Policy))
        StaticExplanation(_, language) => {
          let acquisitions = if options.sources
            is StaticInstalledSources(selection) {
            match
              plan_request_static_effect_sources(
                capacity, input, prepared, selection,
              ) {
              Ok(value) => value
              Err(issue) => return Err(issue)
            }
          } else {
            graph
          }
          guard static_effect_plan_capture_construction(bounded)
            is Some(capture) else {
            return Err(Preparation(Policy))
          }
          match
            reserve_static_context_construction(
              capacity,
              input,
              client_static_plan_quote_construction_bytes() + capture,
            ) {
            Err(issue) => return Err(issue)
            Ok(_) => ()
          }
          guard current() else { return Err(Preparation(ForeignOriginal)) }
          let (original, plan) = match
            @publication_host.capture_client_static_effect_explanation_original(
              prepared,
              compiled,
              bounded.0,
              nodes,
              depth,
            ) {
            Err(issue) => return Err(Context(issue))
            Ok(value) => value
          }
          let facets = match
            construct_static_explanation_facets_working(
              capacity,
              input,
              EffectProjection(original, prepared, compiled),
              acquisitions,
              plan,
              current,
              bounded,
              options.max_work,
            ) {
            Err(issue) => return Err(issue)
            Ok(value) => value
          }
          finish_request_static_explanation_output(
            capacity, input, facets, current, delivery, language,
          )
        }
      }
    },
  )
}

///|
fn[I, P] construct_static_explanation_facets_working(
  capacity : @resources.PreparationCapacity[I, P],
  input : I,
  projection : StaticExplanationProjection,
  acquisitions : @strategy.CheckedDAG,
  plan : String,
  current : () -> Bool,
  limits : (Int32, Int32, Int32),
  max_work : Int32,
) -> Result[
  ClientRequestStaticEffectExplanation,
  ClientRequestStaticContextIssue,
] {
  let context = match
    construct_static_context_working(
      capacity,
      input,
      projection,
      ProjectCheckedAcquisitions(acquisitions),
      current,
      limits,
      max_work,
    ) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  let facts = match
    construct_static_facts_working(capacity, input, projection, current, limits) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  Ok({ plan, facts, context, })
}

///|
fn[I, P] finish_request_static_explanation_output(
  capacity : @resources.PreparationCapacity[I, P],
  input : I,
  facets : ClientRequestStaticEffectExplanation,
  current : () -> Bool,
  limits : (Int32, Int32, Int32),
  language : @publication_host.ClientExplanationLanguage?,
) -> Result[String, ClientRequestStaticContextIssue] {
  let (bytes, nodes, depth) = limits
  let extent = static_explanation_shell_bytes() +
    static_explanation_utf8_bytes(facets.plan) +
    static_explanation_utf8_bytes(facets.facts) +
    static_explanation_utf8_bytes(facets.context)
  if extent > bytes {
    return Err(Encoding(@encode.OutputLimit))
  }
  // The original wires stay held while the aggregate writer, returned
  // text and closed arbitrary-wire validator overlap. Use the same
  // working capacity and keep the additional bound until cleanup.
  guard result_read_data_cost(
      16L,
      6L * extent.to_int64(),
      2L * extent.to_int64(),
    )
    is Some(output) &&
    explanation_read_codec_cost("static_explanation_view", extent, nodes, depth)
    is Some(codec) &&
    @execution.checked_preparation_add_product(output, codec, 1L)
    is Some(delivery) else {
    return Err(Preparation(Policy))
  }
  match reserve_static_context_construction(capacity, input, delivery) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  guard current() else { return Err(Preparation(ForeignOriginal)) }
  let builder = StringBuilder(capacity=extent)
  builder.write_string(static_explanation_context_prefix)
  builder.write_string(facets.context)
  builder.write_string(static_explanation_facts_prefix)
  builder.write_string(facets.facts)
  builder.write_string(static_explanation_plan_prefix)
  builder.write_string(facets.plan)
  builder.write_string(static_explanation_version_suffix)
  let wire = builder.to_string()
  let admitted = match
    @publication.parse_interactive_run_control_shape(
      "static_explanation_view", wire, extent, nodes, depth,
    ) {
    Err(issue) => return Err(Contract(issue))
    Ok(value) => value
  }
  match language {
    None => Ok(wire)
    Some(selected) =>
      render_working_static_explanation(
        capacity, input, admitted, current, bytes, nodes, depth, selected,
      )
  }
}

///|
fn[I, P] render_working_static_explanation(
  capacity : @resources.PreparationCapacity[I, P],
  input : I,
  view : @identity.CanonicalValue,
  current : () -> Bool,
  bytes : Int32,
  nodes : Int32,
  depth : Int32,
  language : @publication_host.ClientExplanationLanguage,
) -> Result[String, ClientRequestStaticContextIssue] {
  guard @identity.object_field(view, "facts") is Some(facts) &&
    @identity.object_field(view, "context") is Some(context) &&
    @identity.object_field(facts, "steps") is Some(@identity.Array(steps)) &&
    @identity.object_field(context, "items") is Some(@identity.Array(items)) &&
    @identity.object_field(view, "plan") is Some(plan) &&
    @publication_host.explanation_narrative_map(plan) is Some(map) else {
    return Err(Presentation(InvalidExplanation))
  }
  // Bound the separate Context/step buffers, predicate cache/active/depth
  // vectors, join port/source indices and recursive frames from the admitted
  // tree. Each append debits
  // the character budget before copying. Include the builder and final text
  // for the complete CLI reply while the original wires and decoded view live.
  let originals = @identity.array_count(steps).to_int64() +
    @identity.array_count(items).to_int64()
  guard result_read_data_cost(
      12L * nodes.to_int64() + 4L * depth.to_int64() + 20L * originals + 192L,
      8L * bytes.to_int64(),
      2L * bytes.to_int64(),
    )
    is Some(layout) else {
    return Err(Preparation(Policy))
  }
  match reserve_static_context_construction(capacity, input, layout) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  guard current() else { return Err(Preparation(ForeignOriginal)) }
  let narrative = @publication_host.render_client_explanation_narrative(
    facts,
    Some(context),
    language,
    bytes,
    logical_map=Some(map),
  ) catch {
    issue => return Err(Presentation(issue))
  }
  let heading = match language {
    English => "Logical dependencies"
    Japanese => "論理的な依存関係"
  }
  let mut extent = static_explanation_utf8_bytes(heading) +
    static_explanation_utf8_bytes(narrative.summary) +
    1
  for line in narrative.context {
    extent += static_explanation_utf8_bytes(line) + 1
  }
  for line in narrative.steps {
    extent += static_explanation_utf8_bytes(line) + 1
  }
  if extent > bytes {
    return Err(Encoding(@encode.OutputLimit))
  }
  let report = StringBuilder(capacity=extent)
  report.write_string(narrative.summary)
  report.write_char('\n')
  for line in narrative.context {
    report.write_string(line)
    report.write_char('\n')
  }
  report.write_string(heading)
  for line in narrative.steps {
    report.write_char('\n')
    report.write_string(line)
  }
  Ok(report.to_string())
}

///|
/// Static readers use the same checked policy purpose and fund the original
/// admission before the compiler can construct their Content component.
fn[I, P] prepare_static_content_policy(
  capacity : @resources.PreparationCapacity[I, P],
  input : I,
  graph : @strategy.CheckedDAG,
  original : String?,
  limits : (Int32, Int32, Int32),
) -> Result[
  @publication.CapturedEffectDependencyBody?,
  ClientRequestStaticContextIssue,
] {
  if !@publication_host.checked_client_content_requires_source_free_policy(
      graph,
    ) {
    return Ok(None)
  }
  guard original is Some(wire) &&
    serialization_source_free_policy_construction_cost(wire) is Some(bytes) else {
    return Err(Preparation(Policy))
  }
  reserve_static_context_construction(capacity, input, bytes).bind(_ => {
    @publication_host.admit_source_free_result_policy_body(
      "sha256:" + @sha.hex(@utf8.encode(wire)),
      wire,
      limits.0,
      limits.1,
      limits.2,
    )
    .map(policy => Some(policy))
    .map_err(_ => Preparation(Policy))
  })
}
