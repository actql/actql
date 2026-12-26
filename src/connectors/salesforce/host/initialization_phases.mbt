///|
/// Dimensions come from the SAME recovered typed observation. They are
/// representation DATA, not a new Describe, observation or authority. No
/// parser runs here and no input body/identity is reconstructed from them.
pub fn initialization_declaration_construction_capacity(
  dimensions : Array[Int32],
  observation_units : Int32,
  name_lengths : Array[Int32],
  binding_units : Int32,
  connector_units : Int32,
  revision_units : Int32,
  describe : @catalog.DescribeLimits,
  max_observation_bytes : Int32,
  limits : @catalog.DeclarationLimits,
  resource_catalog~ : Bool = false,
) -> @execution.ExecutionCapacity? {
  if dimensions.length() != 2 * name_lengths.length() {
    return None
  }
  let fields = []
  let text = []
  let nodes = []
  for index in 0..<name_lengths.length() {
    fields.push(dimensions[2 * index])
    text.push(dimensions[2 * index + 1])
    nodes.push(1)
  }
  // The existing declaration/export inventory is unchanged. Its source text
  // bound now describes admitted metadata strings, not ignored Describe JSON.
  // Closed outputs retain their complete native graph/text and typed arrays.
  // Fixed evidence projection keeps its original writer envelopes prepaid;
  // failed constructors still hold the complete original phase peak.
  @installed_effect.referenced_catalog_capacity(
    text,
    nodes,
    0,
    observation_units,
    name_lengths,
    binding_units,
    connector_units,
    revision_units,
    referenced_fields(describe),
    max_observation_bytes,
    declaration_output(limits),
    phase=Declaration(fields),
    resource_catalog~,
  )
}
