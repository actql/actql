///|
/// A catalog keeps primitive text and the original and two derived lists
/// of references. Count a string header per referenced name even when a
/// single field names nearly as many resources as there are input nodes.
pub fn referenced_metadata_retained(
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
priv struct CatalogObservationStorage {
  projection : @execution.PreparationRepresentationUnits
  emission : @execution.PreparationRepresentationUnits
  scratch : @execution.PreparationRepresentationUnits
}

///|
fn catalog_observation_storage(
  encoded_units : Int32,
  observation_units : Int32,
  binding_units : Int32,
  total_names : Int64,
  total_fields : Int64,
  resources : Int64,
  max_observation_bytes : Int32,
) -> CatalogObservationStorage? {
  guard @execution.preparation_count([(512L, 1L), (resources, 256L)], escaped_utf16=[
      (binding_units.to_int64(), 1L),
      (total_names, 1L),
    ])
    is Some(observation_bytes) &&
    observation_bytes <= 2147483647L &&
    codec_workspace(receive=[
      Indexed(
        Int32::max(1, observation_units * 3),
        Int32::max(1, observation_units),
        Int32::max(1, observation_units),
      ),
    ])
    is Some(binding_parse) &&
    // Declaration keeps one binding parse. Two independent earlier passes
    // complete before the projection can be returned.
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
    codec_workspace(
      transform=[
        { ..@execution.empty_preparation_units(), owned_utf16_units: 71L, },
      ],
      write=[
        Text(
          Int32::min(observation_bytes.to_int(), max_observation_bytes),
          (24L + 5L * resources).to_int(),
          4,
        ),
        Digest(0, 0),
      ],
    )
    is Some(emission) else {
    return None
  }
  Some({ projection, emission, scratch, })
}
