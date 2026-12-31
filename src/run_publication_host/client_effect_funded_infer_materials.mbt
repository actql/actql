///|
// SAME immutable Model execution original: canonical bytes/nodes were retained
// at its original admission. Reading depth borrows its existing cursor metrics.
fn client_effect_funded_execution_wire(
  execution : @environment.ModelExecutionContract,
  fund : (String, Int32, Int32, Int32) -> Bool,
) -> Result[String, ClientEffectRunMaterialsIssue] {
  let original = @environment.model_execution_source(execution)
  let usage = @environment.model_execution_usage(execution)
  client_effect_funded_material_input(
    "model_execution",
    (usage.0, usage.1, Int32::max(1, @decode.admission_usage(original).depth)),
    writer => @syntax.emit_admitted_source_value(original, writer),
    fund,
  )
}

///|
// This already-issued Effect compiler owns the complete Model inventory. Fund
// its two metadata projection arrays and final writer BEFORE enumeration; no
// graph compiler is rerun to compare the bytes of an immutable original.
fn client_effect_funded_infer_inventory(
  compilation : ClientEffectCompilation,
  fund : (String, Int32, Int32, Int32) -> Bool,
) -> Result[String, ClientEffectRunMaterialsIssue] {
  client_funded_infer_inventory(
    compilation.compiled,
    () => client_effect_compilation_infer_originals(compilation),
    fund,
  )
}

///|
// Shared metadata-only projection of an already-issued original inventory.
// Its family retains the nominal occurrence check; no compiler is rerun.
fn client_funded_infer_inventory(
  compilation : ClientTaskCompilation,
  original_parts : () -> Array[(ClientInferPlanGraph, ClientInferOccurrence)]?,
  fund : (String, Int32, Int32, Int32) -> Bool,
) -> Result[String, ClientEffectRunMaterialsIssue] {
  let owner = compilation.owner
  let components = compilation.infers
  let count = components.length().to_int64()
  // Per entry: seven fixed keys, CID/kind and three Int decimal spellings,
  // quotes, commas and object punctuation fit 304 UTF16 units. Each retained
  // execution/profile unit needs at most six UTF8 bytes when JSON-quoted.
  let mut units = 304L * count
  for graph in components {
    guard @execution.checked_preparation_add_product(
        units,
        @environment.model_execution_usage(graph.execution).0.to_int64(),
        1L,
      )
      is Some(next) else {
      return Err(Input(MaterialsConstructionRefused("model_inventory")))
    }
    units = next
    if graph.keyed is Some(keyed) {
      guard @execution.checked_preparation_add_product(
          units,
          @publication.publication_contract_json(keyed.profile)
          .length()
          .to_int64(),
          1L,
        )
        is Some(next) else {
        return Err(Input(MaterialsConstructionRefused("model_inventory")))
      }
      units = next
    }
  }
  guard count > 1L &&
    @execution.checked_preparation_add_product(2L, units, 6L) is Some(bytes) &&
    @execution.checked_preparation_add_product(1L, count, 8L) is Some(nodes) &&
    bytes < 2147483647L &&
    nodes < 2147483647L else {
    return Err(Input(MaterialsConstructionRefused("model_inventory")))
  }
  if !fund("model_inventory", bytes.to_int(), nodes.to_int(), 2) {
    return Err(Input(MaterialsConstructionRefused("model_inventory")))
  }
  guard original_parts() is Some(originals) else {
    return Err(Compilation(ForeignInferOwner))
  }
  try {
    let writer = @encode.writer(bytes.to_int(), nodes.to_int(), 2)
    @encode.begin_array(writer)
    for index in 0..<originals.length() {
      let (graph, occurrence) = originals[index]
      // The private issued-graph pin is stronger than reconstructing a new
      // graph from mutable copied fields and comparing its wire afterward.
      if !physical_equal(graph, components[index]) ||
        !client_funded_graph_original_bindings(compilation, index, graph) ||
        client_infer_graph_original_parts(
          graph,
          owner,
          graph.graph_wire_bytes,
          graph.graph_wire_nodes,
          graph.graph_wire_depth,
        )
        is None {
        return Err(Compilation(ForeignInferOwner))
      }
      let body = match
        client_effect_funded_execution_wire(graph.execution, fund) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      let (task, stage, step) = client_infer_occurrence_coordinates(occurrence)
      @encode.begin_object(writer)
      @encode.key(writer, "execution_contract_cid")
      @encode.string_value(
        writer,
        @environment.model_execution_cid(graph.execution),
      )
      @encode.key(writer, "execution_contract_json")
      @encode.string_value(writer, body)
      if graph.keyed is Some(component) {
        let kind = @publication.publication_contract_name(component.profile)
        guard kind == "native_file_content_read" ||
          kind == "declared_file_content_read" ||
          kind == "installed_row_source_read" else {
          return Err(Input(MaterialsEvidence("infer_execution_contracts")))
        }
        @encode.key(writer, "native_read_profile")
        @encode.string_value(
          writer,
          @publication.publication_contract_json(component.profile),
        )
        @encode.key(writer, "native_read_profile_kind")
        @encode.string_value(writer, kind)
      }
      for (name, value) in [("stage", stage), ("step", step), ("task", task)] {
        @encode.key(writer, name)
        @encode.number_value(writer, value.to_double())
      }
      @encode.end_object(writer)
    }
    @encode.end_array(writer)
    Ok(@encode.finish(writer))
  } catch {
    issue => Err(Input(MaterialsEncoding("model_inventory", issue)))
  }
}

