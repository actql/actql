///|
// Closed caller selection only. Neither variant owns a physical child or
// grants Source access. Its original managed Plan/read will consume it later.
pub(all) enum LocalProjectMockEffectReader {
  Rows(LocalProjectMockRowBinding)
  Files(LocalProjectMockFileSource, @row_file.NativeRelationFileListingProvider)
}

///|
pub(all) struct LocalProjectMockEffectSourceInput {
  _retained_coordinates : (Int32, Int32, Int32)
  _retained_source : LocalProjectMockSourceDeclaration
  _retained_input : @local.ClientInstalledEffectSourceInput
  _retained_reader : LocalProjectMockEffectReader
}

///|
/// Bind the checked acquisition occurrences to their adopted file readers.
pub fn prepare_native_local_file_effect_sources(
  declarations : Array[LocalProjectMockSourceDeclaration],
  listings : Array[LocalProjectMockFileSource]?,
  prepared : @host.PreparedClientEffectComputation,
  occurrences : @host.ClientDirectAcquisitionOccurrences,
) -> Array[LocalProjectMockEffectSourceInput]? {
  guard @host.client_direct_acquisition_occurrences_match_effect_program(
    occurrences, prepared,
  ) else {
    return None
  }
  let selected = []
  for index in 0..<@host.client_direct_acquisition_occurrence_count(occurrences) {
    guard @host.client_direct_acquisition_occurrence_at(occurrences, index)
      is Some(coordinates) &&
      @host.client_direct_acquisition_occurrence_subject(occurrences, index)
      is Some(subject) else {
      return None
    }
    let declaration = @sourceviews.declaration(subject.source)
    guard declarations
      .iter()
      .find_first(value => {
        value._retained_connection == declaration.connector &&
        value._retained_declaration.views.any(view => {
          view.resource == declaration.resource
        })
      })
      is Some(source) else {
      return None
    }
    // The installed Plan chooses the original Query/whole-input constructor.
    // This metadata adapter needs no second route derivation or dispatcher.
    let reader = match
      source._retained_rows
      .iter()
      .find_first(row => row.view.resource == declaration.resource) {
      Some(row) => Rows(row)
      None => {
        guard listings is Some(files) &&
          files
          .iter()
          .find_first(file => physical_equal(file._retained_original, source))
          is Some(file) &&
          file._retained_listings
          .iter()
          .find_first(pair => pair.1.listing.resource == declaration.resource)
          is Some((provider, _)) else {
          return None
        }
        Files(file, provider)
      }
    }
    let (provider, page) = match reader {
      Rows(row) => (row.provider.capacity(), row.limits.page)
      Files(original, listing) => {
        guard original.references.known is Some(_) else { return None }
        (listing.capacity(), local_project_mock_file_limits().page)
      }
    }
    guard @local.prepare_installed_effect_row_source_input(
        source._retained_declaration,
        Some(provider),
        input_limits=Some(
          @local.installed_row_input_policy(
            page.max_rows,
            page.max_bytes,
            page.max_nodes,
            page.max_depth,
            page.max_rows,
          ),
        ),
      )
      is Ok(input) else {
      return None
    }
    selected.push({
      _retained_coordinates: coordinates,
      _retained_source: source,
      _retained_input: input,
      _retained_reader: reader,
    })
  }
  Some(selected)
}
