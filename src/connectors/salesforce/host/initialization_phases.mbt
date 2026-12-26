///|
// Closed recovery retains ResourceMetadata and its primitive text, never the
// Parser/JsonDocument, Cursor/ObjectView, lookup Results or normalization
// cursors. Keep the original conservative three metadata-copy field roles;
// literal value text and its borrowed source backing stay charged; normalized
// keys and the parser/normalizer workspaces are not metadata fields.
// ReferenceTo may retain many strings per field: preserve their node-bound
// String headers and the original plus two copied reference-array item roles.
fn sf_initialization_metadata_retained(
  fields : Int64,
  nodes : Int64,
  text : Int64,
) -> @execution.PreparationRepresentationUnits? {
  @execution.preparation_layout_units(
    [
      Records(1L, headers=32L, references=64L, words=32L),
      Records(fields, headers=96L, references=160L, words=96L),
      Records(nodes, headers=2L, references=2L, words=2L),
      ReferenceArrays(1L, arrays=24L, items=48L),
      ReferenceArrays(fields, arrays=8L, items=24L),
      ReferenceArrays(nodes, arrays=0L, items=4L),
      ScalarArrays(1L, arrays=2L, items=0L),
      Maps(1L, maps=4L, entries=0L),
      Maps(fields, maps=2L, entries=2L),
    ],
    [OwnedText(text, copies=1L)],
  )
}

///|
/// All three preparations use one observation projection. Only the
/// observation phase keeps the writer and digest after returning. The
/// declaration phase keeps the projection and one binding parse.
priv struct SfObservationStorage {
  projection : @execution.PreparationRepresentationUnits
  emission : @execution.PreparationRepresentationUnits
  scratch : @execution.PreparationRepresentationUnits
}

///|
fn sf_initialization_observation_storage(
  encoded_units : Int32,
  observation_units : Int32,
  binding_units : Int32,
  total_names : Int64,
  total_fields : Int64,
  resources : Int64,
  max_observation_bytes : Int32,
) -> SfObservationStorage? {
  guard @execution.preparation_count([(512L, 1L), (resources, 256L)], escaped_utf16=[
      (binding_units.to_int64(), 1L),
      (total_names, 1L),
    ])
    is Some(observation_bytes) &&
    observation_bytes <= 2147483647L &&
    @execution.preparation_json_writer_units(
      Int32::min(observation_bytes.to_int(), max_observation_bytes),
      (24L + 5L * resources).to_int(),
      4,
    )
    is Some(writer) &&
    @execution.preparation_indexed_json_parse_units(
      Int32::max(1, observation_units * 3),
      Int32::max(1, observation_units),
      Int32::max(1, observation_units),
      false,
    )
    is Some(binding_parse) &&
    @execution.preparation_hash_writer_units(0, 0) is Some(digest) &&
    // restoreDeclaration holds its binding until the second phase returns.
    // recoverNamed and generate finish their independent parses earlier.
    @execution.scale_preparation_units(binding_parse, 2L) is Some(scratch) &&
    @execution.preparation_layout_units(
      [
        // Recovery arrays, observation outcomes, sorting, two row projections
        // (one for evidence), duplicate maps and installed wrappers.
        Records(1L, headers=64L, references=128L, words=64L),
        Records(resources, headers=24L, references=64L, words=24L),
        ReferenceArrays(1L, arrays=32L, items=64L),
        ReferenceArrays(resources, arrays=8L, items=32L),
        ReferenceArrays(total_fields, arrays=0L, items=4L),
        Maps(1L, maps=8L, entries=0L),
        Maps(resources, maps=0L, entries=8L),
      ],
      [
        OwnedText(encoded_units.to_int64(), copies=1L),
        OwnedText(observation_units.to_int64(), copies=1L),
        OwnedText(binding_units.to_int64(), copies=1L),
        OwnedText(total_names, copies=1L),
        OwnedWire(observation_bytes, copies=1L),
      ],
      base=binding_parse,
    )
    is Some(projection) &&
    // The final observation digest is independent of each Describe digest.
    @execution.compose_preparation_representation([
      writer,
      digest,
      { ..@execution.empty_preparation_units(), owned_utf16_units: 71L, },
    ])
    is Some(emission) else {
    return None
  }
  Some({ projection, emission, scratch, })
}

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
  sf_initialization_construction_capacity(
    text,
    nodes,
    0,
    observation_units,
    name_lengths,
    binding_units,
    connector_units,
    revision_units,
    describe,
    max_observation_bytes,
    limits,
    phase=Declaration(fields),
    resource_catalog~,
  )
}
