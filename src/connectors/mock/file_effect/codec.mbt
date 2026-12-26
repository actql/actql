///|
/// Bind only the original declaration and immutable conversion functions.
/// These functions cannot open or replace a File or settle an Effect.
pub let file_effect_codec : @installed_effect.InstalledFileEffectCodec = {
  registration: "declared_file",
  revision: "declared_file/0.1",
  preview_request: file_preview_request_wire,
  create_preview: file_create_preview_row,
  project: (
    preview,
    member_index,
    ordinal,
    row,
    definition,
    binding,
    mapping,
    kind,
    ordered_key,
  ) => {
    guard file_request_from_preview(
        preview,
        member_index,
        ordinal,
        row,
        definition,
        binding,
        mapping,
        kind,
        ordered_key~,
      )
      is Some(original) else {
      return None
    }
    Some({
      measure: (bytes, nodes, depth) => original.measure(bytes, nodes, depth),
      materialize: (bytes, nodes, depth) => {
        original.materialize(bytes, nodes, depth)
      },
    })
  },
  outcome: file_outcome_wire,
}
