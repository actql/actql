///|
/// Each declaration lends its own reader. A matching reference in another
/// original must not hide the checked View or serve its physical request.
fn NativeLocalDeclaredFileSources::declared_inventory(
  self : Self,
) -> NativeLocalSiteInventory? {
  let ports = self.declarations.map(source => {
    let listings = self.listings.map(items => {
      items.filter(item => physical_equal(item._retained_original, source))
    })
    native_local_project_file_sources([source], listings).site_rows()
  })
  combine_native_local_site_sources(ports)
}

///|
fn NativeLocalDeclaredFileSources::site_rows(
  self : Self,
) -> NativeLocalSiteSources {
  let locate = source => {
    self.declarations
    .iter()
    .filter_map(declaration => {
      guard @rows.row_declaration_view(
          declaration._retained_declaration,
          source,
        )
        is Some(view) else {
        return None
      }
      declaration._retained_rows
      .iter()
      .find_first(row => row.view.resource == view.resource)
      .map(row => (declaration, row))
    })
    .head()
  }
  let locate_listing = source => {
    self.listings.bind(listings => {
      listings
      .iter()
      .filter_map(listing => {
        guard listing.references.known is Some(_) &&
          @rows.row_declaration_view(
            listing._retained_original._retained_declaration,
            source,
          )
          is Some(view) &&
          listing._retained_listings
          .iter()
          .find_first(pair => pair.1.listing.resource == view.resource)
          is Some((provider, binding)) else {
          return None
        }
        Some((listing._retained_original, provider, binding))
      })
      .head()
    })
  }
  {
    collections: [],
    describe: source => {
      if locate(source) is Some((declaration, row)) {
        declared_file_site_profile(declaration, row)
      } else {
        locate_listing(source).map(selected => {
          declared_site_listing_profile(selected)
        })
      }
    },
    read: async fn(input) noraise {
      if locate(input.source) is Some((declaration, row)) {
        guard declared_file_site_profile(declaration, row) is Some(profile) &&
          profile.file_geometry is Some(geometry) else {
          return project_file_read_refused()
        }
        return (geometry.read)(input)
      }
      guard locate_listing(input.source)
        is Some((declaration, provider, binding)) else {
        return project_file_read_refused()
      }
      declared_site_listing_reader(
        declaration._retained_declaration,
        provider,
        binding,
      )(input)
    },
    read_keyed: fn(_) {
      { capture: None, close: () => true, stopped: true, failure: None, }
    },
  }
}

///|
fn declared_file_site_profile(
  original : LocalProjectMockSourceDeclaration,
  row : LocalProjectMockRowBinding,
) -> NativeLocalSiteProfile? {
  let declaration = original._retained_declaration
  let limits = @local.installed_projected_file_input_policy(row.limits.page)
  guard row.provider.query_read(
      limits.max_rows,
      max_bytes=limits.page.max_bytes,
    )
    is Some((provider, shaped)) else {
    return None
  }
  let policy = { ..limits, page: shaped.page, }
  Some({
    connection: declaration.connector_id,
    account: None,
    standard_account: None,
    declaration,
    provider: Some(provider.capacity()),
    listing_report: None,
    installation: original.installation,
    http_reader: None,
    file_geometry: Some({
      locator: (row._retained_selection.directory, row._retained_selection.name),
      projected_document: true,
      read: declared_site_row_reader(declaration, row, provider, policy),
    }),
    input_limits: policy,
    transfer_bytes: 0L,
    execution_bytes: 0L,
  })
}

///|
fn declared_file_page_policy(
  page : @rows.RowPageLimits,
) -> @rows.RowInputLimits {
  @local.installed_row_input_policy(
    page.max_rows,
    page.max_bytes,
    page.max_nodes,
    page.max_depth,
    page.max_rows,
  )
}

