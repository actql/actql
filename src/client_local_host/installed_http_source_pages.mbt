///|
pub(all) enum InstalledHttpSourceCodecIssue {
  HttpStatus(Int32)
  ResponseCapacity
  InvalidResponse
}

///|
pub(all) enum InstalledHttpSourceInstallationIssue {
  Profile
  Limits
  Site
}

///|
pub(all) enum InstalledHttpSourceMethod {
  Get
  JsonPost(Int32)
}

///|
pub(all) enum InstalledHttpSourceRetry {
  RetryAfter
  NoRetry
}

///|
pub(all) enum InstalledHttpSourceRoute {
  FixedPath(String, @http.CredentialReadRoute)
  SelectedExactPath(Map[String, String])
}

///|
pub(all) struct InstalledHttpSourceOperation {
  name : String
  route : InstalledHttpSourceRoute
  metadata_resource : String?
  verb : InstalledHttpSourceMethod
  max_responses : Int32
  retry : InstalledHttpSourceRetry
  request_headers : Array[(String, String)]
  response_headers : Array[String]
}

///|
pub(all) struct InstalledHttpSourceReadSelection {
  selected : ClientInstalledOriginalSourceRead
  source : String
  invocation_cid : String
}

///|
pub fn InstalledHttpSourceReadSelection::columns(self : Self) -> Array[String]? {
  match self.selected {
    OriginalQueryRead(_, _, acquisition, _) =>
      Some(@row_source_host.row_acquisition_columns(acquisition))
    OriginalWholeRead(_, _, acquisition, _) =>
      Some(@row_source_host.row_input_acquisition_columns(acquisition))
    SourceOccurrenceMismatch => None
  }
}

///|
pub fn InstalledHttpSourceReadSelection::target_resource(
  self : Self,
) -> String? {
  match self.selected {
    OriginalQueryRead(_, _, acquisition, _) =>
      Some(@row_source_host.row_query_acquisition_target_resource(acquisition))
    OriginalWholeRead(_, _, acquisition, _) =>
      Some(@row_source_host.row_input_acquisition_target_resource(acquisition))
    SourceOccurrenceMismatch => None
  }
}

///|
pub(all) struct InstalledHttpSourceSelectedFile {
  wire : String
  cursor : @decode.Cursor
}

///|
pub(all) struct InstalledHttpSourceAdoption {
  profile : @decode.Cursor
  site : @decode.Cursor
  files : Map[String, InstalledHttpSourceSelectedFile]
  fund : (Int64, Int64) -> Bool
}

///|
pub(all) enum InstalledHttpSourceSecret {
  File(String)
  Environment(String)
  Resolver
  AcquisitionEnvironment(String)
}

///|
priv enum InstalledHttpSourceCredentialOriginal {
  Unresolved
  Bound(Bytes)
  Changed
}

///|
/// Keep the resolved credential bound to one acquisition, across its
/// independent HTTP grants. The transport calls this before lending a header.
pub fn InstalledHttpSourceSecret::acquisition_check(
  self : Self,
) -> ((Bytes) -> Bool)? {
  guard self is AcquisitionEnvironment(_) else { return None }
  let original = Ref(InstalledHttpSourceCredentialOriginal::Unresolved)
  Some(credential => {
    match original.val {
      Unresolved => {
        original.val = Bound(@sha.digest(credential))
        true
      }
      Bound(digest) if @sha.digest(credential) == digest => true
      Bound(_) => {
        original.val = Changed
        false
      }
      Changed => false
    }
  })
}

///|
/// Add the acquisition's credential check to the existing Source quote.
/// Its retained digest overlaps one hashing workspace and one admitted token.
pub fn InstalledHttpSourceSecret::source_capacity(
  self : Self,
  capacity : @execution.ExecutionCapacity,
  max_secret_bytes : Int32,
) -> @execution.ExecutionCapacity? {
  guard self is AcquisitionEnvironment(_) else { return Some(capacity) }
  let hash = @encode.hash_writer_construction_inventory(0, 0).unwrap()
  let pinned = @execution.preparation_representation_cost({
    record_headers: 3L,
    reference_slots: 3L,
    scalar_words: 1L,
    owned_utf16_units: 0L,
    owned_wire_bytes: 32L,
  }).unwrap()
  let during_check = @execution.preparation_representation_cost({
    record_headers: hash.record_headers,
    reference_slots: hash.reference_slots,
    scalar_words: hash.scalar_words,
    owned_utf16_units: hash.owned_utf16_units,
    owned_wire_bytes: hash.owned_wire_bytes + max_secret_bytes.to_int64(),
  })
  guard during_check is Some(check) &&
    @execution.checked_preparation_add_product(
      @execution.execution_capacity_retained_bytes(capacity),
      pinned,
      1L,
    )
    is Some(retained) &&
    @execution.checked_preparation_add_product(
      @execution.execution_capacity_execution_bytes(capacity),
      pinned + check,
      1L,
    )
    is Some(execution) else {
    return None
  }
  @execution.execution_capacity(retained, execution)
}

