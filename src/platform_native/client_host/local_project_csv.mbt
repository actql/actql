///|
const PROJECT_CSV_PAGE_BYTES = 1048576

///|
let project_csv_input_limits : @rows.RowInputLimits = @local.installed_materialized_row_input_policy({
    max_bytes: PROJECT_CSV_PAGE_BYTES,
    max_nodes: 100000,
    max_depth: 16,
    max_rows: (PROJECT_CSV_PAGE_BYTES - 1) / 3,
  },
)

///|
let project_csv_limits : @host.ClientProjectLocalCsvSourceLimits = {
  max_file_bytes: 2147483647L,
  max_page_bytes: project_csv_input_limits.page.max_bytes,
  max_rows: project_csv_input_limits.max_rows,
}

///|
fn native_project_csv_sources(
  journal : NativeLocalJournalCapture,
  project : NativeLocalPreparedProjectFiles,
  principal : String,
  primitives : @filesystem.LocalRootPrimitives?,
) -> NativeLocalSiteSources {
  let select = source => {
    project.catalogs
    .iter()
    .filter_map(binding => {
      let catalog = binding.catalog
      guard @rows.row_declaration_view(catalog.declaration, source)
        is Some(view) &&
        catalog.csv_transport(view.resource, project_csv_limits) is Some(quote) else {
        return None
      }
      Some((catalog.declaration, quote))
    })
    .head()
  }
  {
    collections: [],
    describe: source => {
      select(source).map(pair => {
        let (declaration, quote) = pair
        let rows = quote.max_rows.to_int()
        {
          connection: declaration.connector_id,
          account: Some(project.account),
          standard_account: project.standard_account,
          declaration,
          provider: @execution.execution_capacity(0L, 0L),
          installation: None,
          http_reader: None,
          file_geometry: None,
          listing_report: None,
          input_limits: {
            ..project_csv_input_limits,
            max_rows: rows,
            page: {
              ..project_csv_input_limits.page,
              max_rows: Int32::min(rows, project_csv_input_limits.page.max_rows),
            },
          },
          // Plan one initial window. The authorized generation supplies the
          // actual transfer and construction reservation before body I/O.
          transfer_bytes: PROJECT_CSV_PAGE_BYTES.to_int64(),
          execution_bytes: PROJECT_CSV_PAGE_BYTES.to_int64(),
        }
      })
    },
    read: async fn(input) noraise {
      guard select(input.source) is Some((declaration, _)) else {
        return project_file_read_refused()
      }
      read_native_local_file_source_rows(
        journal,
        input,
        declaration,
        primitives,
        project_csv_input_limits,
        project_current=project.current,
        (original, limits, transfer) => {
          prepare_project_csv_codec(
            journal, project, principal, original, limits, transfer,
          )
        },
      )
    },
    read_keyed: fn(_) {
      { capture: None, close: () => true, stopped: true, failure: None, }
    },
  }
}

///|
fn prepare_project_csv_codec(
  journal : NativeLocalJournalCapture,
  project : NativeLocalPreparedProjectFiles,
  principal : String,
  selected : @local.ClientInstalledOriginalSourceRead,
  limits : @rows.RowInputLimits,
  transfer : Int64,
) -> Result[NativeLocalFileRowCodec, NativeLocalSourceReadFailure] {
  let original = match selected {
    @local.OriginalQueryRead(_, requirement, _, _) =>
      @host.CsvQuery(requirement)
    @local.OriginalWholeRead(_, original, _, _) => @host.CsvWhole(original)
    @local.SourceOccurrenceMismatch => return Err(SourceUnavailable)
  }
  let source_limits : @host.ClientProjectLocalCsvSourceLimits = {
    max_file_bytes: Int64::min(project_csv_limits.max_file_bytes, transfer),
    max_page_bytes: limits.page.max_bytes,
    max_rows: limits.max_rows,
  }
  let selected = match
    project.check
    .prepare_csv_source(
      original,
      project.account,
      principal,
      source_limits,
      units => {
        journal
        .fund_project_read_construction(units, true)
        .map_err(_ => NativeLocalSourceReadFailure::SourceUnavailable)
      },
      issue => {
        if issue is ReadDenied {
          NativeLocalSourceReadFailure::AccountDenied
        } else {
          NativeLocalSourceReadFailure::SourceUnavailable
        }
      },
    )
    .bind(csv => {
      let bound = match selected {
        @local.OriginalQueryRead(_, _, acquisition, _) =>
          csv.bind_query(acquisition)
        @local.OriginalWholeRead(_, _, acquisition, _) =>
          csv.bind_input(acquisition)
        @local.SourceOccurrenceMismatch =>
          Err(@rows.Row(@rows.ForeignDeclaration))
      }
      bound.map_err(project_csv_response_failure)
    }) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let (root, relative) = selected.file_locator()
  Ok({
    root,
    relative,
    diagnostic_ceiling: 512,
    chunk_bytes: 65536,
    extent: bytes => {
      guard selected.observed_extent_transport(bytes) is Some(extent) else {
        return Err(SourceUnavailable)
      }
      let transport = extent.transport()
      Ok({
        transfer: transport.transfer_bytes,
        execution: transport.execution_bytes,
        rows: transport.max_rows.to_int(),
        issuer: None,
        prepare: borrow => {
          extent
          .prepare_response(borrow)
          .map(value => {
            let (_, _, receiver) = value
            (charge, bytes) => {
              @rows.admit_charged_local_csv_rows(receiver, charge, bytes)
              .map(_ => FileTableRows)
              .map_err(project_csv_response_failure)
            }
          })
          .map_err(project_csv_response_failure)
        },
      })
    },
  })
}

///|
fn project_csv_response_failure(
  issue : @rows.LocalCsvWholeResponseIssue,
) -> NativeLocalSourceReadFailure {
  match issue {
    @rows.Row(row) => native_file_row_failure(row)
    @rows.Csv(LocalCsvRowsLimit) =>
      RowLimit("The CSV file exceeded its row limit")
    @rows.Csv(
      InvalidLocalCsvHeader
      | InvalidLocalCsvWidth
      | InvalidLocalCsvQuote
      | InvalidLocalCsvSeparator
      | InvalidLocalCsvEncoding
      | InvalidLocalCsvValue
      | InvalidLocalCsvInt64
      | DuplicateLocalCsvKey
      | LocalCsvBytesLimit
      | LocalCsvFieldLimit
      | LocalFilesPageBytesLimit as issue,
    ) => CsvResponse(issue)
    @rows.Csv(
      InvalidLocalCsvLimits
      | InvalidLocalCsvColumns
      | InvalidLocalCsvKey,
    ) => SourceUnavailable
  }
}
