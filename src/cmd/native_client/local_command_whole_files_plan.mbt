///|
// The declaration owner retains the issuer. The eventual Work retains the
// physical Read and cannot select a listing once its issuer has retired.
fn local_command_file_listing(
  listings : Array[LocalProjectMockFileSource]?,
  connector : String,
  resource : String,
) -> (
  LocalProjectMockSourceDeclaration,
  @row_file.NativeRelationFileListingProvider,
  LocalProjectMockFileBinding,
)? {
  guard listings is Some(sources) else { return None }
  for source in sources {
    let declaration = source._retained_original
    if declaration._retained_connection == connector &&
      source.references.known is Some(_) {
      for (provider, binding) in source._retained_listings {
        if binding.listing.resource == resource {
          return Some((declaration, provider, binding))
        }
      }
    }
  }
  None
}

///|
// The complete-input branch is selected from the SAME checked Request before
// Query construction. Preserve each original stage/input; no task/index
// equality, Query failure fallback, Source reparse or new permission exists.
fn[I] prepare_local_native_whole_files_request_module(
  control : LocalCommandPreparationOriginal,
  parent : @local_values.ClientRequestPreparation[I],
  input : I,
  prepared : @run_host.PreparedClientProgram,
  request : @run_host.ClientRequestIdentity,
  declarations : Array[LocalProjectMockSourceDeclaration],
  listings : Array[LocalProjectMockFileSource]?,
  contracts : @local_values.ClientInstalledSequenceContracts,
  assets : @run_host.ClientLocalProductAssets,
  direct : @run_host.ClientDirectAcquisitionOccurrences,
  originals : Array[@sourceviews.SourceAcquisition],
) -> LocalCommandFileSources raise ClientStop {
  let (sources, capacities, transport, executing) = native_capture_inputs_result(
    @local_values.collect_request_native_capture_inputs(
      parent,
      input,
      prepared,
      () => {
        Ok(
          local_native_whole_file_inputs(
            control, prepared, declarations, listings, contracts, direct, originals,
          ),
        ) catch {
          issue => Err(issue)
        }
      },
    ),
  )
  prepare_native_installed_capture_module(
    parent,
    input,
    prepared,
    request,
    @local_values.CaptureWholeInputs(capacities),
    transport,
    executing,
    contracts,
    assets,
    "LocalSourceWholePlanUnavailable",
    control=Some(control),
  )
  WholeSet(sources)
}

///|
// Both File plans use the original Request's quoted Source vectors and the
// same Project locators. The caller owns their one later Plan constructor.
fn local_native_whole_file_inputs(
  control : LocalCommandPreparationOriginal,
  prepared : @run_host.PreparedClientProgram,
  declarations : Array[LocalProjectMockSourceDeclaration],
  listings : Array[LocalProjectMockFileSource]?,
  contracts : @local_values.ClientInstalledSequenceContracts,
  direct : @run_host.ClientDirectAcquisitionOccurrences,
  originals : Array[@sourceviews.SourceAcquisition],
) -> (
  Array[@local_host.NativeRelationFileWholeSource],
  Array[@local_values.ClientInstalledWholeSourceCapacity],
  Array[Int64],
  Array[Int64],
) raise ClientStop {
  let sources : Array[@local_host.NativeRelationFileWholeSource] = []
  let capacities : Array[@local_values.ClientInstalledWholeSourceCapacity] = []
  let transport : Array[Int64] = []
  let executing : Array[Int64] = []
  for index in 0..<originals.length() {
    let source = originals[index]
    guard @run_host.client_direct_acquisition_occurrence_at(direct, index)
      is Some((stage, source_index, _)) &&
      @run_host.client_source_acquisition_matches_program(
        prepared, stage, source_index, source,
      ) else {
      stop("LocalSourceInputSelectionUnavailable")
    }
    let source_input = @sourceviews.mode_input(
      @sourceviews.source_acquisition_mode(source),
    )
    let target = @sourceviews.declaration(source_input)
    let (
      declaration,
      provider_capacity,
      transport_original,
      limits,
      transfer,
      max_rows,
    ) = if @compiler_environment.source_request_file_listing(
        @sourceviews.selected_contract(source_input),
      )
      is Some(_) {
      match
        control.project_directory_listing(target.connector, target.resource) {
        Some((declaration, listing, limits)) =>
          (
            declaration,
            listing.capacity(),
            @local_host.WholeFileDirectory(listing),
            limits,
            local_project_listing_limits.max_listing_bytes.to_int64(),
            local_project_listing_limits.max_files,
          )
        None => {
          guard local_command_file_listing(
              listings,
              target.connector,
              target.resource,
            )
            is Some((declaration, listing, binding)) else {
            stop("LocalSourceInputSelectionUnavailable")
          }
          let limits = binding._retained_limits
          (
            declaration._retained_declaration,
            listing.capacity(),
            @local_host.WholeFileDocument(
              binding._retained_provider,
              binding._retained_selection,
              Some(listing),
            ),
            limits,
            limits.page.max_bytes.to_int64(),
            limits.page.max_rows,
          )
        }
      }
    } else {
      let (declaration, row) = local_command_file_row(
        declarations,
        target.connector,
        target.resource,
      )
      (
        declaration._retained_declaration,
        row.provider.capacity(),
        @local_host.WholeFileDocument(
          row.provider,
          row._retained_selection,
          None,
        ),
        row.limits,
        row.limits.page.max_bytes.to_int64(),
        row.limits.page.max_rows,
      )
    }
    let page = limits.page
    let capacity = local_command_query_preparation_result(
      control,
      @local_values.prepare_installed_whole_source_capacity(
        prepared,
        source,
        declaration,
        contracts,
        @local_values.installed_row_input_policy(
          max_rows,
          page.max_bytes,
          page.max_nodes,
          page.max_depth,
          page.max_rows,
        ),
        Some(provider_capacity),
      ).map_err(issue => CommandBusinessQueryCapture(issue)),
      "LocalSourceWholeCapacityUnavailable",
    )
    capacities.push(capacity)
    sources.push({
      declaration,
      capacity,
      transport: transport_original,
      limits,
    })
    transport.push(transfer)
    executing.push(page.max_bytes.to_int64())
  }
  (sources, capacities, transport, executing)
}