///|
pub(all) struct InstalledHttpSourceDefinition {
  site : @credential.InstalledCredentialSite
  origin : String
  ca_path : String?
  public_key_path : String?
  secret : InstalledHttpSourceSecret
  authentication : @http.RestAuth
  connection : String
  registration : String
  revision : String
  profile_site_path : String
  account_wire : String
  declaration : @row_source_host.RowDeclaration
  capacity : @execution.ExecutionCapacity
  input_limits : @row_source_host.RowInputLimits
  bounds : InstalledHttpSourceReadBounds
  max_secret_bytes : Int32
  max_ca_bytes : Int32
  operations : FixedArray[InstalledHttpSourceOperation]
  codec : (InstalledHttpSourceReadSelection) -> Result[
    InstalledHttpSourceCodec[InstalledHttpSourceCodecIssue],
    InstalledHttpSourceCodecIssue,
  ]
}

///|
pub(all) struct InstalledHttpSourcePage {
  rows_wire : String
  row_count : Int32
  row_keys : Array[String]
  position : @reader.Position
}

///|
pub(all) struct InstalledHttpSourceTypedPage {
  columns : Array[String]
  rows : Array[Array[@admitted.CheckedValue]]
  position : @reader.Position
}

///|
pub(all) enum InstalledHttpSourceProjection {
  Observation
  Verified
  ObservationAfter(Int64)
  Followups(@reader.ReadFollowups)
  Rows(InstalledHttpSourcePage)
  TypedRows(InstalledHttpSourceTypedPage)
}

///|
priv enum InstalledHttpSourceRows {
  JsonRows(InstalledHttpSourcePage)
  ValueRows(InstalledHttpSourceTypedPage)
}

///|
pub(all) struct InstalledHttpSourceObservation {
  response : @http.Receipt
  retry_after : @http.CredentialObservedHeader?
  observed_at_ms : Int64
  authorised_until_ms : Int64
}

///|
priv struct InstalledHttpSourceResponseEvidence {
  request : @http.Request
  observation : InstalledHttpSourceObservation
  charge : @row_source_host.RowPageCharge
}

///|
pub(all) enum InstalledHttpSourceIssue[CodecIssue, ExchangeIssue] {
  SourceNotCurrent
  ForeignResponse
  RequestLimit
  RowLimit
  PageLimit
  DuplicateKey
  RepeatedCursor
  Read(ClientInstalledSourceReadIssue)
  Row(@row_source_host.RowHostIssue)
  Codec(CodecIssue)
  Exchange(ExchangeIssue)
}

///|
pub(all) struct InstalledHttpSourceCodec[Issue] {
  request : (String?, Int64) -> Result[@http.Request, Issue]
  // Price this response from the charged body before projecting it into rows.
  response_capacity : ((@http.Request, @http.Response) -> Result[
    @execution.ExecutionCapacity,
    Issue,
  ])?
  consume : (@http.Request, @http.Response, Int64) -> Result[
    InstalledHttpSourceProjection,
    Issue,
  ]
}

///|
/// The credential owner calls enter at physical entry and gives receive the
/// actual body before the original response's disclosure is checked.
pub type InstalledHttpSourceExchange[Issue] = async (
  @http.Request,
  Int32,
  () -> Bool,
  (Bytes) -> Result[
    @row_source_host.RowPageCharge,
    @row_source_host.RowHostIssue,
  ],
) -> Result[
  (InstalledHttpSourceObservation, @row_source_host.RowPageCharge),
  Issue,
] noraise

///|
pub(all) struct InstalledHttpSourceReadBounds {
  page : @row_source_host.RowPageLimits
  max_rows : Int32
  max_pages : Int32
  max_responses : Int32
  transfer_bytes : Int64
  execution_bytes : Int64
}

