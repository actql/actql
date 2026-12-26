///|
const PROJECT_CSV_PAGE_BYTES = 1048576

///|
let project_csv_limits : @host.ClientProjectLocalCsvSourceLimits = {
  max_file_bytes: PROJECT_CSV_PAGE_BYTES.to_int64(),
  max_page_bytes: PROJECT_CSV_PAGE_BYTES,
  max_files: PROJECT_CSV_PAGE_BYTES.to_int64(),
  max_page_rows: PROJECT_CSV_PAGE_BYTES.to_int64(),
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
        let input_limits = @local.installed_materialized_row_input_policy({
          max_bytes: project_csv_limits.max_page_bytes,
          max_nodes: 100000,
          max_depth: 16,
          max_rows: rows,
        })
        {
          connection: declaration.connector_id,
          account: Some(project.account),
          standard_account: project.standard_account,
          declaration,
          provider: @execution.execution_capacity(0L, 0L),
          listing_report: None,
          input_limits: {
            ..input_limits,
            max_rows: Int32::min(rows, input_limits.max_rows),
          },
          transfer_bytes: quote.transfer_bytes,
          execution_bytes: quote.execution_bytes,
        }
      })
    },
    read: fn(input) {
      guard select(input.source) is Some((declaration, quote)) else {
        return project_file_read_refused()
      }
      read_project_csv(
        journal, project, principal, primitives, input, declaration, quote,
      )
    },
    read_keyed: fn(_) {
      { capture: None, close: () => true, stopped: true, failure: None, }
    },
  }
}

///|
fn read_project_csv(
  journal : NativeLocalJournalCapture,
  project : NativeLocalPreparedProjectFiles,
  principal : String,
  primitives : @filesystem.LocalRootPrimitives?,
  input : NativeLocalSiteReadRequest,
  declaration : @rows.RowDeclaration,
  transport : @rows.LocalCsvPageTransport,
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
  guard @local.start_installed_whole_source_read_rows(
      read,
      acquisition,
      "project-csv-" + slot.occurrence.to_string(),
      _ => stopped.val,
      transport.transfer_bytes,
      transport.execution_bytes,
      expected_ledger=Some(input.ledger),
    )
    is Ok(run) &&
    @rows.begin_row_run_with_page_limits(
      run,
      limits.page,
      Int32::min(transport.max_rows.to_int(), limits.max_rows),
    )
    is Ok(_) &&
    @rows.borrow_row_input_run_responses(run, acquisition) is Ok(borrow) &&
    @rows.bind_row_run_response_borrow_cleanup(borrow, return_file) is Ok(_) else {
    return outcome
  }
  let result : Result[
    Result[Unit, NativeLocalSourceReadFailure],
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
        let csv = match
          project.check.prepare_csv_source(
            original,
            project.account,
            principal,
            project_csv_limits,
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
        guard csv.bind_input(acquisition) is Ok(selected) &&
          selected.prepare_response(borrow) is Ok((root, relative, receiver)) else {
          return Err(SourceUnavailable)
        }
        guard native_local_input_file_location(root, relative)
          is Some((parent, name)) &&
          @rows.begin_local_csv_whole_response(receiver) is Ok(_) else {
          return Err(SourceUnavailable)
        }
        stopped.val = false
        let read_file = () => {
          let path = if parent == "/" {
            parent + name
          } else {
            parent + "/" + name
          }
          cleanup
          .open_named_file(path, 512, false, primitives)
          .bind(pair => {
            let (directory, name) = pair
            guard directory.inspect_file_generation(name)
              is Ok(Some(generation)) &&
              generation.size >= 0L &&
              generation.size <= transport.transfer_bytes else {
              return Err(ConfigurationLimit)
            }
            local_adoption_reader_result(
              directory.open_file_reader_with_custody(name, generation),
            )
            .bind(reader => local_adoption_read_reader(reader, generation))
            .map(value => value.0)
          })
        }
        let body = read_file()
        match body {
          Err(ReadAcquisitionFailure(failure)) =>
            cleanup.retain(() => failure.retry_cleanup() is Ok(_))
          Err(ReadPending(reader, _)) =>
            cleanup.retain(() => reader.close() is Ok(_))
          _ => ()
        }
        stopped.val = cleanup.close()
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
          Ok(_) => Ok(())
          Err(@rows.Csv(LocalCsvRowsLimit)) =>
            Err(RowLimit("The CSV file exceeded its row limit"))
          Err(_) => Err(SourceUnavailable)
        }
      },
      metadata=None,
    )
  let refused = { ..outcome, stopped: stopped.val, }
  match result {
    Ok(Ok(_)) => ()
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
