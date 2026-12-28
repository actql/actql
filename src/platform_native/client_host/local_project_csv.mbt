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
    read: fn(input) {
      guard select(input.source) is Some((declaration, _)) else {
        return project_file_read_refused()
      }
      read_project_csv(
        journal, project, principal, primitives, input, declaration,
      )
    },
    read_keyed: fn(_) {
      { capture: None, close: () => true, stopped: true, failure: None, }
    },
  }
}

///|
fn project_csv_generation(
  directory : @filesystem.Root,
  file : String,
) -> Result[@filesystem.NativeFileGeneration, NativeLocalSourceReadFailure] {
  match directory.inspect_file_generation(file) {
    Ok(Some(original)) => Ok(original)
    Ok(None) => Err(FileFilesystem(Read("Missing CSV input")))
    Err(_) => Err(SourceUnavailable)
  }
}

///|
// Return the original Root while its Read is still entered. Once the file is
// closed, only the owned response and RowRun state may leave this scope.
fn[T] with_project_csv_file(
  cleanup : NativeLocalHttpSourceCleanup,
  path : String,
  primitives : @filesystem.LocalRootPrimitives?,
  transfer_limit : Int64,
  return_file : () -> Bool,
  read : (@filesystem.Root, String, @filesystem.NativeFileGeneration) -> Result[
    T,
    NativeLocalSourceReadFailure,
  ],
) -> Result[T, NativeLocalSourceReadFailure] {
  defer ignore(return_file())
  guard cleanup.open_named_file(path, 512, false, primitives)
    is Ok((directory, file)) else {
    return Err(SourceUnavailable)
  }
  let generation = match project_csv_generation(directory, file) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if generation.size > transfer_limit {
    return Err(FileReadLimit(TransferLimit))
  }
  read(directory, file, generation)
}

