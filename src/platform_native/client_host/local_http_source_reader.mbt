///|
pub(all) struct NativeLocalHttpSourceReader[CodecIssue, ExchangeIssue] {
  codec : @local.InstalledHttpSourceCodec[CodecIssue]
  gzip : @local.InstalledHttpSourceGzip
  async_query : (
    @local.InstalledHttpAsyncQueryCodec[CodecIssue],
    @local.InstalledHttpAsyncQueryRecord,
  )?
  bind_request : (@local.InstalledHttpSourceRequest) -> @connector_io.Request?
  exchange : @local.InstalledHttpSourceExchange[ExchangeIssue]
  close : () -> Bool
  returned_credentials : () -> Unit
  wait : async (Int64) -> Result[Unit, ExchangeIssue] noraise
  codec_failure : (CodecIssue) -> NativeLocalSourceReadFailure
  exchange_failure : (ExchangeIssue) -> NativeLocalSourceReadFailure
}

///|
/// Site construction only describes the adopted source. Reader preparation
/// receives the already selected occurrence, its original Read and current
/// guard. It must return custody for every physical object before sending.
pub type NativeLocalHttpSourceReaderPrepare[CodecIssue, ExchangeIssue] = (
  NativeLocalSiteReadRequest,
  @local.ClientInstalledOriginalSourceRead,
) -> Result[
  NativeLocalHttpSourceReader[CodecIssue, ExchangeIssue],
  NativeLocalSourceReadFailure?,
]

///|
/// The standard unkeyed HTTP Source installs as the existing Site reader.
/// Its unkeyed occurrence is always resolved against the same declaration.
pub fn[CodecIssue, ExchangeIssue] prepare_native_local_http_site_source(
  profile : NativeLocalSiteProfile,
  bounds : @local.InstalledHttpSourceReadBounds,
  prepare : NativeLocalHttpSourceReaderPrepare[CodecIssue, ExchangeIssue],
  yield_turn : async () -> Bool noraise,
  describe_source? : (String) -> NativeLocalSiteProfile?,
  keyless_resource? : String,
  file_listing? : (String, @local.InstalledHttpFileListingReceiver),
  reference_issuer? : @values.ReferenceIssuer,
) -> NativeLocalSiteSources {
  let describe = describe_source.unwrap_or(source => {
    @rows.row_declaration_view(profile.declaration, source).map(_ => profile)
  })
  {
    collections: [],
    describe,
    read: async fn(input) noraise {
      let { source, occurrence, identity, owner, ledger, live, current, .. } = input
      let refused : NativeLocalSiteReadOutcome = {
        capture: None,
        close: () => true,
        stopped: true,
        failure: None,
      }
      guard describe(source) is Some(_) && live() else { return refused }
      let selection = match occurrence {
        QuerySourceRead(program, slot) =>
          @local.begin_installed_original_source_read(
            owner,
            program,
            identity,
            profile.declaration,
            slot.occurrence,
            coordinates=Some(
              (slot.subject.stage, slot.subject.input, slot.task),
            ),
          )
        EffectSourceRead(prepared, index, coordinates, _) =>
          @local.begin_installed_effect_original_source_read(
            owner,
            prepared,
            identity,
            profile.declaration,
            index,
            coordinates,
          )
      }
      guard selection is Ok(selected) else { return refused }
      let read = match selected {
        @local.OriginalQueryRead(read, _, _, _)
        | @local.OriginalWholeRead(read, _, _, _) => read
        @local.SourceOccurrenceMismatch => return refused
      }
      let reader = match prepare(input, selected) {
        Ok(value) => value
        Err(failure) =>
          return {
            ..refused,
            close: () => @local.retire_installed_source_read(read) is Ok(_),
            failure,
          }
      }
      let transport_closed = Ref(false)
      let close_transport = () => {
        if !transport_closed.val {
          transport_closed.val = (reader.close)()
        }
        transport_closed.val
      }
      let listing = match file_listing {
        Some((resource, receiver)) if @local.installed_http_source_read_selection(
            selected, source, "",
          ).target_resource() ==
          Some(resource) => Some(receiver)
        _ => None
      }
      let capture = @local.capture_installed_http_source(
        selected,
        ledger,
        "http-source-" + occurrence.index().to_string(),
        bounds,
        reader.codec,
        reader.bind_request,
        reader.exchange,
        close_transport,
        live,
        reader.wait,
        yield_turn,
        keyless_resource?,
        file_listing?=listing,
        reference_issuer?,
        async_query?=reader.async_query,
        gzip=reader.gzip,
      )
      {
        failure: match capture {
          Ok(_) => None
          Err(issue) =>
            installed_http_source_failure(
              issue,
              reader.codec_failure,
              reader.exchange_failure,
            )
        },
        capture: if capture is Ok(value) && current() {
          Some(value)
        } else {
          None
        },
        close: () => {
          guard close_transport() &&
            @local.retire_installed_source_read(read) is Ok(_) else {
            return false
          }
          (reader.returned_credentials)()
          true
        },
        stopped: close_transport(),
      }
    },
    read_keyed: _ => {
      capture: None,
      close: () => true,
      stopped: true,
      failure: None,
    },
  }
}

///|
fn[CodecIssue, ExchangeIssue] installed_http_source_failure(
  issue : @local.InstalledHttpSourceIssue[CodecIssue, ExchangeIssue],
  codec : (CodecIssue) -> NativeLocalSourceReadFailure,
  exchange : (ExchangeIssue) -> NativeLocalSourceReadFailure,
) -> NativeLocalSourceReadFailure? {
  match issue {
    SourceNotCurrent => None
    InvalidRequest => Some(HttpInvalidResponse)
    RowLimit => Some(RowLimit("Source read exceeded its row limit"))
    HttpStatus(status) => Some(HttpStatus(status))
    AsyncQueryUnknown | AsyncQueryOriginalUnavailable =>
      Some(HttpAsyncQueryUnresolved)
    AsyncQueryProviderFailed => Some(SourceUnavailable)
    RequestLimit => Some(HttpRequestLimit)
    ProviderQuotaExhausted => Some(HttpProviderQuotaExhausted)
    PageLimit => Some(HttpPageLimit)
    RepeatedCursor => Some(HttpCursorRepeated)
    DuplicateKey => Some(HttpDuplicateKey)
    Codec(issue) => Some(codec(issue))
    Exchange(issue) => Some(exchange(issue))
    Row(issue) => Some(native_local_http_source_charge_failure(issue))
    ForeignResponse => Some(HttpInvalidResponse)
    Read(_) => Some(SourceUnavailable)
  }
}
