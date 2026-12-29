///|
priv struct NativeLocalFileRowRead {
  selection : @local.ClientInstalledOriginalSourceRead
  read : @local.ClientInstalledSourceRead
}

///|
fn NativeLocalSiteReadRequest::begin_file_row_read(
  self : Self,
  declaration : @rows.RowDeclaration,
) -> NativeLocalFileRowRead? {
  self
  .begin_original_row_read(declaration)
  .to_option()
  .bind(selection => {
    @local.installed_original_source_read(selection).map(read => {
      selection,
      read,
    })
  })
}

///|
fn NativeLocalFileRowRead::start(
  self : Self,
  input : NativeLocalSiteReadRequest,
  nonce : String,
  stop : (@rows.RowAttempt) -> Bool,
  transfer : Int64,
  execution : Int64,
  listing~ : Bool = false,
) -> Result[@rows.RowRun, NativeLocalSourceReadFailure] {
  @local.start_installed_original_source_rows(
    self.selection,
    input.ledger,
    nonce,
    stop,
    transfer,
    execution,
    listing~,
  ).map_err(native_file_source_read_failure)
}

///|
fn native_file_source_read_failure(
  issue : @local.ClientInstalledSourceReadIssue,
) -> NativeLocalSourceReadFailure {
  match issue {
    Acquisition(row) => native_file_row_failure(row)
    _ => SourceUnavailable
  }
}

///|
fn native_file_row_failure(
  issue : @rows.RowHostIssue,
) -> NativeLocalSourceReadFailure {
  match issue {
    Physical(TransferLimit | RetentionLimit | ExecutionLimit as issue) =>
      FileReadLimit(issue)
    PhysicalCapacity(refusal) => FileCapacity(refusal)
    Residual(
      Execution(Rows(_, RowLimit))
      | Guard(Execution(Rows(_, RowLimit)) | InputRows | OutputRows)
      | CommonInputRows,
    ) => ComputeRowLimit
    Residual(
      Guard(
        MeasurementWork
        | Measurement(_, _, _, OutputLimit)
        | ValueBytes(_, _, _),
      ),
    ) =>
      ComputeCapacity(
        "The Source residual exceeded its value measurement limit",
      )
    Residual(ControlWorkLimit) =>
      ComputeCapacity("The Source residual exceeded its control work limit")
    _ => SourceUnavailable
  }
}

///|
fn NativeLocalFileRowRead::borrow(
  self : Self,
  run : @rows.RowRun,
) -> Result[@rows.RowRunResponseBorrow, @rows.RowHostIssue] {
  @local.borrow_installed_original_source_rows(self.selection, run)
}

///|
fn NativeLocalFileRowRead::current(self : Self) -> Bool {
  @local.check_installed_source_read_current(self.read) is Ok(_)
}

///|
fn NativeLocalFileRowRead::retire(self : Self, listing~ : Bool = false) -> Bool {
  @local.retire_installed_source_read(self.read, finish_listing=listing)
  is Ok(_)
}

///|
priv enum NativeLocalFileRowsAdmission {
  FileTableRows
  FileListingRows(@row_file.NativeFileListingRows, Int64)
}

///|
type NativeLocalFileRowsDecoder = (@rows.RowPageCharge, Bytes) -> Result[
  NativeLocalFileRowsAdmission,
  NativeLocalSourceReadFailure,
]

///|
priv struct NativeLocalFileRowExtent {
  transfer : Int64
  execution : Int64
  rows : Int32
  issuer : @values.ReferenceIssuer?
  prepare : (@rows.RowRunResponseBorrow) -> Result[
    NativeLocalFileRowsDecoder,
    NativeLocalSourceReadFailure,
  ]
}

///|
priv struct NativeLocalFileRowCodec {
  root : String
  relative : String
  diagnostic_ceiling : Int32
  chunk_bytes : Int32
  extent : (Int64) -> Result[
    NativeLocalFileRowExtent,
    NativeLocalSourceReadFailure,
  ]
}

///|
fn native_local_file_generation(
  directory : @filesystem.Root,
  file : String,
) -> Result[@filesystem.NativeFileGeneration, NativeLocalSourceReadFailure] {
  match directory.inspect_file_generation(file) {
    Ok(Some(value)) => Ok(value)
    Ok(None) => Err(FileFilesystem(Read("Missing File input")))
    Err(InvalidName) => Err(SourceUnavailable)
    Err(issue) => Err(FileFilesystem(issue))
  }
}

