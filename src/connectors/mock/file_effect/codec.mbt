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
    operation,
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
        operation,
        ordered_key~,
      )
      is Some(original) else {
      return None
    }
    Some({
      measure: limits => original.measure(limits),
      materialize: limits => original.materialize(limits),
    })
  },
  outcome: file_outcome_wire,
}
