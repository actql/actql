///|
/// The shared transport request ceiling, also used by HTTP File Listing declarations.
pub const INSTALLED_HTTP_SOURCE_REQUEST_TIMEOUT_MS : Int32 = 30000

///|
pub(all) enum InstalledHttpSourceCodecIssue {
  ProviderQuotaExhausted
  RowBound
  ResponseCapacity
  InvalidResponse
  DuplicateIdentity
  IdentityMismatch
  ProjectDecodePageRequired(String)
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
  JsonPost
}

///|
pub(all) enum InstalledHttpSourceRoute {
  FixedPath(String, @http.CredentialReadRoute)
  SelectedExactPath(Map[String, String])
}

///|
pub(all) enum InstalledHttpSourceMetadataAuthorization {
  NoMetadataAuthorization
  ConfiguredMetadataResource
  SelectedMetadataResource
}

///|
pub(all) struct InstalledHttpSourceOperation {
  name : String
  route : InstalledHttpSourceRoute
  verb : InstalledHttpSourceMethod
  metadata : InstalledHttpSourceMetadataAuthorization
  request_headers : Array[(String, String)]
  response_headers : Array[String]
}

///|
pub struct InstalledHttpSourceReadSelection {
  priv selected : ClientInstalledOriginalSourceRead
  source : String
  invocation_cid : String
  reference : (@admitted.ReferenceIssuer, InstalledHttpSourceReference)?
}