///|
fn read_project_csv(
  journal : NativeLocalJournalCapture,
  project : NativeLocalPreparedProjectFiles,
  principal : String,
  primitives : @filesystem.LocalRootPrimitives?,
  input : NativeLocalSiteReadRequest,
  declaration : @rows.RowDeclaration,
) -> NativeLocalSiteReadOutcome {
  guard input.occurrence is QuerySourceRead(prepared, slot) &&
    @local.begin_installed_original_source_read(
      input.owner,
      prepared,
      input.identity,
      declaration,
      slot.occurrence,
      coordinates=Some((slot.subject.stage, slot.subject.input, slot.task)),
    )
    is Ok(OriginalWholeRead(read, original, acquisition, _)) else {
    return project_file_read_refused()
  }
  let cleanup = NativeLocalHttpSourceCleanup::new()
  let stopped = Ref(true)
  let return_file = () => {
    if !stopped.val {
      stopped.val = cleanup.close()
    }
    stopped.val
  }
  let outcome : NativeLocalSiteReadOutcome = {
    capture: None,
    close: () => {
      return_file() && @local.retire_installed_source_read(read) is Ok(_)
    },
    stopped: true,
    failure: None,
  }
  let limits = @rows.row_input_acquisition_limits(acquisition)
  let result : Result[
    Result[
      (@rows.RowRun, @rows.RowRunResponseBorrow),
      NativeLocalSourceReadFailure,
    ],
    NativeClientValuesWorkIssue,
  ] = input
    .http_access()
    .with_original_read_authorization(
      journal,
      authorized => {
        if authorized() is Err(issue) {
          return Err(
            if issue is SourceAccountDenied {
              AccountDenied
            } else {
              SourceUnavailable
            },
          )
        }
        let transfer_limit = @resources.ledger_limits(input.ledger).transfer_bytes
        let source_limits : @host.ClientProjectLocalCsvSourceLimits = {
          max_file_bytes: Int64::min(
            project_csv_limits.max_file_bytes,
            transfer_limit,
          ),
          max_page_bytes: limits.page.max_bytes,
          max_rows: limits.max_rows,
        }
        let csv = match
          project.check.prepare_csv_source(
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
          ) {
          Ok(csv) => csv
          Err(issue) => return Err(issue)
        }
        guard csv.bind_input(acquisition) is Ok(selected) else {
          return Err(SourceUnavailable)
        }
        let (root, relative) = selected.file_locator()
        guard native_local_input_file_location(root, relative)
          is Some((parent, name)) else {
          return Err(SourceUnavailable)
        }
        let path = if parent == "/" {
          parent + name
        } else {
          parent + "/" + name
        }
        stopped.val = false
        let opened = with_project_csv_file(
          cleanup,
          path,
          primitives,
          transfer_limit,
          return_file,
          (directory, file, generation) => {
            guard selected.observed_extent_transport(generation.size)
              is Some(extent) else {
              return Err(SourceUnavailable)
            }
            let transport = extent.transport()
            let run = match
              @local.start_installed_whole_source_read_rows(
                read,
                acquisition,
                "project-csv-" + slot.occurrence.to_string(),
                _ => stopped.val,
                transport.transfer_bytes,
                transport.execution_bytes,
                expected_ledger=Some(input.ledger),
              ) {
              Ok(run) => run
              Err(
                Acquisition(
                  Physical(
                    TransferLimit
                    | RetentionLimit
                    | ExecutionLimit as issue,
                  ),
                ),
              ) => return Err(FileReadLimit(issue))
              Err(_) => return Err(SourceUnavailable)
            }
            guard @rows.begin_row_run_with_page_limits(
                run,
                limits.page,
                transport.max_rows.to_int(),
              )
              is Ok(_) &&
              @rows.borrow_row_input_run_responses(run, acquisition)
              is Ok(borrow) &&
              @rows.bind_row_run_response_borrow_cleanup(borrow, return_file)
              is Ok(_) &&
              extent.prepare_response(borrow) is Ok((_, _, receiver)) &&
              @rows.begin_local_csv_whole_response(receiver) is Ok(_) else {
              return Err(SourceUnavailable)
            }
            let body = local_adoption_reader_result(
                directory.open_file_reader_with_custody(file, generation),
              )
              .bind(reader => local_adoption_read_reader(reader, generation))
              .map(value => value.0)
            match body {
              Err(ReadAcquisitionFailure(failure)) =>
                cleanup.retain(() => failure.retry_cleanup() is Ok(_))
              Err(ReadPending(reader, _)) =>
                cleanup.retain(() => reader.close() is Ok(_))
              _ => ()
            }
            Ok((run, borrow, receiver, body))
          },
        )
        let (run, borrow, receiver, body) = match opened {
          Ok(value) => value
          Err(issue) => return Err(issue)
        }
        guard body is Ok(bytes) && stopped.val && (input.current)() else {
          let observed = if body is Ok(bytes) {
            Some(bytes.length().to_int64())
          } else {
            None
          }
          ignore(@rows.retire_local_csv_whole_response(receiver, observed))
          return Err(SourceUnavailable)
        }
        match @rows.accept_local_csv_whole_response(receiver, bytes) {
          Ok(_) => Ok((run, borrow))
          Err(
            @rows.Row(
              Physical(TransferLimit | RetentionLimit | ExecutionLimit as issue),
            ),
          ) => Err(FileReadLimit(issue))
          Err(@rows.Csv(LocalCsvRowsLimit)) =>
            Err(RowLimit("The CSV file exceeded its row limit"))
          Err(
            @rows.Csv(
              InvalidLocalCsvHeader
              | InvalidLocalCsvWidth
              | InvalidLocalCsvQuote
              | InvalidLocalCsvSeparator
              | InvalidLocalCsvEncoding
              | InvalidLocalCsvValue
              | InvalidLocalCsvInt64
              | DuplicateLocalCsvKey as issue,
            ),
          ) => Err(CsvResponse(issue))
          Err(_) => Err(SourceUnavailable)
        }
      },
      metadata=None,
    )
  let refused = { ..outcome, stopped: stopped.val, }
  let (run, borrow) = match result {
    Ok(Ok(value)) => value
    Ok(Err(failure)) => return { ..refused, failure: Some(failure), }
    Err(SourceAccountDenied) =>
      return { ..refused, failure: Some(AccountDenied), }
    Err(_) => return refused
  }
  guard @rows.finish_row_run(run) is Ok(_) &&
    @rows.begin_row_capture(run) is Ok(_) else {
    return refused
  }
  while (input.current)() {
    match @rows.advance_row_capture(run, 1024) {
      Ok((true, _)) => {
        guard @local.capture_installed_whole_source_read(read) is Ok(capture) &&
          @rows.retire_row_run_response_workspace(borrow) is Ok(_) else {
          return refused
        }
        return { ..refused, capture: Some(capture), }
      }
      Ok((false, _)) => ()
      Err(_) => return refused
    }
  }
  refused
}
