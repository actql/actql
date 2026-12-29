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
      .map(row => (declaration._retained_declaration, row))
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
        Some(
          (listing._retained_original._retained_declaration, provider, binding),
        )
      })
      .head()
    })
  }
  {
    collections: [],
    describe: source => {
      if locate(source) is Some((declaration, row)) {
        Some(declared_file_site_profile(declaration, row))
      } else {
        locate_listing(source).map(selected => {
          declared_site_listing_profile(selected)
        })
      }
    },
    // Effects that already hold their original File provider use that same
    // configured geometry. A Pure plan supplies its chosen prepared reader.
    read: async fn(input) noraise {
      if locate(input.source) is Some((declaration, row)) {
        return declared_site_row_reader(
          declaration,
          row,
          row.provider,
          row.limits.page,
          false,
        )(input)
      }
      guard locate_listing(input.source)
        is Some((declaration, provider, binding)) else {
        return project_file_read_refused()
      }
      declared_site_listing_reader(declaration, provider, binding)(input)
    },
    read_keyed: fn(_) {
      { capture: None, close: () => true, stopped: true, failure: None, }
    },
  }
}

///|
fn declared_file_site_profile(
  declaration : @rows.RowDeclaration,
  row : LocalProjectMockRowBinding,
) -> NativeLocalSiteProfile {
  let original = row.provider
  let page = row.limits.page
  let projected_document = !original.has_ordered_key()
  let projected = @local.installed_projected_file_input_policy(page)
  let limits = if projected_document {
    projected
  } else {
    declared_file_page_policy(page)
  }
  let bytes = if projected_document { 0L } else { page.max_bytes.to_int64() }
  {
    connection: declaration.connector_id,
    account: None,
    standard_account: None,
    declaration,
    provider: Some(original.capacity()),
    listing_report: None,
    file_geometry: Some({
      locator: (row._retained_selection.directory, row._retained_selection.name),
      projected_document,
      prepare_query: () => {
        original
        .query_read(projected.max_rows, max_bytes=projected.page.max_bytes)
        .map(pair => {
          let (provider, shaped) = pair
          (
            Some(shaped.page),
            provider.capacity(),
            declared_site_row_reader(
              declaration,
              row,
              provider,
              shaped.page,
              true,
            ),
          )
        })
      },
      prepare_whole: () => {
        let provider = if projected_document {
          original.projected_read()
        } else {
          Some(original)
        }
        provider.map(provider => {
          (
            provider.capacity(),
            declared_site_row_reader(
              declaration,
              row,
              provider,
              limits.page,
              projected_document,
            ),
          )
        })
      },
    }),
    input_limits: limits,
    transfer_bytes: bytes,
    execution_bytes: bytes,
  }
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
  page : @rows.RowPageLimits,
  measured : Bool,
) -> NativeLocalSiteRead {
  async fn(input) noraise {
    let access = input.read_scope.access.base
    read_native_local_file_source_rows(
      access.operation.receiver.capture,
      input,
      declaration,
      access.host.session.root_primitives,
      declared_file_page_policy(page),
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
        guard original_page == (if measured { Some(page) } else { None }) else {
          return Err(SourceUnavailable)
        }
        Ok({
          root: row._retained_selection.directory,
          relative: row._retained_selection.name,
          diagnostic_ceiling: row.limits.diagnostic_ceiling,
          chunk_bytes: row.limits.chunk_bytes,
          extent: bytes => {
            guard bytes >= 0L && bytes <= page.max_bytes.to_int64() else {
              return if selected is @local.OriginalQueryRead(_) {
                Err(FileReadLimit(TransferLimit))
              } else {
                Err(FileResponse(FileLimit))
              }
            }
            Ok({
              transfer: bytes,
              execution: if measured {
                0L
              } else {
                page.max_bytes.to_int64()
              },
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
                    .map(value => FileTableRows(value))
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
    @rows.RowDeclaration,
    @row_file.NativeRelationFileListingProvider,
    LocalProjectMockFileBinding,
  ),
) -> NativeLocalSiteProfile {
  let (declaration, provider, binding) = selected
  let page = binding._retained_limits.page
  let bytes = page.max_bytes.to_int64()
  {
    connection: declaration.connector_id,
    account: None,
    standard_account: None,
    declaration,
    provider: Some(provider.capacity()),
    listing_report: None,
    file_geometry: Some({
      locator: (
        binding._retained_selection.directory,
        binding._retained_selection.name,
      ),
      projected_document: false,
      prepare_query: () => {
        Some(
          (
            None,
            provider.capacity(),
            declared_site_listing_reader(declaration, provider, binding),
          ),
        )
      },
      prepare_whole: () => {
        Some(
          (
            provider.capacity(),
            declared_site_listing_reader(declaration, provider, binding),
          ),
        )
      },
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