///|
pub fn installed_http_source_read_selection(
  selected : ClientInstalledOriginalSourceRead,
  source : String,
  invocation_cid : String,
  reference~ : (@admitted.ReferenceIssuer, InstalledHttpSourceReference)? = None,
) -> InstalledHttpSourceReadSelection {
  { selected, source, invocation_cid, reference, }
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
pub fn InstalledHttpSourceReadSelection::request_wire(self : Self) -> String? {
  match self.selected {
    OriginalQueryRead(_, _, acquisition, _) =>
      @row_source_host.row_acquisition_request_wire(acquisition).to_option()
    OriginalWholeRead(_, _, acquisition, _) =>
      @row_source_host.row_input_acquisition_request_wire(acquisition).to_option()
    SourceOccurrenceMismatch => None
  }
}

///|
pub fn InstalledHttpSourceReadSelection::target_resource(
  self : Self,
) -> String? {
  installed_http_source_target_resource(self.selected)
}

///|
fn installed_http_source_target_resource(
  selected : ClientInstalledOriginalSourceRead,
) -> String? {
  match selected {
    OriginalQueryRead(_, _, acquisition, _) =>
      Some(@row_source_host.row_query_acquisition_target_resource(acquisition))
    OriginalWholeRead(_, _, acquisition, _) =>
      Some(@row_source_host.row_input_acquisition_target_resource(acquisition))
    SourceOccurrenceMismatch => None
  }
}

///|
pub fn InstalledHttpSourceReadSelection::column_contract(
  self : Self,
  index : Int32,
) -> @contract.Contract? {
  match self.selected {
    OriginalQueryRead(_, _, acquisition, _) =>
      @row_source_host.row_acquisition_column_contract(acquisition, index)
    OriginalWholeRead(_, _, acquisition, _) =>
      @row_source_host.row_input_acquisition_column_contract(acquisition, index)
    SourceOccurrenceMismatch => None
  }
}

///|
pub struct InstalledHttpSourceQueryFilter {
  expression : @lower.Expression
  declaration : @environment.SourcePushdown?
}

///|
/// Lend the checked Filter only when it leads this original acquisition's
/// generated sequence. The original Filter remains part of local evaluation.
pub fn InstalledHttpSourceReadSelection::leading_row_filter(
  self : Self,
) -> InstalledHttpSourceQueryFilter? {
  guard self.selected is OriginalQueryRead(_, requirement, _, _) else {
    return None
  }
  let sequence = @planning.query_material_owner(
    @planning.query_requirement_material(requirement),
  )
  let query = @query.query_sequence_requirement(sequence)
  let generated = @query.query_generated_sequence(sequence)
  let original_filter = @sourceviews.query_acquisition_filter_index(query)
  guard @execution.generated_sequence_step_index_at(generated, 0) ==
    Some(original_filter) &&
    @execution.generated_sequence_step_at(generated, 0)
    is Some(@lower.RowStep(kernel)) &&
    @lower.kernel_body(kernel) is @lower.Filter(expression) else {
    return None
  }
  Some({
    expression,
    declaration: @planning.query_requirement_source_pushdown(requirement),
  })
}

///|
pub fn[T, Prepared, Issue] InstalledHttpSourceReadSelection::prepare_with_leading_filter(
  self : Self,
  original : T,
  render : (T, @lower.Expression) -> Result[
    (T, @environment.PushdownDecision),
    @environment.PushdownResidualReason,
  ],
  prepare : (T) -> Result[Prepared, Issue],
) -> Result[(T, Prepared), Issue] {
  if self.leading_row_filter() is Some(filter) {
    let (candidate, decision) = @planning.apply_source_pushdown(
      original,
      filter.declaration,
      FilterExpression(filter.expression),
      requirement => {
        match requirement {
          FilterExpression(expression) => render(original, expression)
          _ => Err(ImplementationUnavailable)
        }
      },
    )
    if (decision is Exact || decision is Prefilter) &&
      prepare(candidate) is Ok(prepared) {
      return Ok((candidate, prepared))
    }
  }
  prepare(original).map(prepared => (original, prepared))
}

///|
pub fn InstalledHttpSourceReadSelection::source_identity(
  self : Self,
) -> (String, String)? {
  match self.selected {
    OriginalQueryRead(_, requirement, _, _) =>
      Some(@planning.query_requirement_source(requirement))
    OriginalWholeRead(_, acquisition, _, _) =>
      @planning.source_acquisition_evidence_facts(acquisition).map(facts => {
        (facts.source_ref, facts.source_contract_cid)
      })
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
  profile : InstalledHttpSourceProfile
  origin : String
  site_fields : Map[String, @decode.Cursor]
  files : Map[String, InstalledHttpSourceSelectedFile]
  project_store_command : InstalledHttpSourceStoreCommandProjector?
  fund : (Int64, Int64) -> Bool
}

///|
/// The host keeps the original configuration envelope. The protocol reads
/// only its own settings through the checked field views.
pub struct InstalledHttpSourceProfile {
  priv original : @decode.Cursor
  priv adopted_relation_catalog : Ref[
    @row_source_host.AdoptedRelationCatalogRead?,
  ]?
  dimensions : InstalledHttpSourceDimensions?
  priv default_policy : InstalledJsonSourceReaderPolicy?
  priv site_classifications : Map[String, @environment.DataClassification]
}

///|
/// Admitted dimensions for sizing the codec and projecting the provider page.
pub(all) struct InstalledHttpSourceDimensions {
  response_bytes : Int32
  response_nodes : Int32
  response_depth : Int32
  total_response_bytes : Int64
  rows : Int32
  pages : Int32
  requests : Int32
  page_size : Int32
  request_bytes : Int32
  value_nodes : Int32
  value_text_bytes : Int32
  declaration_bytes : Int32
  declaration_nodes : Int32
}

///|
let installed_http_source_dimension_fields : Array[String] = [
  "maxResponseBytes", "maxNodes", "maxDepth", "maxTotalResponseBytes", "maxRows",
  "maxPages", "maxRequests", "perPage", "maxRequestBytes", "maxValueNodes", "maxValueTextBytes",
  "maxDeclarationBytes", "maxDeclarationNodes",
]

///|
fn installed_http_source_dimensions(
  original : @decode.Cursor,
) -> InstalledHttpSourceDimensions? {
  guard @decode.lookup_original_field(original, "limits") is Some(limits) else {
    return None
  }
  let number = name => {
    @decode.lookup_original_field(limits, name).bind(value => {
      @decode.int32(value).to_option()
    })
  }
  let positive = name => number(name).filter(value => value > 0)
  let request_bytes = match
    @decode.lookup_original_field(limits, "maxRequestBytes") {
    None => 0
    Some(value) => {
      guard @decode.int32(value) is Ok(bytes) && bytes > 0 else { return None }
      bytes
    }
  }
  guard positive("maxResponseBytes") is Some(response_bytes) &&
    positive("maxNodes") is Some(response_nodes) &&
    positive("maxDepth") is Some(response_depth) &&
    @decode.lookup_original_field(limits, "maxTotalResponseBytes")
    is Some(total) &&
    @decode.safe_integer(total) is Ok(total_response_bytes) &&
    total_response_bytes > 0L &&
    positive("maxRows") is Some(rows) &&
    positive("maxPages") is Some(pages) &&
    positive("maxRequests") is Some(requests) &&
    positive("perPage") is Some(page_size) &&
    positive("maxValueNodes") is Some(value_nodes) &&
    number("maxValueTextBytes") is Some(value_text_bytes) &&
    value_text_bytes >= 0 &&
    positive("maxDeclarationBytes") is Some(declaration_bytes) &&
    positive("maxDeclarationNodes") is Some(declaration_nodes) else {
    return None
  }
  Some({
    response_bytes,
    response_nodes,
    response_depth,
    total_response_bytes,
    rows,
    pages,
    requests,
    page_size,
    request_bytes,
    value_nodes,
    value_text_bytes,
    declaration_bytes,
    declaration_nodes,
  })
}

///|
pub fn installed_http_source_profile(
  original : @decode.Cursor,
  origin_units~ : Int32 = 0,
) -> InstalledHttpSourceProfile {
  let default_policy = if @decode.lookup_original_field(original, "limits")
    is None {
    installed_json_source_reader_policy(0, origin_units)
  } else {
    None
  }
  let dimensions = match default_policy {
    None => installed_http_source_dimensions(original)
    Some(policy) => {
      let limits = policy.limits
      // The original Host budget can cover a response for each admitted
      // detail row as well as the list pages. The selected reader still
      // accounts for its own sequence, row and received byte limits.
      installed_json_source_response_count(
        limits.max_rows,
        limits.page_size,
        limits.max_rows,
      ).map(requests => {
        response_bytes: limits.response_bytes,
        response_nodes: limits.response_nodes,
        response_depth: limits.response_depth,
        total_response_bytes: limits.total_response_bytes,
        rows: limits.max_rows,
        pages: limits.quoted_responses,
        requests,
        page_size: limits.page_size,
        request_bytes: @http.CREDENTIAL_MAX_REQUEST_BYTES,
        value_nodes: limits.value_nodes,
        value_text_bytes: limits.value_text_bytes,
        declaration_bytes: policy.declaration_bytes,
        declaration_nodes: policy.declaration_nodes,
      })
    }
  }
  {
    original,
    dimensions,
    default_policy,
    site_classifications: Map([]),
    adopted_relation_catalog: None,
  }
}

///|
/// The installed declaration can borrow the current Catalog only during
/// connector admission. Copies of the profile lose the same loan on return.
pub fn[T] InstalledHttpSourceProfile::with_adopted_relation_catalog(
  self : Self,
  catalog : @row_source_host.AdoptedRelationCatalogRead?,
  admit : (Self) -> T,
) -> T {
  guard catalog is Some(_) else { return admit(self) }
  let loan = Ref(catalog)
  defer {
    loan.val = None
  }
  admit({ ..self, adopted_relation_catalog: Some(loan), })
}

///|
pub fn InstalledHttpSourceProfile::adopted_relation_catalog(
  self : Self,
) -> @row_source_host.AdoptedRelationCatalogRead? {
  self.adopted_relation_catalog.bind(loan => loan.val)
}

///|
pub fn InstalledHttpSourceProfile::reader_defaults(
  self : Self,
) -> InstalledJsonSourceReaderPolicy? {
  self.default_policy
}

///|
pub fn InstalledHttpSourceProfile::secret_bytes(self : Self) -> Int32? {
  match self.default_policy {
    Some(policy) => Some(policy.secret_bytes)
    None =>
      @decode.lookup_original_field(self.original, "limits")
      .bind(limits => @decode.lookup_original_field(limits, "maxSecretBytes"))
      .bind(value => @decode.int32(value).to_option())
      .filter(bytes => bytes > 0)
  }
}

///|
/// An adopted ceiling for the entire File Listing, independent of each HTTP exchange.
pub fn InstalledHttpSourceProfile::file_listing_duration_ms(
  self : Self,
) -> Result[Int64?, InstalledHttpSourceInstallationIssue] {
  match
    @decode.lookup_original_field(self.original, "limits").bind(limits => {
      @decode.lookup_original_field(limits, "maxListingDurationMs")
    }) {
    None => Ok(None)
    Some(field) =>
      match @decode.safe_integer(field) {
        Ok(value) if value > 0L => Ok(Some(value))
        _ => Err(Limits)
      }
  }
}

///|
pub fn InstalledHttpSourceProfile::fields(
  self : Self,
  names : Array[String],
) -> Result[@decode.ObjectView, @decode.Issue] {
  @decode.closed_object_without(self.original, names, [
    "version", "siteProfilePath", "accountConfigurationWire", "limits", "metadataResources",
  ])
}

///|
pub fn InstalledHttpSourceProfile::limits(
  self : Self,
  names : Array[String],
) -> Result[@decode.ObjectView, InstalledHttpSourceInstallationIssue] {
  guard @decode.lookup_original_field(self.original, "limits") is Some(limits) else {
    return Err(Profile)
  }
  @decode.closed_object_without(
    limits,
    names,
    (installed_http_source_dimension_fields + ["maxSecretBytes", "maxCaBytes"]).filter(field => {
        !names.contains(field)
      },
    ),
  ).map_err(_ => Limits)
}

///|
pub fn InstalledHttpSourceProfile::list_limits(
  self : Self,
  metadata_fields : Array[String],
) -> Result[@decode.ObjectView, InstalledHttpSourceInstallationIssue] {
  self.limits(
    [
      "maxCursorBytes", "maxIdentityBytes", "maxTargetBytes", "maxRouteComponentBytes",
      "maxRowsWireBytes", "maxRowsWireNodes", "maxRowsWireDepth",
    ] +
    metadata_fields,
  )
}

///|
pub(all) enum InstalledHttpSourceSecret {
  File(String)
  Environment(String)
  Resolver
}

///|
/// Bind an admitted provider setting to a single route component.
pub fn installed_http_source_route_component(
  profile : InstalledHttpSourceProfile,
  value : String,
) -> Result[String, InstalledHttpSourceInstallationIssue] {
  let (max_bytes, target_bytes) = match profile.reader_defaults() {
    Some(policy) => (policy.name_bytes, policy.limits.target_bytes)
    None => {
      guard @decode.lookup_original_field(profile.original, "limits")
        is Some(raw) &&
        @decode.open_object(raw) is Ok(limits) &&
        installed_http_source_positive_int(limits, "maxRouteComponentBytes")
        is Some(max_bytes) &&
        installed_http_source_positive_int(limits, "maxTargetBytes")
        is Some(target_bytes) else {
        return Err(Limits)
      }
      (max_bytes, target_bytes)
    }
  }
  guard !value.is_empty() &&
    value != "." &&
    value != ".." &&
    @scalar.admit_utf8_length(value, max_bytes) is Ok(_) &&
    @http.encode_async_query_component(value, target_bytes) is Some(component) else {
    return Err(Limits)
  }
  Ok(component)
}

///|
pub type InstalledHttpSourceResponseCapacity[Issue] = (
  InstalledHttpSourceRequest,
  InstalledHttpSourceAcceptedReply,
) -> Result[@execution.ExecutionCapacity, Issue]

///|
pub(all) enum InstalledHttpSourceReaderFactory {
  Pages(
    (InstalledHttpSourceReadSelection) -> Result[
      InstalledHttpSourceCodec[InstalledHttpSourceCodecIssue],
      InstalledHttpSourceCodecIssue,
    ],
  )
  AsyncQuery(
    (InstalledHttpSourceReadSelection) -> Result[
      (
        InstalledHttpAsyncQueryCodec[InstalledHttpSourceCodecIssue],
        InstalledHttpSourceResponseCapacity[InstalledHttpSourceCodecIssue],
      ),
      InstalledHttpSourceCodecIssue,
    ],
  )
}

///|
pub(all) struct InstalledHttpSourceDefinition {
  connector_id : String
  authentication : @http.RestAuth
  declaration : @row_source_host.RowDeclaration
  capacity : @execution.ExecutionCapacity
  operations : FixedArray[InstalledHttpSourceOperation]
  reader : InstalledHttpSourceReaderFactory
}

///|
pub(all) struct InstalledHttpSourceRequest {
  operation : String
  path : String
  body : Bytes
}

///|
pub(all) enum InstalledHttpSourcePosition {
  Cursor(String)
  More
  EmptyTail(String)
  Verify(InstalledHttpSourceRequest, @reader.VerificationContinuation)
  Done
}

///|
pub(all) struct InstalledHttpSourceFollowup {
  request : InstalledHttpSourceRequest
  key : String
}

///|
pub(all) struct InstalledHttpSourcePage {
  rows_wire : String
  row_count : Int32
  row_keys : Array[String]?
  position : InstalledHttpSourcePosition
}

///|
pub(all) struct InstalledHttpSourceTypedPage {
  columns : Array[String]
  rows : Array[Array[@admitted.CheckedValue]]
  row_keys : Array[String]?
  position : InstalledHttpSourcePosition
}

///|
pub(all) enum InstalledHttpSourceProjection {
  Observation
  ContinuePage
  Verified
  ObservationAfter(Int64)
  Followups(
    FixedArray[InstalledHttpSourceFollowup],
    InstalledHttpSourcePosition,
  )
  ContinueFollowup(InstalledHttpSourceRequest)
  FileListing(@reader.FileListingPage)
  Rows(InstalledHttpSourcePage)
  TypedRows(InstalledHttpSourceTypedPage)
}

///|
pub(all) struct InstalledHttpSourceConsumed {
  projection : InstalledHttpSourceProjection
  /// The original rows inspected before projection, including repeated rows.
  observed_rows : Int32
}

///|
pub fn installed_http_source_consumed(
  projection : InstalledHttpSourceProjection,
) -> InstalledHttpSourceConsumed {
  { projection, observed_rows: 0, }
}

///|
priv enum InstalledHttpSourceRows {
  ListingRows(Bytes)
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
  request : InstalledHttpSourceRequest
  observation : InstalledHttpSourceObservation
  charge : @row_source_host.RowPageCharge
}

///|
pub(all) enum InstalledHttpSourceIssue[CodecIssue, ExchangeIssue] {
  SourceNotCurrent
  InvalidRequest
  ForeignResponse
  HttpStatus(Int32)
  AsyncQueryUnknown
  AsyncQueryOriginalUnavailable
  AsyncQueryProviderFailed
  RequestLimit
  ProviderQuotaExhausted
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
/// Constructed only by the shared Reader after charging and accepting the
/// original response. Connectors can use its body without rechecking status.
pub struct InstalledHttpSourceAcceptedReply {
  receipt : @http.Receipt
  priv decoded_body : Bytes?
  priv followup_key : String?
  priv fund_workspace : (@execution.ExecutionCapacity) -> Bool
  remaining_requests : Int32
  received_bytes : Int64
  received_responses : Int32
  largest_received_body : Int32
}

///|
pub fn InstalledHttpSourceAcceptedReply::body(self : Self) -> Bytes {
  self.decoded_body.unwrap_or(self.receipt.response.body)
}

///|
pub type InstalledHttpSourceGzip = (Bytes, Int32) -> Result[
  Bytes,
  InstalledHttpSourceCodecIssue,
]

///|
/// A declared terminal rate limit: all 429 responses or a 403 carrying
/// Retry-After or an exhausted remaining allowance.
pub(all) struct InstalledHttpQuotaRefusal {
  remaining_header : String
  retry_after_header : String
}

///|
pub(all) struct InstalledHttpSourceCodec[Issue] {
  request : (String?, Int64) -> Result[InstalledHttpSourceRequest?, Issue]
  retire : (() -> Bool)?
  quota_refusal : InstalledHttpQuotaRefusal?
  // Price this response from the charged body before projecting it into rows.
  response_capacity : InstalledHttpSourceResponseCapacity[Issue]?
  consume : (
    InstalledHttpSourceRequest,
    InstalledHttpSourceAcceptedReply,
    Int64,
  ) -> Result[InstalledHttpSourceConsumed, Issue]
}

///|
/// The credential owner calls enter at physical entry and gives receive the
/// actual body before the original response's disclosure is checked.
pub(all) enum InstalledHttpSourceReader[Issue] {
  Pages(InstalledHttpSourceCodec[Issue])
  AsyncQuery(
    InstalledHttpAsyncQueryCodec[Issue],
    InstalledHttpAsyncQueryRecord,
    InstalledHttpSourceResponseCapacity[Issue],
  )
}

///|
pub fn[Issue] InstalledHttpSourceReader::map_response_capacity(
  self : Self[Issue],
  map : (InstalledHttpSourceResponseCapacity[Issue]) -> InstalledHttpSourceResponseCapacity[
    Issue,
  ],
) -> Self[Issue] {
  match self {
    Pages(codec) =>
      Pages({ ..codec, response_capacity: codec.response_capacity.map(map), })
    AsyncQuery(codec, record, capacity) =>
      AsyncQuery(codec, record, map(capacity))
  }
}

///|
pub fn[Issue] InstalledHttpSourceReader::retire(self : Self[Issue]) -> Bool {
  match self {
    Pages(codec) => codec.retire.map_or(true, retire => retire())
    AsyncQuery(_) => true
  }
}

///|
priv enum InstalledHttpSourceDriver[Issue] {
  Pages(InstalledHttpSourceCodec[Issue])
  AsyncQuery(InstalledHttpAsyncQuery[Issue])
}

///|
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
pub(all) struct InstalledHttpFileListingReceiver {
  issuer : @admitted.ReferenceIssuer
  monotonic_ms : () -> Int64
}

///|
/// The caller retains the original Read for cleanup on either outcome.
/// Both shapes admit the same response loop and bounded residual capture.
pub async fn[CodecIssue, ExchangeIssue] capture_installed_http_source(
  selected : ClientInstalledOriginalSourceRead,
  ledger : @resources.Ledger,
  nonce : String,
  bounds : InstalledHttpSourceReadBounds,
  reader : InstalledHttpSourceReader[CodecIssue],
  bind_request : (InstalledHttpSourceRequest) -> @http.Request?,
  exchange : InstalledHttpSourceExchange[ExchangeIssue],
  transport_closed : () -> Bool,
  still_current : () -> Bool,
  wait : async (Int64) -> Result[Unit, ExchangeIssue] noraise,
  yield_turn : async () -> Bool noraise,
  keyless_resource? : String,
  file_listing? : InstalledHttpFileListingReceiver,
  reference_issuer? : @admitted.ReferenceIssuer,
  gzip? : InstalledHttpSourceGzip,
) -> Result[
  @row_source_host.RowSourceCapture,
  InstalledHttpSourceIssue[CodecIssue, ExchangeIssue],
] noraise {
  let keys_required = !(keyless_resource is Some(resource) &&
    installed_http_source_target_resource(selected) == Some(resource))
  let settled = Ref(false)
  let stop = _ => settled.val || transport_closed()
  let (read, started, borrow, provider) = match selected {
    OriginalQueryRead(read, _, acquisition, capacity) => {
      let provider = capacity.provider.map(selected => selected.1)
      let started = match file_listing {
        Some(_) =>
          start_installed_source_read_listing_rows(
            read,
            acquisition,
            provider,
            nonce,
            stop,
            bounds.transfer_bytes,
            bounds.execution_bytes,
            response_capacity=reader
              is Pages({ response_capacity: Some(_), .. }),
          )
        None =>
          start_installed_source_read_provider_rows(
            read,
            acquisition,
            provider,
            nonce,
            stop,
            bounds.transfer_bytes,
            bounds.execution_bytes,
          )
      }
      (
        read,
        started,
        run => @row_source_host.borrow_row_run_responses(run, acquisition),
        provider,
      )
    }
    OriginalWholeRead(read, _, acquisition, capacity) => {
      // Whole and ordinary reads share a constructor. Match the selected
      // receiver before the codec is allowed to dispatch.
      guard @row_source_host.row_input_acquisition_is_listing(acquisition) ==
        (file_listing is Some(_)) else {
        return Err(Read(ForeignOriginal))
      }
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
        capacity.provider,
      )
    }
    SourceOccurrenceMismatch => return Err(Read(ForeignOriginal))
  }
  let run = match started {
    Ok(value) => value
    Err(issue) => return Err(Read(issue))
  }
  let issuer = match file_listing {
    Some(listing) => Some(listing.issuer)
    None => reference_issuer
  }
  let responses = match
    @row_source_host.begin_row_run_with_page_limits(
      run,
      bounds.page,
      bounds.max_rows,
      reference_issuer=issuer,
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
  let ordered : InstalledHttpOrderedRows? = match reader {
    AsyncQuery({ ordered: Some(plan), .. }, _, _) => {
      guard physical_equal(plan.read, read) && file_listing is None else {
        return Err(Read(ForeignOriginal))
      }
      Some({ plan, full: None, received: 0, output: None, })
    }
    _ => None
  }
  match
    drive_installed_http_source_pages(
      responses,
      reader,
      bind_request,
      exchange,
      bounds,
      provider,
      current,
      wait,
      keys_required,
      file_listing,
      yield_turn,
      ordered~,
      gzip?,
    ) {
    Ok(_) => settled.val = true
    Err(issue) => return Err(issue)
  }
  if ordered is None {
    match @row_source_host.begin_row_capture(run) {
      Ok(_) => ()
      Err(issue) => return Err(Row(issue))
    }
    while current() {
      match @row_source_host.advance_row_capture(run, 64) {
        Ok((true, _)) => break
        Ok((false, _)) => if !yield_turn() { return Err(SourceNotCurrent) }
        Err(
          InputKeys(DuplicateKey(_, _))
          | Residual(Execution(InputKey(_, DuplicateKey(_, _)))) as issue,
        ) => {
          // The received original cannot enter Compute. Return its bounded
          // key validation before handing the separate transport ACK back.
          @row_source_host.close_row_run(run)
          while current() &&
                @row_source_host.cleanup_row_capture(run) is Ok(false) {
            if !yield_turn() {
              break
            }
          }
          return Err(Row(issue))
        }
        Err(issue) => return Err(Row(issue))
      }
    }
  }
  guard current() else { return Err(SourceNotCurrent) }
  let capture = match selected {
    OriginalWholeRead(_) =>
      capture_installed_whole_source_read(read).map_err(issue => Read(issue))
    _ => @row_source_host.capture_row_run(run).map_err(issue => Row(issue))
  }
  match capture {
    Ok(capture) if file_listing is None =>
      @row_source_host.retire_row_run_response_workspace(responses)
      .map(_ => capture)
      .map_err(issue => Row(issue))
    // Listing evidence still borrows the report and original RowRun. Its
    // existing cleanup returns the reservation after the transport ACK.
    _ => capture
  }
}

///|
/// Drive the original accounted row receiver. The connector owns only the
/// request and page codec, and the supplied exchange owns the physical send.
async fn[CodecIssue, ExchangeIssue] drive_installed_http_source_pages(
  borrow : @row_source_host.RowRunResponseBorrow,
  reader : InstalledHttpSourceReader[CodecIssue],
  bind_request : (InstalledHttpSourceRequest) -> @http.Request?,
  exchange : InstalledHttpSourceExchange[ExchangeIssue],
  bounds : InstalledHttpSourceReadBounds,
  initial_capacity : @execution.ExecutionCapacity?,
  current : () -> Bool,
  wait : async (Int64) -> Result[Unit, ExchangeIssue] noraise,
  keys_required : Bool,
  file_listing : InstalledHttpFileListingReceiver?,
  yield_turn : async () -> Bool noraise,
  ordered~ : InstalledHttpOrderedRows? = None,
  gzip? : InstalledHttpSourceGzip,
) -> Result[Unit, InstalledHttpSourceIssue[CodecIssue, ExchangeIssue]] noraise {
  let (run, _) = match @row_source_host.row_run_response_original(borrow) {
    Ok(value) => value
    Err(issue) => return Err(Row(issue))
  }
  if file_listing is Some(_) && @row_source_host.row_run_listing_complete(run) {
    guard current() else { return Err(SourceNotCurrent) }
    return @row_source_host.finish_row_run(run).map_err(issue => Row(issue))
  }
  let (driver, response_capacity) : (
    InstalledHttpSourceDriver[CodecIssue],
    InstalledHttpSourceResponseCapacity[CodecIssue]?,
  ) = match reader {
    Pages(codec) => (Pages(codec), codec.response_capacity)
    AsyncQuery(codec, record, capacity) =>
      (
        AsyncQuery(
          InstalledHttpAsyncQuery::new(codec, record, bounds.max_responses),
        ),
        Some(capacity),
      )
  }
  let check = () => {
    if current() {
      Ok(())
    } else if driver is AsyncQuery(job) && job.unresolved() {
      Err(AsyncQueryUnknown)
    } else {
      Err(SourceNotCurrent)
    }
  }
  let query_issue = issue => {
    match issue {
      State => ForeignResponse
      AttemptsExhausted =>
        if driver is AsyncQuery(job) && job.unresolved() {
          AsyncQueryUnknown
        } else {
          RequestLimit
        }
      OriginalUnavailable => AsyncQueryOriginalUnavailable
      ProviderConfirmedFailure => AsyncQueryProviderFailed
      CodecRefused(issue) | CompletedCodecRefusal(issue) => Codec(issue)
    }
  }
  let listing_start = file_listing.map(listing => (listing.monotonic_ms)())
  let elapsed = () => {
    guard file_listing is Some(listing) && listing_start is Some(start) else {
      return -1L
    }
    let now = (listing.monotonic_ms)()
    if start >= 0L && now >= start {
      now - start
    } else {
      -1L
    }
  }
  let mut provider_capacity = initial_capacity
  let funded_capacity = Ref(initial_capacity)
  let mut retained_keys = empty_http_source_text_inventory
  let mut retained_cursors = empty_http_source_text_inventory
  let mut remaining_observed_rows = bounds.max_rows.to_int64()
  let mut received_bytes = 0L
  let mut largest_received_body = 0
  let fund = fn(
    provider : @execution.ExecutionCapacity,
    keys : InstalledHttpSourceTextInventory,
    cursors : InstalledHttpSourceTextInventory,
  ) -> Result[Unit, InstalledHttpSourceIssue[CodecIssue, ExchangeIssue]] {
    guard keys
      .add_capacity(provider)
      .bind(capacity => cursors.add_capacity(capacity))
      is Some(required) else {
      return Err(Row(Physical(InvalidLimits)))
    }
    // A later response can retain more keys while needing less parser scratch.
    // Keep the original reservation's peak on each axis until the reader closes.
    let capacity = match funded_capacity.val {
      Some(previous) if previous.retained_bytes >= required.retained_bytes &&
        previous.execution_bytes >= required.execution_bytes => previous
      Some(previous) =>
        @execution.execution_capacity(
          Int64::max(previous.retained_bytes, required.retained_bytes),
          Int64::max(previous.execution_bytes, required.execution_bytes),
        ).unwrap()
      None => required
    }
    @row_source_host.grow_row_run_response_capacity(borrow, capacity)
    .map(_ => funded_capacity.val = Some(capacity))
    .map_err(issue => Row(issue))
  }
  let retain_progress = fn(
    row_keys : Array[String]?,
    cursor : String?,
  ) -> Result[Unit, InstalledHttpSourceIssue[CodecIssue, ExchangeIssue]] {
    guard response_capacity is Some(_) &&
      ((row_keys is Some(keys) && !keys.is_empty()) || cursor is Some(_)) else {
      return Ok(())
    }
    guard provider_capacity is Some(provider) else {
      return Err(Row(InvalidState))
    }
    let keys = match row_keys {
      Some(keys) =>
        {
          count: retained_keys.count + keys.length().to_int64(),
          units: keys
          .iter()
          .fold(init=retained_keys.units, (units, key) => {
            units + key.length().to_int64()
          }),
        }
      None => retained_keys
    }
    let cursors = match cursor {
      Some(value) => retained_cursors.append(value)
      None => retained_cursors
    }
    fund(provider, keys, cursors).map(_ => {
      retained_keys = keys
      retained_cursors = cursors
    })
  }
  let decode_body = fn(
    response : @http.Response,
  ) -> Result[Bytes?, InstalledHttpSourceIssue[CodecIssue, ExchangeIssue]] {
    guard driver is AsyncQuery(job) else { return Ok(None) }
    let invalid_body = () => {
      if job.unresolved() {
        AsyncQueryUnknown
      } else {
        ForeignResponse
      }
    }
    let encoding = response.headers
      .iter()
      .find_first(header => header.0 == "content-encoding")
    guard encoding is Some((_, encoding)) else { return Ok(None) }
    match @http.http_read_coding(encoding) {
      Some(Identity) => return Ok(None)
      Some(Gzip) => ()
      None => return Err(invalid_body())
    }
    guard gzip is Some(decode) else { return Err(invalid_body()) }
    let maximum = bounds.page.max_bytes
    // The raw charge remains in RowRun while the decoder holds its bounded
    // output workspace and constructs the returned body.
    let scratch = @execution.execution_capacity(0L, 2L * maximum.to_int64()).unwrap()
    let required = match provider_capacity {
      Some(original) => @execution.add_execution_capacity(original, scratch)
      None => Some(scratch)
    }
    guard required is Some(required) else {
      return Err(Row(Physical(InvalidLimits)))
    }
    match fund(required, retained_keys, retained_cursors) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
    match decode(response.body, maximum) {
      Ok(value) if value.length() <= maximum => Ok(Some(value))
      Err(ResponseCapacity) | Ok(_) => Err(Row(Physical(TransferLimit)))
      Err(_) => Err(invalid_body())
    }
  }
  let bind = request => {
    match bind_request(request) {
      Some(request) => Ok(request)
      None => Err(InvalidRequest)
    }
  }
  let bind_followups = (followups : FixedArray[InstalledHttpSourceFollowup]) => {
    let requests : Array[@reader.ReadFollowup] = []
    for followup in followups {
      match bind(followup.request) {
        Ok(request) => requests.push({ request, key: followup.key, })
        Err(issue) => return Err(issue)
      }
    }
    Ok(FixedArray::from_array(requests))
  }
  let bind_position = (position : InstalledHttpSourcePosition) => {
    match position {
      Cursor(cursor) => Ok(@reader.Position::Cursor(cursor))
      More => Ok(@reader.Position::More)
      EmptyTail(cursor) => Ok(@reader.Position::EmptyTail(cursor))
      Done => Ok(@reader.Position::Done)
      Verify(request, after) =>
        bind(request).map(request => @reader.Position::Verify(request, after))
    }
  }
  let declaration : @reader.ReadDeclaration[
    InstalledHttpSourceRows,
    InstalledHttpSourceResponseEvidence,
    InstalledHttpSourceIssue[CodecIssue, ExchangeIssue],
    Int64?,
  ] = {
    next: position => {
      check().bind(_ => {
        let remaining = Int64::min(
          position.remaining_rows,
          remaining_observed_rows,
        )
        match driver {
          AsyncQuery(job) =>
            job.next(bind_request, remaining).map_err(query_issue)
          Pages(codec) =>
            (codec.request)(position.cursor, remaining)
            .map_err(issue => Codec(issue))
            .bind(request => {
              match request {
                Some(request) => bind(request).map(request => Some(request))
                None => Ok(None)
              }
            })
        }
      })
    },
    inspect: response => {
      match driver {
        Pages({ quota_refusal: Some(policy), .. }) => {
          let remaining = @http.observed_http_unsigned_header(
            response.headers,
            policy.remaining_header,
          )
          if response.status == 429 ||
            (
              response.status == 403 &&
              (
                remaining is Some(0L) ||
                @http.observed_http_unsigned_header(
                  response.headers,
                  policy.retry_after_header,
                )
                is Some(_)
              )
            ) {
            Err(ProviderQuotaExhausted)
          } else {
            Ok(remaining)
          }
        }
        _ => Ok(None)
      }
    },
    exhausted: remaining => remaining is Some(0L),
    keys: page => {
      match page {
        ListingRows(_) => None
        JsonRows(page) => page.row_keys
        ValueRows(page) => page.row_keys
      }
    },
    accept: (receipt, evidence, position, remaining) => {
      let observed = evidence.observation
      let body = receipt.response.body
      received_bytes += body.length().to_int64()
      largest_received_body = Int32::max(largest_received_body, body.length())
      let remaining_ms = if observed.observed_at_ms >= 0L &&
        observed.authorised_until_ms > observed.observed_at_ms {
        observed.authorised_until_ms - observed.observed_at_ms
      } else {
        0L
      }
      if driver is Pages(_) && observed.retry_after is Some(header) {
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
      guard (
          driver is AsyncQuery(_) &&
          receipt.response.accepted &&
          receipt.response.status == 202
        ) ||
        @http.accepted_credential_http_status(
          receipt.response.accepted,
          () => receipt.response.status.to_double(),
          false,
        ) else {
        if driver is AsyncQuery(job) && job.unresolved() && !job.refuse(receipt) {
          return Err(AsyncQueryUnknown)
        }
        return Err(HttpStatus(receipt.response.status))
      }
      let decoded_body = match decode_body(receipt.response) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      let mut workspace_base : @execution.ExecutionCapacity? = None
      let mut funding_issue = None
      let reply : InstalledHttpSourceAcceptedReply = {
        receipt,
        decoded_body,
        // A second decoder may need the output of the first to price its
        // workspace. Grow the same live charge once, including all original
        // buffers, credentials and progress. This port expires after consume.
        fund_workspace: extra => {
          guard workspace_base is Some(base) else { return false }
          workspace_base = None
          guard @execution.add_execution_capacity(base, extra) is Some(total) else {
            return false
          }
          match fund(total, retained_keys, retained_cursors) {
            Ok(_) => {
              provider_capacity = Some(total)
              true
            }
            Err(issue) => {
              funding_issue = Some(issue)
              false
            }
          }
        },
        followup_key: position.followup_key,
        remaining_requests: remaining,
        received_bytes,
        received_responses: bounds.max_responses - remaining,
        largest_received_body,
      }
      if response_capacity is Some(quote) {
        let required = match quote(evidence.request, reply) {
          Ok(capacity) => capacity
          Err(issue) => return Err(Codec(issue))
        }
        let working = match decoded_body {
          None => Some(required)
          Some(body) =>
            @execution.add_execution_capacity(
              required,
              @execution.execution_capacity(0L, body.length().to_int64()).unwrap(),
            )
        }
        guard working is Some(working) else {
          return Err(Row(Physical(InvalidLimits)))
        }
        match fund(working, retained_keys, retained_cursors) {
          Ok(_) => ()
          Err(issue) => return Err(issue)
        }
        provider_capacity = Some(required)
        workspace_base = Some(working)
      }
      let consumed = match driver {
        AsyncQuery(job) =>
          job
          .consume(reply, position.remaining_rows)
          .map_err(issue => {
            match issue {
              OriginalUnavailable => AsyncQueryOriginalUnavailable
              ProviderConfirmedFailure => AsyncQueryProviderFailed
              CompletedCodecRefusal(issue) => Codec(issue)
              State => AsyncQueryUnknown
              _ if job.unresolved() => AsyncQueryUnknown
              CodecRefused(issue) => Codec(issue)
              AttemptsExhausted => RequestLimit
            }
          })
        Pages(codec) =>
          (codec.consume)(evidence.request, reply, position.remaining_rows).map_err(issue => {
              Codec(issue)
            },
          )
      }
      workspace_base = None
      if funding_issue is Some(issue) {
        return Err(issue)
      }
      consumed.bind(consumed => {
        let projected = consumed.projection
        if file_listing is Some(_) {
          guard projected is FileListing(page) else {
            return Err(ForeignResponse)
          }
          match retain_progress(None, page.next_token) {
            Ok(_) => ()
            Err(issue) => return Err(issue)
          }
          let wire = @reader.file_listing_page_wire(page, position.cursor)
          guard wire.length() <= bounds.page.max_bytes else {
            return Err(Row(Source(InvalidPage)))
          }
          let next = match page.next_token {
            Some(cursor) => @reader.Position::Cursor(cursor)
            None => @reader.Position::Done
          }
          // The original listing owns both examined and selected row counts.
          return Ok(@reader.Rows(ListingRows(wire), 0, next, receipt.use_cid))
        }
        let has_keys = match projected {
          Rows(page) => page.row_keys is Some(_)
          TypedRows(page) => page.row_keys is Some(_)
          _ => keys_required
        }
        guard has_keys == keys_required else { return Err(ForeignResponse) }
        let count = consumed.observed_rows.to_int64()
        guard count >= 0L &&
          count <= remaining_observed_rows &&
          (!position.empty_tail || count == 0L) else {
          return Err(RowLimit)
        }
        remaining_observed_rows -= count
        let (keys, next) = match projected {
          TypedRows(page) =>
            (page.row_keys, http_source_position_cursor(page.position))
          Rows(page) =>
            (page.row_keys, http_source_position_cursor(page.position))
          Followups(_, next) => (None, http_source_position_cursor(next))
          _ => (None, None)
        }
        match retain_progress(keys, next) {
          Ok(_) => ()
          Err(issue) => return Err(issue)
        }
        match projected {
          FileListing(_) => Err(ForeignResponse)
          Observation => Ok(@reader.Observation)
          ContinuePage => Ok(@reader.ContinuePage)
          Verified => Ok(@reader.Verified)
          ObservationAfter(0L) => Ok(@reader.Observation)
          ObservationAfter(delay) if delay > 0L && delay < remaining_ms =>
            Ok(@reader.RetryAfter(delay))
          ObservationAfter(_) => Err(SourceNotCurrent)
          Followups(followups, after) =>
            bind_followups(followups).bind(requests => {
              bind_position(after).map(after => {
                @reader.Followups({ requests, after, })
              })
            })
          ContinueFollowup(request) =>
            bind(request).map(request => @reader.ContinueFollowup(request))
          TypedRows(page) =>
            bind_position(page.position).map(position => {
              @reader.Rows(
                ValueRows(page),
                page.rows.length(),
                position,
                receipt.use_cid,
              )
            })
          Rows(page) =>
            bind_position(page.position).map(position => {
              @reader.Rows(
                JsonRows(page),
                page.row_count,
                position,
                receipt.use_cid,
              )
            })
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
      position,
      attempt,
    ) -> Result[
      (@http.Receipt, InstalledHttpSourceResponseEvidence),
      InstalledHttpSourceIssue[CodecIssue, ExchangeIssue],
    ] noraise {
      if file_listing is None {
        match
          @row_source_host.ensure_row_run_response_transfer_capacity(
            borrow,
            request.max_response_bytes.to_int64(),
          ) {
          Ok(_) => ()
          Err(issue) => return Err(Row(issue))
        }
      }
      if driver is AsyncQuery(job) && !job.prepare_attempt(request) {
        return Err(AsyncQueryOriginalUnavailable)
      }
      let listing_issue = Ref(None)
      exchange(
        request,
        attempt,
        () => {
          current() &&
          @row_source_host.begin_row_run_response_attempt(borrow) is Ok(_) &&
          (match driver {
            Pages(_) => true
            AsyncQuery(job) => job.enter()
          }) &&
          (match file_listing {
            None => true
            Some(_) =>
              match
                @row_source_host.begin_row_run_listing_request(
                  run,
                  position.cursor,
                  elapsed(),
                ) {
                Ok(_) => true
                Err(issue) => {
                  listing_issue.val = Some(issue)
                  false
                }
              }
          })
        },
        body => {
          match file_listing {
            Some(_) => @row_source_host.charge_row_run_page(run, body)
            None => @row_source_host.charge_row_run_response_body(run, body)
          }
        },
      )
      .map(evidence => {
        let (observation, charge) = evidence
        let request = {
          operation: request.operation,
          path: request.path,
          body: request.body,
        }
        (observation.response, { request, observation, charge, })
      })
      .map_err(issue => {
        if listing_issue.val is Some(refusal) {
          Row(refusal)
        } else {
          match driver {
            AsyncQuery(job) if job.unresolved() => AsyncQueryUnknown
            _ => Exchange(issue)
          }
        }
      })
    },
    {
      current: check,
      consume: (projected, evidence, _) => {
        let (accepted, expected) = match projected {
          ListingRows(wire) =>
            return receive_installed_http_listing(
              run,
              evidence.charge,
              wire,
              elapsed,
              current,
              yield_turn,
            )
          JsonRows(page) =>
            (
              @row_source_host.accept_charged_row_run_page(
                run,
                evidence.charge,
                @utf8.encode(page.rows_wire),
              ),
              page.row_count,
            )
          ValueRows(page) if ordered is Some(state) =>
            return @row_source_host.consume_row_run_observation_charge(
                run,
                evidence.charge,
              )
              .map_err(issue => InstalledHttpSourceIssue::Row(issue))
              .bind(_ => {
                guard current() else { return Err(SourceNotCurrent) }
                state.accept(run, page)
              })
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
              Some(delay) =>
                wait(delay).map_err(issue => {
                  if driver is AsyncQuery(job) && job.unresolved() {
                    AsyncQueryUnknown
                  } else {
                    Exchange(issue)
                  }
                })
              None => Ok(())
            }
        }
      },
    },
    max_pages=if file_listing is Some(_) {
      None
    } else {
      Some(bounds.max_pages)
    },
    retain_accepted=false,
  )
  match outcome {
    Ok(_) if ordered is Some(state) => {
      guard current() else { return Err(SourceNotCurrent) }
      state.finish(run, received_bytes)
    }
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
    Err({ issue: Allowance(RequestLimit), .. }) =>
      if driver is AsyncQuery(job) && job.unresolved() {
        Err(AsyncQueryUnknown)
      } else {
        Err(RequestLimit)
      }
    Err({ issue: RateLimited(_), .. }) => Err(ProviderQuotaExhausted)
  }
}

///|
async fn[CodecIssue, ExchangeIssue] receive_installed_http_listing(
  run : @row_source_host.RowRun,
  charge : @row_source_host.RowPageCharge,
  wire : Bytes,
  elapsed : () -> Int64,
  current : () -> Bool,
  yield_turn : async () -> Bool noraise,
) -> Result[Unit, InstalledHttpSourceIssue[CodecIssue, ExchangeIssue]] noraise {
  match
    @row_source_host.begin_charged_row_run_listing_page(
      run,
      charge,
      wire,
      elapsed(),
    ) {
    Ok(_) => ()
    Err(issue) => return Err(Row(issue))
  }
  while current() {
    match @row_source_host.advance_row_run_listing_page(run, 64, elapsed()) {
      Ok(ListingPageComplete(_)) => return Ok(())
      Ok(ListingPageContinue(_)) => if !yield_turn() { break }
      Err(issue) => return Err(Row(issue))
    }
  }
  Err(SourceNotCurrent)
}

///|
fn http_source_position_cursor(
  position : InstalledHttpSourcePosition,
) -> String? {
  match position {
    Cursor(cursor) | EmptyTail(cursor) => Some(cursor)
    Verify(_, NextAfterVerification(next)) => next
    _ => None
  }
}

///|
// The shared reader's duplicate sets retain keys and cursors from accepted
// pages. Meter each set before giving it a new string.
priv struct InstalledHttpSourceTextInventory {
  count : Int64
  units : Int64
}

///|
let empty_http_source_text_inventory : InstalledHttpSourceTextInventory = {
  count: 0L,
  units: 0L,
}

///|
fn InstalledHttpSourceTextInventory::append(
  self : Self,
  value : String,
) -> Self {
  { count: self.count + 1L, units: self.units + value.length().to_int64(), }
}

///|
fn InstalledHttpSourceTextInventory::add_capacity(
  self : Self,
  provider : @execution.ExecutionCapacity,
) -> @execution.ExecutionCapacity? {
  if self.count == 0L {
    return Some(provider)
  }
  guard @shape.map_construction_extent(1L, self.count) is Some(set) &&
    @execution.preparation_representation_cost({
      record_headers: set.record_headers + self.count,
      reference_slots: set.reference_slots,
      scalar_words: set.scalar_words,
      owned_utf16_units: self.units,
      owned_wire_bytes: 0L,
    })
    is Some(bytes) &&
    @execution.execution_capacity(bytes, bytes) is Some(capacity) else {
    return None
  }
  @execution.add_execution_capacity(provider, capacity)
}