///|
fn declared_site_row_reader(
  declaration : @rows.RowDeclaration,
  row : LocalProjectMockRowBinding,
  provider : @row_file.NativeRelationFilePreparedProvider,
  policy : @rows.RowInputLimits,
) -> NativeLocalSiteRead {
  async fn(input) noraise {
    let access = input.read_scope.access.base
    read_native_local_file_source_rows(
      access.operation.receiver.capture,
      input,
      declaration,
      access.host.session.root_primitives,
      policy,
      project_current=() => true,
      (selected, limits, _) => {
        let original_page = match selected {
          @local.OriginalQueryRead(_, _, acquisition, _) =>
            @rows.row_acquisition_file_page(acquisition)
          @local.OriginalWholeRead(_, _, acquisition, _) =>
            @rows.row_input_projected_document_limits(acquisition).map(value => {
              value.page
            })
          @local.SourceOccurrenceMismatch => return Err(SourceUnavailable)
        }
        guard original_page == Some(policy.page) else {
          return Err(SourceUnavailable)
        }
        Ok({
          root: row._retained_selection.directory,
          relative: row._retained_selection.name,
          diagnostic_ceiling: row.limits.diagnostic_ceiling,
          chunk_bytes: row.limits.chunk_bytes,
          extent: bytes => {
            guard bytes >= 0L && bytes <= policy.page.max_bytes.to_int64() else {
              return if selected is @local.OriginalQueryRead(_) {
                Err(FileReadLimit(TransferLimit))
              } else {
                Err(FileResponse(FileLimit))
              }
            }
            Ok({
              transfer: bytes,
              execution: 0L,
              rows: limits.max_rows,
              issuer: None,
              prepare: borrow => {
                provider
                .fund_original_file_rows(borrow, bytes.to_int())
                .map_err(declared_file_response_failure)
                .map(_ => {
                  (charge, body) => {
                    provider
                    .accept_original_file_rows(borrow, charge, body)
                    .map_err(declared_file_response_failure)
                    .map(_ => FileTableRows)
                  }
                })
              },
            })
          },
        })
      },
    )
  }
}

///|
fn declared_file_response_failure(
  issue : @row_file.NativeRelationFileIssue,
) -> NativeLocalSourceReadFailure {
  match issue {
    @row_file.Document(ListingLimit(ListingEvidence))
    | @row_file.Row(Source(ListingLimit(ListingEvidence))) =>
      FileListingEvidenceLimit
    @row_file.Row(issue) => native_file_row_failure(issue)
    @row_file.Filesystem(issue) => FileFilesystem(issue)
    _ => FileResponse(issue)
  }
}

///|
fn declared_site_listing_profile(
  selected : (
    LocalProjectMockSourceDeclaration,
    @row_file.NativeRelationFileListingProvider,
    LocalProjectMockFileBinding,
  ),
) -> NativeLocalSiteProfile {
  let (original, provider, binding) = selected
  let declaration = original._retained_declaration
  let page = binding._retained_limits.page
  let bytes = page.max_bytes.to_int64()
  {
    connection: declaration.connector_id,
    account: None,
    standard_account: None,
    declaration,
    provider: Some(provider.capacity()),
    listing_report: None,
    installation: original.installation,
    http_reader: None,
    file_geometry: Some({
      locator: (
        binding._retained_selection.directory,
        binding._retained_selection.name,
      ),
      projected_document: false,
      read: declared_site_listing_reader(declaration, provider, binding),
    }),
    input_limits: declared_file_page_policy(page),
    transfer_bytes: bytes,
    execution_bytes: bytes,
  }
}

///|
fn declared_site_listing_reader(
  declaration : @rows.RowDeclaration,
  provider : @row_file.NativeRelationFileListingProvider,
  binding : LocalProjectMockFileBinding,
) -> NativeLocalSiteRead {
  async fn(input) noraise {
    let access = input.read_scope.access.base
    read_native_local_file_source_rows(
      access.operation.receiver.capture,
      input,
      declaration,
      access.host.session.root_primitives,
      declared_file_page_policy(binding._retained_limits.page),
      listing=true,
      project_current=() => true,
      (_, limits, _) => {
        Ok({
          root: binding._retained_selection.directory,
          relative: binding._retained_selection.name,
          diagnostic_ceiling: binding._retained_limits.diagnostic_ceiling,
          chunk_bytes: binding._retained_limits.chunk_bytes,
          extent: bytes => {
            guard bytes >= 0L && bytes <= limits.page.max_bytes.to_int64() else {
              return Err(FileResponse(FileLimit))
            }
            Ok({
              transfer: bytes,
              execution: limits.page.max_bytes.to_int64(),
              rows: limits.max_rows,
              issuer: Some(provider.reference_issuer()),
              prepare: borrow => {
                @row_file.borrow_native_file_listing_rows(borrow)
                .map_err(native_file_row_failure)
                .bind(listing => {
                  listing
                  .begin_request()
                  .map_err(native_file_row_failure)
                  .bind(_ => {
                    let started = native_file_monotonic_now()
                    guard started >= 0L else {
                      return Err(
                        NativeLocalSourceReadFailure::SourceUnavailable,
                      )
                    }
                    Ok((charge, body) => {
                      provider
                      .project_file_listing(borrow, body)
                      .map_err(declared_file_response_failure)
                      .bind(page => {
                        let now = native_file_monotonic_now()
                        guard now >= started else {
                          return Err(
                            NativeLocalSourceReadFailure::SourceUnavailable,
                          )
                        }
                        listing
                        .begin_page(charge, page, now - started)
                        .map_err(native_file_row_failure)
                        .map(_ => FileListingRows(listing, started))
                      })
                    })
                  })
                })
              },
            })
          },
        })
      },
    )
  }
}