///|
/// The caller retains the original Read for cleanup on either outcome.
/// Both shapes admit the same response loop and bounded residual capture.
pub async fn[CodecIssue, ExchangeIssue] capture_installed_http_source(
  selected : ClientInstalledOriginalSourceRead,
  ledger : @resources.Ledger,
  nonce : String,
  bounds : InstalledHttpSourceReadBounds,
  codec : InstalledHttpSourceCodec[CodecIssue],
  exchange : InstalledHttpSourceExchange[ExchangeIssue],
  transport_closed : () -> Bool,
  still_current : () -> Bool,
  wait : async (Int64) -> Result[Unit, ExchangeIssue] noraise,
  yield_turn : async () -> Bool noraise,
) -> Result[
  @row_source_host.RowSourceCapture,
  InstalledHttpSourceIssue[CodecIssue, ExchangeIssue],
] noraise {
  let settled = Ref(false)
  let stop = _ => settled.val || transport_closed()
  let (read, started, borrow) = match selected {
    OriginalQueryRead(read, _, acquisition, capacity) => {
      let provider = capacity.provider.map(selected => selected.1)
      (
        read,
        start_installed_source_read_provider_rows(
          read,
          acquisition,
          provider,
          nonce,
          stop,
          bounds.transfer_bytes,
          bounds.execution_bytes,
        ),
        run => @row_source_host.borrow_row_run_responses(run, acquisition),
      )
    }
    OriginalWholeRead(read, _, acquisition, _) =>
      (
        read,
        start_installed_whole_source_read_rows(
          read,
          acquisition,
          nonce,
          stop,
          bounds.transfer_bytes,
          bounds.execution_bytes,
          expected_ledger=Some(ledger),
        ),
        run => @row_source_host.borrow_row_input_run_responses(run, acquisition),
      )
    SourceOccurrenceMismatch => return Err(Read(ForeignOriginal))
  }
  let run = match started {
    Ok(value) => value
    Err(issue) => return Err(Read(issue))
  }
  let responses = match
    @row_source_host.begin_row_run_with_page_limits(
      run,
      bounds.page,
      bounds.max_rows,
    )
    .bind(_ => borrow(run))
    .bind(borrow => {
      @row_source_host.bind_row_run_response_borrow_cleanup(
        borrow, transport_closed,
      ).map(_ => borrow)
    }) {
    Ok(value) => value
    Err(issue) => return Err(Row(issue))
  }
  let current = () => {
    still_current() && check_installed_source_read_current(read) is Ok(_)
  }
  match
    drive_installed_http_source_pages(
      responses, codec, exchange, bounds, current, wait,
    ) {
    Ok(_) => settled.val = true
    Err(issue) => return Err(issue)
  }
  match @row_source_host.begin_row_capture(run) {
    Ok(_) => ()
    Err(issue) => return Err(Row(issue))
  }
  while current() {
    match @row_source_host.advance_row_capture(run, 64) {
      Ok((true, _)) => break
      Ok((false, _)) => if !yield_turn() { return Err(SourceNotCurrent) }
      Err(issue) => return Err(Row(issue))
    }
  }
  guard current() else { return Err(SourceNotCurrent) }
  let capture = match selected {
    OriginalWholeRead(_) =>
      capture_installed_whole_source_read(read).map_err(issue => Read(issue))
    _ => @row_source_host.capture_row_run(run).map_err(issue => Row(issue))
  }
  match capture {
    Err(issue) => Err(issue)
    Ok(capture) =>
      @row_source_host.retire_row_run_response_workspace(responses)
      .map(_ => capture)
      .map_err(issue => Row(issue))
  }
}

