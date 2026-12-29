///|
fn effect_context_dependency_roots(
  local_sources : Array[@json.CanonicalValue],
  inventory : @json.CanonicalValue,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  work~ : ((Int32) -> Bool)? = None,
) -> Result[Array[CapturedEffectDependencyBody], CapturedEffectDependencyIssue] {
  let roots : Array[CapturedEffectDependencyBody] = []
  let seen : Map[String, Bool] = Map([])
  for source in local_sources {
    guard @json.object_field(source, "invocation") is Some(invocation) &&
      @json.object_field(invocation, "observation_cids") is Some(observations) &&
      evidence_string_array(observations) is Some(observations) &&
      @json.object_field(source, "derivation") is Some(derivation) &&
      @json.object_field(derivation, "input_relation_cids") is Some(relations) &&
      evidence_string_array(relations) is Some(relations) else {
      return Err(InvalidBody)
    }
    // Check each Values member against its own recorded Result, even when
    // several members borrow that Result. Deduplicate only after comparing
    // the full body. Values with no recorded dependencies keep no root.
    let recorded = if observations.is_empty() && relations.is_empty() {
      match
        effect_context_recorded_source_free_result(source, inventory, work) {
        Ok(Some(body)) => Some(body)
        Ok(None) => continue
        Err(issue) => return Err(issue)
      }
    } else {
      None
    }
    guard @json.object_field(source, "artifact") is Some(artifact) &&
      @json.object_field(source, "definition") is Some(definition) &&
      captured_local_definition_source(
        definition, max_bytes, max_nodes, max_depth,
      )
      is Some(relation_source) &&
      canonical_value_wire(artifact, max_bytes, max_nodes, max_depth)
      is Some(wire) else {
      return Err(InvalidBody)
    }
    if recorded is Some(body) {
      if !dependency_validation_work(work, wire.length()) {
        return Err(ReferenceLimit)
      }
      if !captured_effect_dependency_wire_matches(
          body, wire, max_bytes, max_nodes, max_depth,
        ) {
        return Err(InvalidBody)
      }
    }
    let root = match
      admit_publication_effect_dependency_body(
        match relation_source {
          Result(_) => "result_artifact"
          TableInput(_) => "table_input_artifact"
        },
        wire,
        max_bytes,
        max_nodes,
        max_depth,
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    let key = dependency_key(root.node.kind, root.node.identity)
    if !seen.contains(key) {
      seen[key] = true
      roots.push(root)
    }
  }
  Ok(roots)
}

///|
fn effect_context_recorded_source_free_result(
  source : @json.CanonicalValue,
  inventory : @json.CanonicalValue,
  work : ((Int32) -> Bool)?,
) -> Result[@json.CanonicalValue?, CapturedEffectDependencyIssue] {
  guard @json.object_field(source, "definition") is Some(definition) &&
    evidence_string(definition, "version") ==
    Some("actql-local-result-definition/0.1") &&
    @json.object_field(source, "artifact") is Some(artifact) &&
    evidence_string(artifact, "result_artifact_cid") is Some(cid) &&
    valid_contract_cid(cid) else {
    return Ok(None)
  }
  guard inventory is @json.Array(entries) else { return Err(InvalidBody) }
  for index in 0..<@json.array_count(entries) {
    if !dependency_validation_work(work, 1 + cid.length()) {
      return Err(ReferenceLimit)
    }
    let entry = @json.array_at(entries, index).unwrap()
    if evidence_string(entry, "kind") == Some("result_artifact") &&
      evidence_string(entry, "cid") == Some(cid) {
      guard @json.object_field(entry, "body") is Some(body) else {
        return Err(InvalidBody)
      }
      return Ok(Some(body))
    }
  }
  Ok(None)
}

///|
fn effect_context_dependency_limits(
  max_bytes : Int32,
) -> CapturedEffectDependencyLimits {
  {
    max_entries: 4096,
    max_total_bytes: Int32::min(max_bytes, 16777216),
    max_depth: 64,
    max_references: 65536,
  }
}

///|
/// The existing captured local source inventory, not caller-authored roots,
/// selects the exact dependency closure. Missing inventory is never repaired.
fn admit_effect_context_dependencies(
  local_sources : Array[@json.CanonicalValue],
  wire : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[CapturedEffectDependencyInventory, CapturedEffectDependencyIssue] {
  let limits = effect_context_dependency_limits(max_bytes)
  let inventory = match
    parse_contract_wire(wire, limits.max_total_bytes, max_nodes, max_depth) {
    Ok(value) => value
    Err(_) => return Err(InvalidBody)
  }
  let roots = match
    effect_context_dependency_roots(
      local_sources, inventory, max_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  admit_captured_effect_dependency_inventory_material(
    inventory, wire, roots, limits, max_nodes, max_depth,
  )
}

///|
/// Adapter admission derives roots from exact captured local source tokens.
/// It cannot replace those roots with an adapter-supplied CID list.
pub fn admit_captured_effect_source_dependencies(
  sources : Array[CapturedLocalEffectSourceEvidence],
  wire : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[CapturedEffectDependencyInventory, CapturedEffectDependencyIssue] {
  admit_effect_context_dependencies(
    sources.map(source => source.value),
    wire,
    max_bytes,
    max_nodes,
    max_depth,
  )
}

///|
fn captured_effect_context_dependency_inputs(
  context : @json.CanonicalValue,
) -> (Array[(String, @json.CanonicalValue)], @json.CanonicalValue)? {
  guard @json.object_field(context, "effect_source_local_inventory")
    is Some(local_sources) &&
    object_fields(local_sources) is Ok(entries) &&
    @json.object_field(context, "effect_dependency_inventory")
    is Some(inventory) else {
    return None
  }
  Some((entries, inventory))
}

///|
// Compare the immutable original using the same canonical encoder and limits
// as the issuer, without retaining another envelope or artifact wire.
fn captured_effect_dependency_wire_matches(
  value : @json.CanonicalValue,
  original : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Bool {
  try {
    let writer = @encode.comparing_writer(
      original, max_bytes, max_nodes, max_depth,
    )
    defer @encode.cancel_writer(writer)
    @json.emit_value(value, writer)
    @encode.finish_comparison_usage(writer).0
  } catch {
    _ => false
  }
}

///|
fn captured_effect_context_dependencies_valid(
  context : @json.CanonicalValue,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  prepared~ : CapturedEffectDependencyInventory? = None,
) -> Bool {
  guard captured_effect_context_dependency_inputs(context)
    is Some((entries, inventory)) else {
    return false
  }
  if prepared is Some(original) {
    return captured_effect_dependency_wire_matches(
        inventory,
        original.wire,
        max_bytes,
        max_nodes,
        max_depth,
      ) &&
      captured_effect_dependency_source_values_match(
        ContextSources(entries),
        original,
        max_bytes,
        max_nodes,
        max_depth,
      )
  }
  guard canonical_value_wire(inventory, max_bytes, max_nodes, max_depth)
    is Some(wire) else {
    return false
  }
  admit_effect_context_dependencies(
    entries.map(entry => entry.1),
    wire,
    max_bytes,
    max_nodes,
    max_depth,
  )
  is Ok(_)
}

///|
// The body was already fully admitted. Compare actual captured root material
// with that typed body's canonical original, avoiding another parse/hash/graph.
pub fn captured_effect_context_dependency_roots_match(
  context : @json.CanonicalValue,
  inventory : CapturedEffectDependencyInventory,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Bool {
  guard @json.object_field(context, "effect_source_local_inventory")
    is Some(sources) &&
    object_fields(sources) is Ok(sources) else {
    return false
  }
  captured_effect_dependency_source_values_match(
    ContextSources(sources),
    inventory,
    max_bytes,
    max_nodes,
    max_depth,
  )
}

///|
priv enum CapturedDependencySourceValues {
  ContextSources(Array[(String, @json.CanonicalValue)])
  AdmittedSources(Array[CapturedLocalEffectSourceEvidence])
}

///|
pub fn captured_effect_dependency_sources_match(
  sources : Array[CapturedLocalEffectSourceEvidence],
  inventory : CapturedEffectDependencyInventory,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Bool {
  captured_effect_dependency_source_values_match(
    AdmittedSources(sources),
    inventory,
    max_bytes,
    max_nodes,
    max_depth,
  )
}

///|
fn captured_effect_dependency_source_values_match(
  sources : CapturedDependencySourceValues,
  inventory : CapturedEffectDependencyInventory,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Bool {
  let expected : Map[String, CapturedEffectDependencyBody] = Map([])
  let found : Map[String, Bool] = Map([])
  for root in inventory.roots {
    expected[dependency_key(root.node.kind, root.node.identity)] = root
  }
  let count = match sources {
    ContextSources(values) => values.length()
    AdmittedSources(values) => values.length()
  }
  for index in 0..<count {
    let source = match sources {
      ContextSources(values) => values[index].1
      AdmittedSources(values) => values[index].value
    }
    guard @json.object_field(source, "invocation") is Some(invocation) &&
      @json.object_field(invocation, "observation_cids") is Some(observations) &&
      evidence_string_array(observations) is Some(observations) &&
      @json.object_field(source, "derivation") is Some(derivation) &&
      @json.object_field(derivation, "input_relation_cids") is Some(relations) &&
      evidence_string_array(relations) is Some(relations) else {
      return false
    }
    let source_free = observations.is_empty() && relations.is_empty()
    if source_free && expected.is_empty() {
      continue
    }
    guard @json.object_field(source, "artifact") is Some(artifact) &&
      @json.object_field(source, "definition") is Some(definition) &&
      evidence_string(artifact, "result_artifact_cid") is Some(cid) else {
      return false
    }
    let kind = match evidence_string(definition, "version") {
      Some("actql-local-result-definition/0.1") => "result_artifact"
      Some("actql-local-table-input-definition/0.1") => "table_input_artifact"
      _ => return false
    }
    let key = dependency_key(kind, cid)
    if source_free && (kind != "result_artifact" || !expected.contains(key)) {
      continue
    }
    guard expected.get(key) is Some(original) &&
      captured_effect_dependency_wire_matches(
        artifact,
        original.wire,
        max_bytes,
        max_nodes,
        max_depth,
      ) else {
      return false
    }
    found[key] = true
  }
  found.length() == expected.length()
}

///|
fn admitted_dependency_list_count(value : @json.CanonicalValue?) -> Int32? {
  guard value is Some(@json.Array(items)) else { return None }
  let count = @json.array_count(items)
  for index in 0..<count {
    if !(@json.array_at(items, index) is Some(@json.String(_))) {
      return None
    }
  }
  Some(count)
}

///|
/// Bind one typed root per original admitted local Source, in capture order,
/// before the envelope issuer runs. Non-dependent Sources contribute no root.
/// Re-check their actual closure on the same bodies when that removes a root.
pub fn bind_aligned_prepared_effect_dependency_sources(
  prepared : PreparedCapturedEffectDependencyInventory,
  sources : Array[CapturedLocalEffectSourceEvidence],
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  PreparedCapturedEffectDependencyInventory,
  CapturedEffectDependencyIssue,
] {
  if sources.length() != prepared.roots.length() {
    return Err(InvalidBody)
  }
  let selected : Array[CapturedEffectDependencyBody] = []
  for index, source in sources {
    guard @json.object_field(source.value, "invocation") is Some(invocation) &&
      admitted_dependency_list_count(
        @json.object_field(invocation, "observation_cids"),
      )
      is Some(observations) &&
      @json.object_field(source.value, "derivation") is Some(derivation) &&
      admitted_dependency_list_count(
        @json.object_field(derivation, "input_relation_cids"),
      )
      is Some(relations) else {
      return Err(InvalidBody)
    }
    if observations == 0 && relations == 0 {
      continue
    }
    guard @json.object_field(source.value, "artifact") is Some(artifact) &&
      @json.object_field(source.value, "definition") is Some(definition) else {
      return Err(InvalidBody)
    }
    let kind = match evidence_string(definition, "version") {
      Some("actql-local-result-definition/0.1") => "result_artifact"
      Some("actql-local-table-input-definition/0.1") => "table_input_artifact"
      _ => return Err(InvalidBody)
    }
    let root = prepared.roots[index]
    if root.node.kind != kind {
      return Err(WrongDependencyKind)
    }
    if evidence_string(artifact, "result_artifact_cid") !=
      Some(root.node.identity) {
      return Err(MissingDependency)
    }
    if !captured_effect_dependency_wire_matches(
        artifact,
        root.wire,
        max_bytes,
        max_nodes,
        max_depth,
      ) {
      return Err(InvalidBody)
    }
    selected.push(root)
  }
  if selected.length() == prepared.roots.length() {
    return Ok(prepared)
  }
  dependency_inventory_validate_size(
    prepared.bodies,
    selected,
    prepared.geometry.bytes,
    prepared.limits,
  ).map(_ => { ..prepared, roots: selected.copy(), })
}
