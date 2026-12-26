///|
fn referenced_fields(
  limits : @catalog.DescribeLimits,
) -> @installed_effect.CatalogLimits {
  {
    max_bytes: limits.max_bytes,
    max_nodes: limits.max_nodes,
    max_depth: limits.max_depth,
    max_fields: limits.max_fields,
    max_name_units: limits.max_name_units,
  }
}

///|
fn sf_read_observation_construction_inventory(
  limits : @catalog.DescribeLimits,
  max_observation_bytes : Int32,
  binding_units : Int32,
  resource_units : Int32,
  source_nodes~ : Int32? = None,
) -> @execution.PreparationExecutionInventory? {
  @installed_effect.referenced_observation_inventory(
    referenced_fields(limits),
    max_observation_bytes,
    binding_units,
    resource_units,
    source_nodes~,
  )
}

///|
/// The existing named Describe constructor, including its retained evidence,
/// normalizing parser, native metadata, binding projection and recovery peak.
/// An Effect metadata occurrence consumes these SAME Owner quantities; this
/// supplies neither HTTP/secret backing nor a Run, read decision or grant.
pub fn named_describe_construction_capacity(
  describe : @catalog.DescribeLimits,
  max_observation_bytes : Int32,
  binding_units : Int32,
  resource_units : Int32,
  source_geometry~ : @source.JsonSourceGeometry? = None,
) -> @execution.ExecutionCapacity? {
  guard sf_read_observation_construction_inventory(
      describe,
      max_observation_bytes,
      binding_units,
      resource_units,
      source_nodes=source_geometry.map(geometry => geometry.node_upper),
    )
    is Some(inventory) else {
    return None
  }
  @execution.preparation_execution_capacity(inventory)
}

///|
/// Lexical geometry of this original received body only. Its caller funds the
/// decoded Source String and fixed preflight controls before entering here.
/// This neither validates Describe grammar nor supplies metadata/authority;
/// a refused preflight leaves the original consumer's full envelope intact.
pub fn named_describe_response_geometry(
  body : Bytes,
  limits : @catalog.DescribeLimits,
) -> @source.JsonSourceGeometry? {
  if body.length() > limits.max_bytes {
    return None
  }
  let text = @utf8.decode(body[:], ignore_bom=false) catch { _ => return None }
  let preflight = match
    @source.start_json_source_preflight(text, {
      max_input_bytes: limits.max_bytes,
      max_nodes: limits.max_nodes,
      max_depth: limits.max_depth,
    }) {
    Ok(value) => value
    Err(_) => return None
  }
  defer @source.cancel_json_source_preflight(preflight)
  for tick = 0 {
    match @source.advance_json_source_preflight(preflight, 4096) {
      Ok(JsonSourceContinue(..)) => continue tick + 1
      Ok(JsonSourceReady(geometry, ..)) => break Some(geometry)
      _ => break None
    }
  }
}

///|
fn sf_effect_describe_input_capacity(
  describe : @catalog.DescribeLimits,
  observation_bytes : Int32,
  binding_units : Int32,
  resource_units : Int32,
  response_bytes : Int32,
  source_geometry : @source.JsonSourceGeometry?,
) -> @execution.ExecutionCapacity? {
  if response_bytes < 0 || response_bytes > describe.max_bytes {
    return None
  }
  let bytes = Int32::max(1, response_bytes)
  named_describe_construction_capacity(
    {
      ..describe,
      max_bytes: bytes,
      max_nodes: Int32::min(describe.max_nodes, bytes),
    },
    observation_bytes,
    binding_units,
    resource_units,
    source_geometry~,
  )
}