///|
/// Drive the original accounted row receiver. The connector owns only the
/// request and page codec, and the supplied exchange owns the physical send.
async fn[CodecIssue, ExchangeIssue] drive_installed_http_source_pages(
  borrow : @row_source_host.RowRunResponseBorrow,
  codec : InstalledHttpSourceCodec[CodecIssue],
  exchange : InstalledHttpSourceExchange[ExchangeIssue],
  bounds : InstalledHttpSourceReadBounds,
  current : () -> Bool,
  wait : async (Int64) -> Result[Unit, ExchangeIssue] noraise,
) -> Result[Unit, InstalledHttpSourceIssue[CodecIssue, ExchangeIssue]] noraise {
  let (run, _) = match @row_source_host.row_run_response_original(borrow) {
    Ok(value) => value
    Err(issue) => return Err(Row(issue))
  }
  let check = () => if current() { Ok(()) } else { Err(SourceNotCurrent) }
  let declaration : @reader.ReadDeclaration[
    InstalledHttpSourceRows,
    InstalledHttpSourceResponseEvidence,
    InstalledHttpSourceIssue[CodecIssue, ExchangeIssue],
    Unit,
  ] = {
    next: position => {
      check().bind(_ => {
        (codec.request)(position.cursor, position.remaining_rows)
        .map(request => Some(request))
        .map_err(issue => Codec(issue))
      })
    },
    inspect: _ => Ok(()),
    exhausted: _ => false,
    keys: page => {
      match page {
        JsonRows(page) => Some(page.row_keys)
        ValueRows(_) => None
      }
    },
    accept: (receipt, evidence, position, remaining) => {
      let observed = evidence.observation
      let remaining_ms = if observed.observed_at_ms >= 0L &&
        observed.authorised_until_ms > observed.observed_at_ms {
        observed.authorised_until_ms - observed.observed_at_ms
      } else {
        0L
      }
      if observed.retry_after is Some(header) {
        if @http.choose_http_retry(
            ReadOnly,
            Received(receipt.response.status),
            {
              remaining_attempts: remaining,
              remaining_ms,
              observed_at_ms: observed.observed_at_ms,
              transient_delay_ms: 0L,
              retryable_read_statuses: [],
              retry_lost_read_reply: false,
            },
            headers=[header],
          )
          is RetryAfter(delay) {
          return Ok(RetryAfter(delay))
        }
      }
      if codec.response_capacity is Some(quote) {
        let required = match quote(evidence.request, receipt.response) {
          Ok(capacity) => capacity
          Err(issue) => return Err(Codec(issue))
        }
        match
          @row_source_host.grow_row_run_response_capacity(borrow, required) {
          Ok(_) => ()
          Err(issue) => return Err(Row(issue))
        }
      }
      (codec.consume)(
        evidence.request,
        receipt.response,
        position.remaining_rows,
      )
      .map_err(issue => Codec(issue))
      .bind(projected => {
        match projected {
          Observation => Ok(@reader.Observation)
          Verified => Ok(@reader.Verified)
          ObservationAfter(0L) => Ok(@reader.Observation)
          ObservationAfter(delay) if delay > 0L && delay < remaining_ms =>
            Ok(@reader.RetryAfter(delay))
          ObservationAfter(_) => Err(SourceNotCurrent)
          Followups(next) => Ok(@reader.Followups(next))
          TypedRows(page) =>
            Ok(
              @reader.Rows(
                ValueRows(page),
                page.rows.length(),
                page.position,
                receipt.use_cid,
              ),
            )
          Rows(page) =>
            Ok(
              @reader.Rows(
                JsonRows(page),
                page.row_count,
                page.position,
                receipt.use_cid,
              ),
            )
        }
      })
    },
  }
  let outcome = @reader.read_with_evidence(
    declaration,
    {
      max_requests: bounds.max_responses,
      max_rows: bounds.max_rows.to_int64(),
    },
    async fn(
      request,
      attempt,
    ) -> Result[
      (@http.Receipt, InstalledHttpSourceResponseEvidence),
      InstalledHttpSourceIssue[CodecIssue, ExchangeIssue],
    ] noraise {
      match
        @row_source_host.ensure_row_run_response_transfer_capacity(
          borrow,
          request.max_response_bytes.to_int64(),
        ) {
        Ok(_) => ()
        Err(issue) => return Err(Row(issue))
      }
      exchange(
        request,
        attempt,
        () => {
          current() &&
          @row_source_host.begin_row_run_response_attempt(borrow) is Ok(_)
        },
        body => @row_source_host.charge_row_run_response_body(run, body),
      )
      .map(evidence => {
        let (observation, charge) = evidence
        (observation.response, { request, observation, charge, })
      })
      .map_err(issue => Exchange(issue))
    },
    {
      current: check,
      consume: (projected, evidence, _) => {
        let (accepted, expected) = match projected {
          JsonRows(page) =>
            (
              @row_source_host.accept_charged_row_run_page(
                run,
                evidence.charge,
                @utf8.encode(page.rows_wire),
              ),
              page.row_count,
            )
          ValueRows(page) =>
            (
              @row_source_host.accept_charged_row_run_values(
                run,
                evidence.charge,
                page.columns,
                page.rows,
              ),
              page.rows.length(),
            )
        }
        match accepted {
          Ok(count) if count == expected => Ok(())
          Ok(_) => Err(ForeignResponse)
          Err(issue) => Err(Row(issue))
        }
      },
      observe: (evidence, delay) => {
        match
          @row_source_host.consume_row_run_observation_charge(
            run,
            evidence.charge,
          ) {
          Err(issue) => Err(Row(issue))
          Ok(_) =>
            match delay {
              Some(delay) => wait(delay).map_err(issue => Exchange(issue))
              None => Ok(())
            }
        }
      },
    },
    max_pages=Some(bounds.max_pages),
    retain_accepted=false,
  )
  match outcome {
    Ok(_) => @row_source_host.finish_row_run(run).map_err(issue => Row(issue))
    Err(
      {
        issue: Provider(issue, _)
        | Exchange(issue)
        | Observation(issue)
        | Page(issue),
        ..
      },
    ) => Err(issue)
    Err({ issue: Allowance(RowLimit), .. }) => Err(RowLimit)
    Err({ issue: Allowance(RepeatedCursor), .. }) => Err(RepeatedCursor)
    Err({ issue: PageLimit, .. }) => Err(PageLimit)
    Err({ issue: DuplicateKey, .. }) => Err(DuplicateKey)
    Err({ issue: NestedFollowups | VerificationMismatch, .. }) =>
      Err(ForeignResponse)
    Err({ issue: Allowance(RequestLimit) | RateLimited(_), .. }) =>
      Err(RequestLimit)
  }
}