///|
fn client_funded_plan_text(
  value : @canonical.CanonicalValue,
  name : String,
) -> String? {
  match @canonical.object_field(value, name) {
    Some(@canonical.String(value)) => Some(value)
    _ => None
  }
}

///|
// A Model component owns its own barrier. The enclosing compilation retained
// the Model at this index only after validating the shared Lookup Task.
fn client_funded_graph_original_bindings(
  compilation : ClientTaskCompilation,
  index : Int32,
  graph : ClientInferPlanGraph,
) -> Bool {
  guard physical_equal(graph.owner, compilation.owner) else { return false }
  let mut model = false
  for node in graph.graph_nodes {
    if client_funded_plan_text(node, "profile_id") != Some("actql-infer/0.1") {
      continue
    }
    guard !model &&
      @canonical.object_field(node, "barrier") is Some(body) &&
      client_funded_plan_text(body, "barrier_cid") == Some(graph.barrier_cid) &&
      client_funded_plan_text(body, "model_execution_contract_cid") ==
      Some(@environment.model_execution_cid(graph.execution)) &&
      client_funded_plan_text(body, "model_task_contract_cid") ==
      Some(
        @environment.model_task_identity(
          @environment.model_execution_task(graph.execution),
        ).2,
      ) else {
      return false
    }
    model = true
  }
  model &&
  (match compilation.lookup_bound_infers.bind(originals => originals.get(index)) {
    None => graph.keyed is None
    Some(original) => physical_equal(original, graph)
  })
}

///|
// The exact shared Lookup is verified against the canonical Plan during its
// compilation, while that original tree is still borrowed by the issuer.
fn client_compiled_lookup_original_matches(
  prepared : PreparedClientProgram,
  graph : @canonical.CanonicalValue,
  component : ClientKeyedPlanComponent,
) -> Bool {
  let original = component.original
  let fragments = original.fragments
  let acquisition = fragments.acquisition
  guard @canonical.object_field(graph, "nodes") is Some(@canonical.Array(nodes)) &&
    physical_equal(fragments.program, prepared) &&
    client_keyed_plan_program_matches(acquisition, prepared) &&
    physical_equal(fragments.preparation, acquisition.owner) &&
    physical_equal(original.policies.original, acquisition.check) &&
    check_client_keyed_native_acquisition_profile(
      acquisition,
      component.profile,
    )
    is Ok(_) &&
    @publication.file_read_profile_contract_bindings(component.profile)
    is Some((source, request, _)) &&
    request == original.request_schema_cid &&
    @environment.lookup_execution_policy(
      @acquisition.lookup_bounds_policy(acquisition.binding.bounds),
    )
    is Some(execution) &&
    @environment.lookup_execution_cid(execution) ==
    original.lookup_execution_cid &&
    component.barrier.node_id == original.barrier_id &&
    component.barrier.output_contract_cid == original.output_contract_cid else {
    return false
  }
  let mut found = false
  for node in @canonical.array_values(nodes) {
    if client_funded_plan_text(node, "node_id") !=
      Some(component.barrier.node_id) {
      continue
    }
    guard !found &&
      client_funded_plan_text(node, "profile_id") == Some("actql-lookup/0.1") &&
      @canonical.object_field(node, "barrier") is Some(body) &&
      client_funded_plan_text(body, "barrier_id") == Some(original.barrier_id) &&
      client_funded_plan_text(body, "barrier_cid") ==
      Some(component.barrier.logical_cid) &&
      client_funded_plan_text(body, "source_view_contract_cid") == Some(source) &&
      client_funded_plan_text(body, "request_schema_cid") == Some(request) &&
      client_funded_plan_text(body, "output_contract_cid") ==
      Some(original.output_contract_cid) &&
      client_funded_plan_text(body, "lookup_execution_cid") ==
      Some(original.lookup_execution_cid) else {
      return false
    }
    found = true
  }
  found
}