///|
fn[T] with_native_local_source_file(
  cleanup : NativeLocalHttpSourceCleanup,
  parent : String,
  file : String,
  primitives : @filesystem.LocalRootPrimitives?,
  transfer_limit : Int64,
  return_file : () -> Bool,
  diagnostic_ceiling~ : Int32 = 512,
  read : (@filesystem.Root, String, @filesystem.NativeFileGeneration) -> Result[
    T,
    NativeLocalSourceReadFailure,
  ],
) -> Result[T, NativeLocalSourceReadFailure] {
  defer ignore(return_file())
  guard cleanup.open_root(parent, diagnostic_ceiling, false, primitives)
    is Ok(directory) else {
    return Err(SourceUnavailable)
  }
  let generation = match native_local_file_generation(directory, file) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if generation.size > transfer_limit {
    return Err(FileReadLimit(TransferLimit))
  }
  read(directory, file, generation)
}

///|
/// File codecs supply only a selected locator and the existing row decoder.
/// This owner retains the admitted Read, generation, accounting and stop.
async fn read_native_local_file_source_rows(
  journal : NativeLocalJournalCapture,
  input : NativeLocalSiteReadRequest,
  declaration : @rows.RowDeclaration,
  primitives : @filesystem.LocalRootPrimitives?,
  policy : @rows.RowInputLimits,
  listing~ : Bool = false,
  prepare : (
    @local.ClientInstalledOriginalSourceRead,
    @rows.RowInputLimits,
    Int64,
  ) -> Result[NativeLocalFileRowCodec, NativeLocalSourceReadFailure],
) -> NativeLocalSiteReadOutcome noraise {
  guard input.begin_file_row_read(declaration) is Some(selected) else {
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
  let retire_response = Ref(fn() { true })
  let refusal : NativeLocalSiteReadOutcome = {
    capture: None,
    close: () => {
      return_file() && (retire_response.val)() && selected.retire(listing~)
    },
    stopped: true,
    failure: None,
  }
  let limits = match selected.selection {
    @local.OriginalWholeRead(_, _, acquisition, _) =>
      @rows.row_input_acquisition_limits(acquisition)
    @local.OriginalQueryRead(_, _, acquisition, _) =>
      match @rows.row_acquisition_file_page(acquisition) {
        Some(page) => { ..policy, max_rows: page.max_rows, page, }
        None =>
          {
            ..policy,
            max_rows: Int32::min(
              policy.max_rows,
              @rows.row_acquisition_max_rows(acquisition),
            ),
          }
      }
    @local.SourceOccurrenceMismatch => return refusal
  }
  let current = () => (input.current)() && selected.current()
  let result = input
    .http_access()
    .with_original_read_authorization(
      journal,
      authorized => {
        if authorized() is Err(issue) {
          return Err(
            if issue is SourceAccountDenied {
              NativeLocalSourceReadFailure::AccountDenied
            } else {
              NativeLocalSourceReadFailure::SourceUnavailable
            },
          )
        }
        let transfer_limit = @resources.ledger_limits(input.ledger).transfer_bytes
        let codec = match prepare(selected.selection, limits, transfer_limit) {
          Ok(value) => value
          Err(issue) => return Err(issue)
        }
        guard native_local_input_file_location(codec.root, codec.relative)
          is Some((parent, name)) else {
          return Err(SourceUnavailable)
        }
        stopped.val = false
        let observed = with_native_local_source_file(
          cleanup,
          parent,
          name,
          primitives,
          transfer_limit,
          return_file,
          diagnostic_ceiling=codec.diagnostic_ceiling,
          (directory, file, generation) => {
            let extent = match (codec.extent)(generation.size) {
              Ok(value) => value
              Err(issue) => return Err(issue)
            }
            let run = match
              selected.start(
                input,
                "project-file-" + input.occurrence.index().to_string(),
                _ => stopped.val,
                extent.transfer,
                extent.execution,
                listing~,
              ) {
              Ok(value) => value
              Err(issue) => return Err(issue)
            }
            let rows = match selected.selection {
              @local.OriginalQueryRead(_) => limits.max_rows
              _ => extent.rows
            }
            let borrow = match
              @rows.begin_row_run_with_page_limits(
                run,
                limits.page,
                rows,
                reference_issuer=extent.issuer,
              )
              .bind(_ => selected.borrow(run))
              .bind(borrow => {
                @rows.bind_row_run_response_borrow_cleanup(borrow, return_file).map(_ =>
                    borrow,
                )
              }) {
              Ok(value) => value
              Err(issue) => return Err(native_file_row_failure(issue))
            }
            let decode = match (extent.prepare)(borrow) {
              Ok(value) => value
              Err(issue) => return Err(issue)
            }
            let response = @rows.new_file_row_response(
              borrow,
              extent.transfer.to_int(),
            )
            if @rows.begin_file_row_response(response) is Err(issue) {
              return Err(native_file_row_failure(issue))
            }
            let reader = directory.open_file_reader_with_custody(
              file, generation,
            )
            if reader is Ok(_) &&
              journal.installed_run_observation() is Some(observer) &&
              @publication.run_definition_namespace(input.definition)
              is Some(namespace_id) {
              (observer.emit)(
                {
                  namespace_id,
                  authority_scope_cid: @host.client_request_authority_scope_cid(
                    input.identity,
                  ),
                  definition_cid: @publication.publication_contract_identity(
                    input.definition,
                  ),
                },
                ObservedSourceAttemptStarted,
              )
            }
            let received = Ref(0L)
            let body = local_adoption_reader_result(reader)
              .bind(reader => {
                local_adoption_read_reader(
                  reader,
                  generation,
                  chunk_bytes=codec.chunk_bytes,
                  require_eof=true,
                  live=() => (input.live)() && (input.current)(),
                  observe_chunk=bytes => {
                    let first = received.val == 0L
                    received.val += bytes.to_int64()
                    // Observe real progress only. The next current check owns cancellation.
                    if first && bytes > 0 {
                      native_file_work_observe(6)
                    }
                  },
                )
              })
              .bind(value => {
                if directory.verify_file_generation(file, generation) {
                  Ok(value.0)
                } else {
                  Err(Filesystem(GenerationMismatch))
                }
              })
            match body {
              Err(ReadAcquisitionFailure(failure)) =>
                cleanup.retain(() => failure.retry_cleanup() is Ok(_))
              Err(ReadPending(reader, _)) =>
                cleanup.retain(() => reader.close() is Ok(_))
              _ => ()
            }
            Ok((run, borrow, response, decode, body, received.val))
          },
        )
        let (run, borrow, response, decode, body, received) = match observed {
          Ok(value) => value
          Err(issue) => return Err(issue)
        }
        retire_response.val = () => {
          @rows.retire_file_row_response(response, Some(received)) is Ok(_)
        }
        // Authorization takes precedence even when the original body failed.
        let permission = authorized()
        let valid = permission is Ok(_) && (input.live)() && current()
        guard valid && stopped.val && body is Ok(bytes) else {
          ignore((retire_response.val)())
          if permission is Err(SourceAccountDenied) {
            return Err(AccountDenied)
          }
          if !valid {
            return Err(SourceUnavailable)
          }
          return Err(
            match body {
              Err(Filesystem(issue)) => FileFilesystem(issue)
              Err(ReadAcquisitionFailure(failure)) =>
                FileFilesystem(failure.issue())
              _ => SourceUnavailable
            },
          )
        }
        @rows.accept_file_row_response(response, bytes)
        .map_err(native_file_row_failure)
        .bind(charge => decode(charge, bytes))
        .map(remaining => (run, borrow, remaining))
      },
      metadata=None,
    )
  let refused = { ..refusal, stopped: stopped.val, }
  let (run, borrow, admission) = match result {
    Ok(Ok(value)) => value
    Ok(Err(issue)) => return { ..refused, failure: Some(issue), }
    Err(SourceAccountDenied) =>
      return { ..refused, failure: Some(AccountDenied), }
    Err(_) => return refused
  }
  match admission {
    FileTableRows => ()
    FileListingRows(listing, started) =>
      return complete_native_file_listing(
        selected.selection,
        run,
        listing,
        started,
        refused,
        current,
      )
  }
  let ready = @rows.finish_row_run(run).bind(_ => {
    if selected.selection is @local.OriginalWholeRead(_, _, acquisition, _) &&
      @rows.row_input_projected_document_limits(acquisition) is Some(_) {
      @rows.retire_row_run_response_workspace(borrow)
    } else {
      Ok(())
    }
  })
  if ready is Err(issue) {
    return { ..refused, failure: Some(native_file_row_failure(issue)), }
  }
  match
    @local.capture_installed_received_rows(
      selected.selection,
      run,
      current,
      () => true,
      ReturnWorkspace(borrow),
      quantum=@local.whole_file_current_work(),
    ) {
    Ok(capture) => { ..refused, capture: Some(capture), }
    Err(NotCurrent) => refused
    Err(Read(issue)) =>
      { ..refused, failure: Some(native_file_source_read_failure(issue)), }
    Err(Row(issue)) =>
      { ..refused, failure: Some(native_file_row_failure(issue)), }
  }
}
