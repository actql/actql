// The common runtime's provider-neutral installed row source: what the
// standard Host calls for a connector that publishes a row declaration and
// pushes JSON pages. No provider type, name or package appears here.

///|
pub(all) enum RowHostIssue {
  InvalidSpecification
  Declaration(RowDeclarationIssue)
  ForeignDeclaration
  Source(RowSourceIssue)
  InvalidContracts
  Registration
  Candidate
  Selection
  Evidence(RowEvidenceIssue)
  Attempt(RowAttemptIssue)
  Consumer(@query.CapturedSourceIssue)
  SourceEvidence(RowSourceEvidenceIssue)
  Physical(@resources.LedgerIssue)
  PhysicalCapacity(@resources.PublicationByteRefusal)
  ResidualCapacity(@resources.PublicationByteRefusal)
  Residual(@connector.FixedComputeIssue)
  ResidualWork(@local.ManagedProviderWorkIssue)
  InputValidationWork(@bounded.Issue)
  InputKeys(@execution.InputKeyIssue)
  InputScores(@execution.InputScoreIssue)
  InvalidState
}

///|
/// The optional balance observation refines a physical refusal. Keep the
/// original issue (including the amounts) for callers that report it.
pub fn RowHostIssue::is_memory_limit(self : Self) -> Bool {
  match self {
    Physical(issue) | PhysicalCapacity({ dimension: issue, .. }) =>
      issue is RetentionLimit || issue is ExecutionLimit
    _ => false
  }
}

///|
fn spec_text(value : Json, key : String) -> String? {
  match value {
    Object(entries) =>
      match entries.get(key) {
        Some(String(text)) => Some(text)
        _ => None
      }
    _ => None
  }
}

///|
/// Parse a connector's view specification:
/// `{"views":[{"resource","resource_kind","fields":[{"name","type","nullable"}]}]}`.
fn parse_row_views(text : String) -> Array[RowViewSpec]? {
  let parsed = @json.parse(text) catch { _ => return None }
  guard parsed is Object(root) &&
    root.length() == 1 &&
    root.get("views") is Some(Array(views)) else {
    return None
  }
  let specs = []
  for view in views {
    guard view is Object(entries) &&
      entries.length() == 3 &&
      spec_text(view, "resource") is Some(resource) &&
      spec_text(view, "resource_kind") is Some(resource_kind) &&
      entries.get("fields") is Some(Array(fields)) else {
      return None
    }
    let declared = []
    for field in fields {
      guard field is Object(members) &&
        members.length() == 3 &&
        spec_text(field, "name") is Some(name) &&
        spec_text(field, "type") is Some(value_type) &&
        members.get("nullable") is Some(nullable) else {
        return None
      }
      let flag = match nullable {
        True => true
        False => false
        _ => return None
      }
      declared.push({ name, value_type, nullable: flag, })
    }
    specs.push({ resource, resource_kind, fields: declared, })
  }
  Some(specs)
}

///|
pub let declaration_limits : RowDeclarationLimits = {
  max_bytes: 4000000,
  max_nodes: 400000,
  max_depth: 64,
  max_views: 64,
  max_fields: 200,
}

///|
/// Generate the declaration of an installed connector's views. With an
/// expected Catalog CID (a restore of a published generation), the runtime's
/// own generation must reproduce it exactly.
pub fn restore_row_declaration(
  connector_id : String,
  connector_registration : String,
  connector_version : String,
  views_json : String,
  expected_catalog_cid : String?,
) -> Result[RowDeclaration, RowHostIssue] {
  guard parse_row_views(views_json) is Some(views) else {
    return Err(InvalidSpecification)
  }
  let declaration = match
    generate_row_declaration(
      connector_id,
      connector_registration,
      connector_version,
      views,
      // The installed caller funds this complete original specification before
      // entering restore. Its admitted input determines the inventory; an
      // independent default view count is not another Resource allowance.
      { ..declaration_limits, max_views: views.length(), },
    ) {
    Ok(value) => value
    Err(issue) => return Err(Declaration(issue))
  }
  if expected_catalog_cid is Some(expected) &&
    expected != declaration.catalog_cid {
    return Err(ForeignDeclaration)
  }
  Ok(declaration)
}

///|
pub fn row_declaration_catalog_cid(declaration : RowDeclaration) -> String {
  declaration.catalog_cid
}

///|
/// The declared Resource and fields a checked requirement reads, or an
/// undeclared-source refusal.
pub fn row_source_target(
  declaration : RowDeclaration,
  requirement : @planning.QueryRequirement,
) -> Result[(String, Array[String]), RowHostIssue] {
  let source_ref = @planning.query_requirement_source(requirement).0
  match row_declaration_view(declaration, source_ref) {
    Some(view) => Ok((view.resource, view.fields.copy()))
    None => Err(Source(UndeclaredSource))
  }
}

///|
priv struct RowHostConfiguration {
  contracts : @planning.QueryEvidenceContracts
  requirement : @planning.QueryRequirement
  choice : @planning.AcquisitionChoice[@planning.QueryRequirement]
  candidate : @planning.PreparedAcquisition[
    @planning.QueryRequirement,
    RowSourcePreparation,
  ]
  limits : RowCompletionLimits
  listing_rows : RowListingRows?
  file_query_page : RowPageLimits?
  measurement_workspace : Int64
  record_fields_retained : Int64
  capture_columns : Int32
}

///|
/// One selected row acquisition for a checked source. Physical transport
/// starts only with `start_row_acquisition`.
struct RowAcquisition {
  preparation : RowSourcePreparation
  configuration : RowHostConfiguration
  context : RowSourceEvidenceContext
}

///|
fn admit_contract(body : String) -> @identity.CanonicalValue? {
  Some(
    @identity.from_json(
      @json.parse(body),
      row_contract_nodes,
      row_contract_depth,
      row_contract_input_utf16,
    ),
  ) catch {
    _ => None
  }
}

///|
/// Admit the same protocol bodies once under the installing Source's original
/// constructor reservation. This immutable DATA is neither an acquisition nor
/// a read grant; the Source material retains its actual backing across Requests.
pub fn admit_row_acquisition_contracts(
  query_contract_body : String,
  evidence_contract_body : String,
) -> Result[@planning.QueryEvidenceContracts, RowHostIssue] {
  guard admit_contract(query_contract_body) is Some(query_contract) &&
    admit_contract(evidence_contract_body) is Some(evidence_contract) &&
    @planning.admit_query_evidence_contracts(
      query_contract, evidence_contract, row_contract_emit_limits,
    )
    is Ok(contracts) else {
    return Err(InvalidContracts)
  }
  Ok(contracts)
}

///|
pub fn prepare_row_acquisition(
  declaration : RowDeclaration,
  requirement : @planning.QueryRequirement,
  query_contract_body : String,
  evidence_contract_body : String,
  read_limits~ : RowInputLimits?,
  listing_policy~ : @capacity.Policy? = None,
  file_query_page~ : RowPageLimits? = None,
) -> Result[RowAcquisition, RowHostIssue] {
  let preparation = match prepare_row_source(requirement, declaration) {
    Ok(value) => value
    Err(issue) => return Err(Source(issue))
  }
  prepare_declared_row_acquisition(
    preparation,
    declaration.connector_registration,
    query_contract_body,
    evidence_contract_body,
    listing_policy~,
    read_limits~,
    file_query_page~,
  )
}

///|
/// The common selection/custody owner for either a generated neutral view or
/// an existing provider declaration already bound to the checked requirement.
pub fn prepare_declared_row_acquisition(
  preparation : RowSourcePreparation,
  connector_registration : String,
  query_contract_body : String,
  evidence_contract_body : String,
  read_limits~ : RowInputLimits?,
  listing_policy~ : @capacity.Policy? = None,
  file_query_page~ : RowPageLimits? = None,
) -> Result[RowAcquisition, RowHostIssue] {
  let listing_rows = match
    resolve_row_listing_rows(preparation, listing_policy) {
    Ok(value) => value
    Err(issue) => return Err(Source(issue))
  }
  let contracts = match
    admit_row_acquisition_contracts(query_contract_body, evidence_contract_body) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  prepare_row_acquisition_owned(
    preparation,
    connector_registration,
    contracts,
    listing_rows,
    read_limits~,
    file_query_page~,
  )
}

///|
/// Consume the retained admitted protocol original. Selection, listing policy,
/// candidate, Source evidence and later physical/current checks are unchanged.
pub fn prepare_declared_row_acquisition_with_contracts(
  preparation : RowSourcePreparation,
  connector_registration : String,
  contracts : @planning.QueryEvidenceContracts,
  read_limits~ : RowInputLimits?,
  listing_policy~ : @capacity.Policy? = None,
  file_query_page~ : RowPageLimits? = None,
) -> Result[RowAcquisition, RowHostIssue] {
  let listing_rows = match
    resolve_row_listing_rows(preparation, listing_policy) {
    Ok(value) => value
    Err(issue) => return Err(Source(issue))
  }
  prepare_row_acquisition_owned(
    preparation,
    connector_registration,
    contracts,
    listing_rows,
    read_limits~,
    file_query_page~,
  )
}

///|
fn prepare_row_acquisition_owned(
  preparation : RowSourcePreparation,
  connector_registration : String,
  contracts : @planning.QueryEvidenceContracts,
  listing_rows : RowListingRows?,
  read_limits~ : RowInputLimits?,
  file_query_page~ : RowPageLimits? = None,
) -> Result[RowAcquisition, RowHostIssue] {
  let requirement = preparation.requirement
  guard @connector.prepare_capability_registry(
      [
        {
          name: connector_registration,
          acquisition: true,
          fixed_compute: false,
          effect: false,
        },
      ],
      1,
      64,
    )
    is Ok(registry) &&
    @connector.capability_registration_at(registry, 0) is Some(registration) else {
    return Err(Registration)
  }
  guard @planning.bind_acquisition_candidate(
      registration,
      requirement,
      preparation,
      @cost.Unknown,
      { transfer_bytes: None, retained_bytes: None, money_units: None, },
    )
    is Ok(candidate) else {
    return Err(Candidate)
  }
  guard @planning.choose_acquisition_candidate(
      registry,
      requirement,
      [@planning.prepared_acquisition_candidate(candidate)],
      Some([0]),
      100,
    )
    is Ok(@planning.Proposed(choice)) else {
    return Err(Selection)
  }
  let context = match prepare_row_source_evidence_context(requirement) {
    Ok(value) => value
    Err(issue) => return Err(SourceEvidence(issue))
  }
  guard row_capture_measurement_geometry(preparation)
    is Some(
      (
        measurement_columns,
        measurement_workspace,
        record_fields_retained,
        capture_columns,
      ),
    ) else {
    return Err(Physical(InvalidLimits))
  }
  let query_rows = @planning.query_requirement_guards(requirement).max_rows
  let residual_rows = match (file_query_page, listing_rows) {
    (Some(page), None) => {
      guard page.max_rows == query_rows &&
        page.max_bytes > 0 &&
        page.max_nodes > 0 &&
        page.max_nodes <= page.max_bytes &&
        page.max_depth <= query_row_page_max_depth else {
        return Err(Source(InvalidPage))
      }
      query_rows.to_int64()
    }
    (Some(_), Some(_)) => return Err(Source(InvalidPage))
    (None, Some(rows)) =>
      Int64::min(query_rows.to_int64(), listing_rows_maximum(rows))
    (None, None) => query_rows.to_int64()
  }
  if residual_rows < 0L || residual_rows > 2147483647L {
    return Err(Physical(InvalidLimits))
  }
  let (received, retained) = query_row_wire_bounds(
    residual_rows.to_int(),
    @planning.query_requirement_guards(requirement).max_value_bytes,
  )
  let values : @execution.ValueLimits = {
    max_nodes: received,
    max_text_bytes: received,
    max_depth: 100,
    max_work: @execution.materialized_work_limit(
      read_limits.map(original => original.retention.max_work),
    ),
  }
  if values.max_work < 0 {
    return Err(Physical(InvalidLimits))
  }
  let (execution, guards) = @query.query_residual_limits(
    values,
    rows=residual_rows.to_int(),
    frames=100,
    received_bytes=received,
    guard_depth=values.max_depth,
  )
  Ok({
    preparation,
    configuration: {
      contracts,
      requirement,
      choice,
      candidate,
      listing_rows,
      file_query_page,
      measurement_workspace,
      record_fields_retained,
      capture_columns,
      limits: {
        execution,
        guards,
        retention: {
          received_wire_bytes: received,
          retained_wire_bytes: retained,
          measurement: {
            max_columns: measurement_columns,
            max_order_work: 100000,
            max_bytes: retained,
            max_nodes: retained,
            max_depth: 100,
          },
        },
        records: {
          max_work: 1000000,
          max_fields: preparation.columns.length(),
          max_parameters: 100,
          max_bytes: 1000000,
          max_nodes: 100000,
          max_depth: 100,
        },
        capture: { max_bytes: 1000000, max_nodes: 100000, max_depth: 100, },
      },
    },
    context,
  })
}

///|
/// The declared Resource and the checked input's columns, in order: what the
/// Site driver must put in every row of every page.
pub fn row_acquisition_columns(value : RowAcquisition) -> Array[String] {
  value.preparation.columns.copy()
}

///|
/// The installed file provider grows its original reservation from the
/// observed document extent. Other query providers retain fixed page credit.
pub fn row_acquisition_measures_file_query(value : RowAcquisition) -> Bool {
  value.configuration.file_query_page is Some(_)
}

///|
/// The original checked document geometry, if the acquisition has one.
pub fn row_acquisition_file_page(value : RowAcquisition) -> RowPageLimits? {
  value.configuration.file_query_page
}

///|
/// The selected residual row limit used by this same acquisition's execution.
pub fn row_acquisition_max_rows(value : RowAcquisition) -> Int32 {
  value.configuration.limits.execution.rows.max_rows
}

///|
/// The selected Source's actual parameter-bound Request. It is not a separate
/// selector interpretation, new authority or proof of acquisition completion.
pub fn row_acquisition_request_wire(
  value : RowAcquisition,
) -> Result[String, RowHostIssue] {
  let limits = value.configuration.limits.records
  @sourcequery.parameterized_request_wire(
    value.preparation.request,
    limits.max_bytes,
    limits.max_nodes,
    limits.max_depth,
  ).map_err(issue => Source(RequestEncoding(issue)))
}

///|
/// Each guarded record fits the original per-row byte limit. Include array
/// framing even for the empty scan. Each canonical node consumes at least
/// one byte. These are rejection bounds, never a request for that much RAM.
fn query_row_wire_bounds(rows : Int32, record_bytes : Int32) -> (Int32, Int32) {
  let one = 2L + rows.to_int64() * (record_bytes.to_int64() + 1L)
  let scan = Int64::min(one, 2147483647L)
  (scan.to_int(), @query.query_residual_wire_bound(scan.to_int()))
}

///|
/// Start with the existing original-input wire credit for each of the
/// scan and residual. Only measured excess grows the owning reservation.
fn row_initial_wire_credit(limits : @planning.QueryRetentionLimits) -> Int64 {
  Int64::min(
    limits.retained_wire_bytes.to_int64(),
    original_capture_wire_limits().max_bytes.to_int64() * 2L,
  )
}

///|
pub fn row_acquisition_retained_capacity(value : RowAcquisition) -> Int64 {
  let (original, _) = row_original_input_capacity()
  row_initial_wire_credit(value.configuration.limits.retention) +
  value.configuration.record_fields_retained +
  original
}

///|
/// The selected capture's bounded parse, residual and evidence allowance.
pub fn row_acquisition_execution_capacity(value : RowAcquisition) -> Int64 {
  let limits = value.configuration.limits
  let (_, original) = row_original_input_capacity()
  let credit = row_initial_wire_credit(limits.retention)
  Int64::min(credit, limits.retention.received_wire_bytes.to_int64()) +
  credit +
  // The parameter-bound driver Request stays live through transport and may
  // overlap the completion/evidence record writer. Reserve both before I/O.
  limits.records.max_bytes.to_int64() * 2L +
  limits.capture.max_bytes.to_int64() +
  value.configuration.measurement_workspace +
  (if value.configuration.listing_rows is Some(rows) {
    // The immutable witness/limit records, parsed claims and admission writer
    // can overlap. Reserve their bounded representations before transport.
    @environment.file_listing_rows_record_capacity(
      listing_rows_resolution(rows),
    )
  } else {
    0L
  }) +
  original
}

///|
pub fn row_acquisition_requirement(
  value : RowAcquisition,
) -> @planning.QueryRequirement {
  value.preparation.requirement
}

///|
/// The selected Catalog declaration, not a driver-supplied listing flag.
pub fn row_acquisition_is_listing(value : RowAcquisition) -> Bool {
  value.preparation.file_listing is Some(_)
}

///|
/// Includes the typed empty exact-path selection before any Site request.
pub fn row_run_listing_complete(run : RowRun) -> Bool {
  !run.closed &&
  run.attempt.state is Reading(read) &&
  read.listing is Some(progress) &&
  progress.complete
}

///|
struct RowRun {
  configuration : RowRunConfiguration
  issuer : RowRunIssuer
  attempt : RowAttempt
  mut closed : Bool
  mut physical : RowPhysical?
  mut page_charge : RowPageCharge?
  mut measured_json : (Int64, Int64, Int32)?
  mut response_borrowed : Bool
  input_progress : RowInputProgress?
  mut residual : RowCaptureResidual?
}

///|
priv enum RowRunConfiguration {
  DirectConfiguration(RowHostConfiguration)
  InputConfiguration(RowInputAcquisition)
  KeyedConfiguration(RowKeyedAcquisition)
  // Same Row owner and payload shape; only this checked receiver installs
  // original Scope liveness that must be detached after actual physical close.
  OriginalKeyedConfiguration(RowKeyedAcquisition)
}

///|
priv enum RowRunIssuer {
  DirectIssuer(RowIssuer)
  InputIssuer(RowInputIssuer)
  KeyedIssuer(RowKeyedIssuer)
}

///|
/// One page charged before provider decoding, owned by its exact live attempt.
/// Admission consumes this ticket once; it carries no parallel resource owner.
struct RowPageCharge {
  owner : RowAttempt
  mut received_bytes : Int64
  mut consumed : Bool
}

///|
// The capture keeps its reservation when the DAG takes the holding, but can
// only observe that holding through the original live task.
priv enum RowAllocationOwner {
  Unallocated
  RowOwned(@resources.Holding)
  CapturedTaskOwned(@strategy.CapturedDAG, Int32)
}

///|
fn RowAllocationOwner::same_original(self : Self, current : Self) -> Bool {
  match (self, current) {
    (Unallocated, Unallocated) => true
    (RowOwned(original), RowOwned(actual)) =>
      physical_equal(original, actual)
    (CapturedTaskOwned(original, task), CapturedTaskOwned(actual, actual_task)) =>
      physical_equal(original, actual) && task == actual_task
    _ => false
  }
}

///|
priv struct RowPhysical {
  ledger : @resources.Ledger
  reservation : @resources.Reservation
  mut execution_scratch : Int64
  // Supplementary provider backing stays in this original reservation through
  // capture and the reader's real cleanup, never in a separately issued loan.
  mut provider_capacity : @execution.ExecutionCapacity?
  mut allocation : RowAllocationOwner
  // Keep keyed transport cleanup authority after invalidating issuer access.
  mut cleanup_confirmed : (() -> Bool)?
  mut retained_companion : RowInputCompanion?
}

///|
/// Register the issuer and reserve the selected attempt. `verify` confirms
/// that the exact attempt's physical transport has settled.
pub fn start_row_acquisition(
  value : RowAcquisition,
  nonce : String,
  verify : (RowAttempt) -> Bool,
) -> Result[RowRun, RowHostIssue] {
  let configuration = value.configuration
  let issuer : RowIssuer = match
    @planning.register_query_evidence_issuer(
      configuration.contracts,
      configuration.requirement,
      nonce,
      128,
      "row-source-issuer",
      verify,
    ) {
    Ok(registration) => { registration, }
    Err(issue) => return Err(Evidence(custody_issue(issue)))
  }
  let (preparation, token) = match
    @planning.reserve_selected_query_evidence_attempt(
      issuer.registration,
      configuration.choice,
      configuration.candidate,
      preparation => preparation.requirement,
    ) {
    Ok(value) => value
    Err(issue) => {
      @planning.close_query_evidence_registration(issuer.registration)
      return Err(Evidence(custody_issue(issue)))
    }
  }
  Ok({
    configuration: DirectConfiguration(configuration),
    issuer: DirectIssuer(issuer),
    attempt: {
      preparation: DirectPreparation(preparation),
      authority: DirectAuthority({ issuer, token, }),
      state: Pending,
    },
    closed: false,
    physical: None,
    page_charge: None,
    measured_json: None,
    response_borrowed: false,
    input_progress: configuration.file_query_page.map(_ => {
      new_row_input_progress()
    }),
    residual: None,
  })
}

///|
/// Reserve the checked row capture before the Site starts its read. The
/// physical page bound is charged separately from the canonical row budget.
pub fn start_accounted_row_acquisition(
  value : RowAcquisition,
  nonce : String,
  verify : (RowAttempt) -> Bool,
  ledger : @resources.Ledger,
  transfer_bytes : Int64,
  execution_scratch : Int64,
) -> Result[RowRun, RowHostIssue] {
  // Preserve the ordinary resolved listing profile and its existing allowance.
  // The additional report profile is selected only by the dedicated accounted
  // entry. An ordinary caller cannot infer that envelope or adopt its payload.
  if value.configuration.listing_rows is Some(ReportListingRows(_, _)) {
    return Err(Physical(InvalidLimits))
  }
  if transfer_bytes < 0L ||
    execution_scratch < 0L ||
    execution_scratch >
    9223372036854775807L - row_acquisition_execution_capacity(value) {
    return Err(Physical(InvalidLimits))
  }
  let run = match start_row_acquisition(value, nonce, verify) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  attach_row_reservation(
    run,
    ledger,
    transfer_bytes,
    row_acquisition_retained_capacity(value),
    row_acquisition_execution_capacity(value),
    execution_scratch,
  )
}

///|
/// Both checked acquisition profiles attach to this same reservation and
/// cleanup owner. No profile has a second transfer/retention ledger.
fn attach_row_reservation(
  run : RowRun,
  ledger : @resources.Ledger,
  transfer_bytes : Int64,
  retained_bytes : Int64,
  execution_bytes : Int64,
  execution_scratch : Int64,
) -> Result[RowRun, RowHostIssue] {
  if transfer_bytes < 0L ||
    retained_bytes < 0L ||
    execution_bytes < 0L ||
    execution_scratch < 0L ||
    execution_scratch > 9223372036854775807L - execution_bytes {
    close_row_run(run)
    return Err(Physical(InvalidLimits))
  }
  let reservation = match
    @resources.reserve_attempt(
      ledger,
      transfer_bytes,
      retained_bytes,
      execution_bytes + execution_scratch,
      quantities=@resources.quantity_neutral_amounts(ledger),
    ) {
    Ok(value) => value
    Err(issue) => {
      close_row_run(run)
      return Err(Physical(issue))
    }
  }
  install_row_reservation(run, ledger, reservation, execution_scratch)
  Ok(run)
}

///|
// Install only a reservation issued by the same caller's Source Ledger.
// The listing entry has already reserved before allocating its attempt.
fn install_row_reservation(
  run : RowRun,
  ledger : @resources.Ledger,
  reservation : @resources.Reservation,
  execution_scratch : Int64,
  provider_capacity~ : @execution.ExecutionCapacity? = None,
) -> Unit {
  run.physical = Some({
    ledger,
    reservation,
    execution_scratch,
    provider_capacity,
    allocation: Unallocated,
    cleanup_confirmed: None,
    retained_companion: None,
  })
}

///|
pub fn row_run_attempt(run : RowRun) -> RowAttempt {
  run.attempt
}

///|
/// Narrow an installed physical window to the direct RowRun decoder. A JSON
/// node occupies at least one byte and consumes at least one unit of work.
fn row_query_document_page_limits(
  page : RowPageLimits,
  max_rows : Int32,
  max_work : Int32,
) -> RowPageLimits {
  let max_nodes = Int32::min(page.max_bytes, max_work)
  // Every projected row is an object. Its braces and the separator before
  // every subsequent object occupy distinct bytes in the original file.
  let objects = ((page.max_bytes.to_int64() + 1L) / 3L).to_int()
  {
    ..page,
    max_nodes,
    max_rows: Int32::min(max_rows, Int32::min(max_nodes, objects)),
  }
}

///|
/// Depth of the decoded rows accepted by a direct Query, independent of
/// the provider's response envelope.
pub let query_row_page_max_depth : Int32 = 32

///|
/// Open admission for the attempt's pages.
pub fn begin_row_run(
  run : RowRun,
  max_page_bytes : Int32,
  max_page_rows : Int32,
  max_capture_rows : Int32,
  reference_issuer~ : @admitted.ReferenceIssuer? = None,
) -> Result[Unit, RowHostIssue] {
  begin_row_run_with_page_limits(
    run,
    {
      max_bytes: max_page_bytes,
      max_nodes: 400000,
      max_depth: query_row_page_max_depth,
      max_rows: max_page_rows,
    },
    max_capture_rows,
    reference_issuer~,
  )
}

///|
/// Narrow the standard page envelope for this same original RowRun. The
/// installed Host must bind these DATA limits to its actual Source original;
/// neither the limits nor this admission supplies capacity or permission.
pub fn begin_row_run_with_page_limits(
  run : RowRun,
  page_limits : RowPageLimits,
  max_capture_rows : Int32,
  reference_issuer~ : @admitted.ReferenceIssuer? = None,
) -> Result[Unit, RowHostIssue] {
  if run.closed {
    return Err(InvalidState)
  }
  if run.configuration is InputConfiguration(acquisition) {
    return begin_input_row_run(
      run, acquisition, page_limits, max_capture_rows, reference_issuer,
    )
  }
  let measured_document = run.configuration
    is DirectConfiguration(configuration) &&
    configuration.file_query_page is Some(_)
  if !measured_document &&
    run.physical is Some(physical) &&
    page_limits.max_bytes.to_int64() > physical.execution_scratch {
    return Err(Physical(InvalidCharge))
  }
  let attempt = run.attempt
  guard attempt.state is Pending &&
    attempt.preparation is DirectPreparation(preparation) &&
    run.configuration is DirectConfiguration(configuration) else {
    return Err(InvalidState)
  }
  let page_selected = match configuration.file_query_page {
    Some(page) => page == page_limits && max_capture_rows == page.max_rows
    None => page_limits.max_nodes <= 400000
  }
  if !page_selected || page_limits.max_depth > query_row_page_max_depth {
    abort_row_attempt(attempt)
    return Err(Source(InvalidPage))
  }
  match
    begin_row_source_read(
      preparation,
      page_limits,
      max_capture_rows,
      configuration.limits.execution.rows.input_values,
      reference_issuer~,
      listing_rows=configuration.listing_rows,
    ) {
    Ok(read) => {
      attempt.state = Reading(read)
      Ok(())
    }
    Err(issue) => {
      abort_row_attempt(attempt)
      Err(Source(issue))
    }
  }
}

///|
/// Account for the actual received provider body before decoding it. A pending
/// ticket must be admitted before another body is charged or the read finishes.
/// Ordinary runs enforce the same page bound without a physical reservation.
pub fn charge_row_run_page(
  run : RowRun,
  body : Bytes,
) -> Result[RowPageCharge, RowHostIssue] {
  guard !run.closed && run.attempt.state is Reading(read) else {
    return Err(InvalidState)
  }
  if !row_provider_cleanup_bound(run) {
    return Err(Evidence(UnverifiedTransport))
  }
  if run.page_charge is Some(_) {
    abort_row_run(run)
    return Err(Physical(InvalidCharge))
  }
  if run.physical is Some(physical) {
    match
      @resources.charge_transfer(
        physical.ledger,
        physical.reservation,
        body.length().to_int64(),
        grow=row_run_measures_document_transfer(run),
      ) {
      Ok(_) => ()
      Err(issue) => {
        abort_row_run(run)
        return Err(Physical(issue))
      }
    }
  }
  if body.length() > read.page_limits.max_bytes {
    abort_row_run(run)
    return Err(Source(InvalidPage))
  }
  let charge = {
    owner: run.attempt,
    received_bytes: body.length().to_int64(),
    consumed: false,
  }
  run.page_charge = Some(charge)
  Ok(charge)
}

///|
fn row_run_projected_document(run : RowRun) -> Bool {
  run.configuration is InputConfiguration(acquisition) &&
  acquisition.preparation.projected_document
}

///|
fn row_run_measures_document_transfer(run : RowRun) -> Bool {
  row_run_projected_document(run) ||
  (
    run.configuration is DirectConfiguration(configuration) &&
    configuration.file_query_page is Some(_)
  )
}

///|
fn consume_row_page_charge(
  run : RowRun,
  charge : RowPageCharge,
) -> Result[Unit, RowHostIssue] {
  guard !run.closed && run.attempt.state is Reading(read) else {
    return Err(InvalidState)
  }
  if !physical_equal(charge.owner, run.attempt) {
    abort_row_run(run)
    return Err(Physical(ForeignOwner))
  }
  guard !charge.consumed &&
    run.page_charge is Some(expected) &&
    physical_equal(expected, charge) else {
    abort_row_run(run)
    return Err(Physical(InvalidCharge))
  }
  charge.consumed = true
  run.page_charge = None
  if charge.received_bytes <= 9223372036854775807L - read.received_wire_bytes {
    read.received_wire_bytes += charge.received_bytes
  } else {
    read.received_wire_bytes = 9223372036854775807L
  }
  Ok(())
}

///|
/// Consume one original physical-response charge without inventing a data
/// page. The installer still owns the operation's authorization, request count
/// and observation semantics. No row, Source completion, permission or cleanup
/// ACK is issued here; actual transfer stays charged to this same RowRun Ledger.
pub fn consume_row_run_observation_charge(
  run : RowRun,
  charge : RowPageCharge,
) -> Result[Unit, RowHostIssue] {
  if run.physical is None {
    return Err(InvalidState)
  }
  consume_row_page_charge(run, charge)
}

///|
/// Admit one JSON page with exactly one charge of its actual received bytes.
/// A refused page aborts the attempt.
pub fn accept_row_run_page(
  run : RowRun,
  bytes : Bytes,
) -> Result[Int32, RowHostIssue] {
  let charge = match charge_row_run_page(run, bytes) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  accept_charged_row_run_page(run, charge, bytes)
}

///|
/// Admit completed projected JSON rows with this attempt's final response ticket.
/// A dependent multi-response reader must consume earlier tickets as observations
/// before the next exchange, while its original owner retains and validates the
/// complete request/response/row prefix. The ticket supplies accounting only,
/// never that correspondence, current authority or physical retirement.
/// Consume it once without charging projected output as another network body.
pub fn accept_charged_row_run_page(
  run : RowRun,
  charge : RowPageCharge,
  bytes : Bytes,
) -> Result[Int32, RowHostIssue] {
  accept_charged_record_page(run, charge, bytes.length(), (
    read,
    funded,
    transient,
  ) => {
    let parsed = if funded {
      match prepare_row_input_page(run, read, bytes, transient) {
        Ok(value) => Some(value)
        Err(issue) => return Err(issue)
      }
    } else {
      None
    }
    accept_row_source_page(read, bytes, parsed~).map_err(issue => Source(issue))
  })
}

///|
/// A single physical ticket owns admission, the transient fence and cleanup.
/// Only strings borrowed from decoded body storage retain its backing.
fn accept_charged_record_page(
  run : RowRun,
  charge : RowPageCharge,
  backing_bytes : Int32,
  consume : (RowSourceRead, Bool, Bool) -> Result[Int32, RowHostIssue],
) -> Result[Int32, RowHostIssue] {
  guard !run.closed && run.attempt.state is Reading(read) else {
    return Err(InvalidState)
  }
  match consume_row_page_charge(run, charge) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let funded = run.configuration is InputConfiguration(_) &&
    run.physical is Some(_)
  let transient = funded && row_input_page_transient(run, read)
  if transient {
    // Keep the consumed ticket as a fence while ledger callbacks can reenter.
    run.page_charge = Some(charge)
  }
  match consume(read, funded, transient) {
    Ok(count) => {
      if transient {
        match return_row_input_page_workspace(run, read, backing_bytes) {
          Ok(_) => run.page_charge = None
          Err(issue) => {
            abort_row_run(run)
            return Err(issue)
          }
        }
      }
      Ok(count)
    }
    Err(issue) => {
      abort_row_run(run)
      Err(issue)
    }
  }
}

///|
/// Record an actual listing request before dispatch. A retry is another attempt
/// on the same read and cannot reset its cumulative counters or cursor.
pub fn begin_row_run_listing_request(
  run : RowRun,
  token : String?,
  elapsed_ms : Int64,
) -> Result[Unit, RowHostIssue] {
  guard !run.closed && run.attempt.state is Reading(read) else {
    return Err(InvalidState)
  }
  match
    begin_row_listing_request(read, token, elapsed_ms)
    .map_err(issue => Source(issue))
    .bind(_ => select_row_listing_evidence_capacity(run, read)) {
    Ok(_) => Ok(())
    Err(issue) => {
      abort_row_run(run)
      Err(issue)
    }
  }
}

///|
/// Receive the listing protocol envelope, charging its actual physical body
/// once through the existing ledger before bounded decoding and row admission.
pub fn begin_row_run_listing_page(
  run : RowRun,
  body : Bytes,
  elapsed_ms : Int64,
) -> Result[Unit, RowHostIssue] {
  let charge = match charge_row_run_page(run, body) {
    Ok(charge) => charge
    Err(issue) => return Err(issue)
  }
  begin_charged_row_run_listing_page(run, charge, body, elapsed_ms)
}

///|
/// Consume this exact attempt's physical-body ticket once. The envelope is
/// the full listing envelope, never a connector's successful/selected prefix.
/// A provider decoder may translate the envelope, but physical accounting uses
/// the original received byte count owned by this ticket.
pub fn begin_charged_row_run_listing_page(
  run : RowRun,
  charge : RowPageCharge,
  body : Bytes,
  elapsed_ms : Int64,
) -> Result[Unit, RowHostIssue] {
  match consume_row_page_charge(run, charge) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  guard run.attempt.state is Reading(read) else { return Err(InvalidState) }
  let parsed = match run.configuration {
    InputConfiguration(acquisition) =>
      match prepare_row_input_listing_page(run, read, acquisition, body) {
        Ok(value) => Some(value)
        Err(issue) => {
          abort_row_run(run)
          return Err(issue)
        }
      }
    _ => None
  }
  match
    begin_row_source_listing_page(
      read,
      body,
      elapsed_ms,
      received_bytes=charge.received_bytes,
      parsed~,
    ) {
    Ok(_) => Ok(())
    Err(issue) => {
      abort_row_run(run)
      Err(Source(issue))
    }
  }
}

///|
/// Resume common selection and admission without charging the page again.
pub fn advance_row_run_listing_page(
  run : RowRun,
  quantum : Int32,
  elapsed_ms : Int64,
) -> Result[RowListingPagePoll, RowHostIssue] {
  guard !run.closed && run.attempt.state is Reading(read) else {
    return Err(InvalidState)
  }
  match advance_row_source_listing_page(read, quantum, elapsed_ms) {
    Ok(value) => Ok(value)
    Err(issue) => {
      abort_row_run(run)
      Err(Source(issue))
    }
  }
}

///|
/// The driver read every page the provider stated: close admission. The
/// attempt then awaits settlement of its physical transport.
pub fn finish_row_run(run : RowRun) -> Result[Unit, RowHostIssue] {
  guard !run.closed && run.attempt.state is Reading(read) else {
    return Err(InvalidState)
  }
  if !row_provider_cleanup_bound(run) {
    return Err(Evidence(UnverifiedTransport))
  }
  if run.page_charge is Some(_) {
    abort_row_run(run)
    return Err(Physical(InvalidCharge))
  }
  let finished = if read.keyed is Some(_) {
    complete_keyed_row_read(read)
  } else {
    finish_row_source_read(read)
  }
  match finished {
    Ok(scan) => {
      if read.listing is None &&
        read.keyed is None &&
        read.measured_json_rows == read.rows {
        run.measured_json = Some(
          (
            read.measured_json_rows,
            read.received_wire_bytes,
            read.widest_json_row_bytes,
          ),
        )
      }
      run.attempt.state = if run.configuration is InputConfiguration(_) {
        InputAwaitingCleanup(scan, read.input)
      } else {
        AwaitingCleanup(scan)
      }
      Ok(())
    }
    Err(issue) => {
      abort_row_attempt(run.attempt)
      Err(Source(issue))
    }
  }
}

///|
/// Existing normal-use state only, never a current observation, acquisition
/// grant or cleanup ACK. Retained/complete states remain usable; a stopped
/// original cannot drive another physical provider read while cleanup waits.
pub fn row_run_normal_available(run : RowRun) -> Bool {
  !run.closed &&
  !(run.attempt.state is Failed) &&
  !(run.attempt.state is InputFailed(_))
}

///|
pub fn abort_row_run(run : RowRun) -> Unit {
  cancel_row_input_progress(run)
  if run.residual is Some(residual) {
    @local.cancel_managed_provider(
      @local.guarded_relation_execution(residual.execution),
    )
    |> ignore
  }
  if run.page_charge is Some(charge) {
    charge.consumed = true
    run.page_charge = None
  }
  abort_row_attempt(run.attempt)
}

///|
pub fn close_row_run(run : RowRun) -> Unit {
  if !run.closed {
    abort_row_run(run)
    match run.issuer {
      DirectIssuer(issuer) =>
        @planning.close_query_evidence_registration(issuer.registration)
      InputIssuer(issuer) =>
        @planning.close_query_evidence_registration(issuer.registration)
      KeyedIssuer(issuer) =>
        @planning.close_query_evidence_registration(issuer.registration)
    }
    run.closed = true
  }
  if run.physical is None && run.residual is None {
    // A synchronous unaccounted run has no child left to acknowledge. This
    // Unit API still means revocation; rejected custody remains reachable.
    retire_closed_row_evidence(run.attempt) |> ignore
  }
}

///|
/// Stop the accounted source first, then release only the resources still
/// owned by this issuer. A transferred DAG allocation remains with its task.
pub fn close_accounted_row_run(run : RowRun) -> Result[Unit, RowHostIssue] {
  guard run.physical is Some(physical) else { return Err(InvalidState) }
  close_row_run(run)
  match cleanup_row_capture(run) {
    Ok(true) => ()
    Ok(false) => {
      if @resources.reservation_open(physical.reservation) {
        match
          @resources.mark_cleanup_pending(physical.ledger, physical.reservation) {
          Ok(_) => ()
          Err(issue) => return Err(Physical(issue))
        }
      }
      return Err(InvalidState)
    }
    Err(issue) => return Err(issue)
  }
  if !row_run_transport_cleanup_confirmed(run, physical) {
    if @resources.reservation_open(physical.reservation) {
      match
        @resources.mark_cleanup_pending(physical.ledger, physical.reservation) {
        Ok(_) => ()
        Err(issue) => return Err(Physical(issue))
      }
    }
    return Err(Evidence(UnverifiedTransport))
  }
  if row_run_listing_reports(run) is Some(reports) {
    // After both ACKs only the admitted local records remain. Synchronous
    // close returns all of them; advance_row_capture_cleanup stays sliced.
    let remaining = reports.rows.map(rows => rows.length()).unwrap_or(0)
    if !reclaim_row_listing_reports(reports, Int32::max(1, remaining)) {
      if @resources.reservation_open(physical.reservation) {
        match
          @resources.mark_cleanup_pending(physical.ledger, physical.reservation) {
          Ok(_) => ()
          Err(issue) => return Err(Physical(issue))
        }
      }
      return Err(InvalidState)
    }
  }
  if physical.allocation is CapturedTaskOwned(dag, task) {
    @strategy.close_captured_task_output(dag, task)
    @strategy.refresh_captured_retention(dag)
  }
  if physical.retained_companion is Some(companion) {
    if !begin_row_input_companion_cleanup(companion) ||
      !advance_row_input_companion_cleanup(run) {
      return Err(InvalidState)
    }
    match @resources.settle_capacity(physical.ledger, companion.capacity) {
      Ok(_) => physical.retained_companion = None
      Err(issue) => return Err(Physical(issue))
    }
  }
  if physical.allocation is RowOwned(holding) {
    match @resources.release_allocation(physical.ledger, holding) {
      Ok(_) => physical.allocation = Unallocated
      Err(issue) => return Err(Physical(issue))
    }
  }
  if @resources.reservation_open(physical.reservation) {
    match @resources.settle_reservation(physical.ledger, physical.reservation) {
      Ok(_) => ()
      Err(issue) => return Err(Physical(issue))
    }
  }
  if physical.provider_capacity is Some(_) {
    // The same reader confirmed retirement and this reservation really
    // settled above. Do not retain its observer/installation aliases forever
    // on an escaped closed RowRun, or re-observe it on an idempotent close.
    physical.cleanup_confirmed = None
    physical.provider_capacity = None
  }
  if run.configuration is OriginalKeyedConfiguration(acquisition) {
    // A failed close/holding/reservation settlement returns above. Only actual
    // same-Owner completion may sever the new original Scope/lookup borrow.
    // The escaped acquisition stays unavailable, never silently permissive.
    acquisition.input_available = Some(() => false)
    physical.cleanup_confirmed = None
  }
  if !retire_closed_row_evidence(run.attempt) {
    return Err(InvalidState)
  }
  Ok(())
}

///|
/// One exact completed observation and its live captured source.
struct RowSourceCapture {
  run : RowRun
  observation : RowCaptureObservation
  source : @query.CapturedInputSource
}

///|
/// Rows, received bytes (including discarded responses), and largest original
/// JSON row in bytes. Read these measurements from the same live capture
/// without reopening its source or walking its captured rows.
pub fn measured_row_source_json(
  capture : RowSourceCapture,
) -> (Int64, Int64, Int32)? {
  let run = capture.run
  if run.closed {
    None
  } else {
    run.measured_json
  }
}

///|
priv enum RowCaptureObservation {
  QueryObservation(RowObservation)
  InputObservation(RowInputObservation)
  OrderedObservation(RowInputAuthority, @planning.OrderedQueryReceipt, String)
}

///|
// Moved from the same reservation into a holding at capture. Retirement
// must leave this holding alone and return only the remaining workspace.
fn row_capture_holding_bytes(observation : RowObservation) -> Int64? {
  let (original, _) = row_original_input_capacity()
  @execution.checked_preparation_add_product(
    original,
    observation.records.retention.measured.retained_bytes.to_int64(),
    1L,
  )
}

///|
pub fn capture_row_run(run : RowRun) -> Result[RowSourceCapture, RowHostIssue] {
  if run.configuration is InputConfiguration(_) {
    return capture_input_row_run(run)
  }
  guard !run.closed &&
    run.issuer is DirectIssuer(issuer) &&
    run.configuration is DirectConfiguration(configuration) else {
    return Err(InvalidState)
  }
  let observation = match
    (match run.residual {
      Some(residual) => {
        guard row_capture_input_live(run, residual.receipt) &&
          @local.guarded_relation_completed_output(residual.execution)
          is Some(output) else {
          return Err(InvalidState)
        }
        let query = @planning.query_material_owner(
          @planning.query_requirement_material(configuration.requirement),
        )
        let scan = @query.query_receipt_rows(residual.receipt)
        if !(@execution.completed_output_matches_captured_inputs(output, [scan]) ||
          @execution.completed_acquisition_matches_captured_input(
            output,
            @query.query_generated_sequence(query),
            scan,
          )) {
          return Err(InvalidState)
        }
        complete_row_capture_output(
          issuer,
          run.attempt,
          output,
          configuration.limits,
        )
      }
      None => complete_row_capture(issuer, run.attempt, configuration.limits)
    }) {
    Ok(value) => value
    Err(issue) => return Err(Evidence(issue))
  }
  let registration = @connector.capability_registration_selection_key(
    @planning.acquisition_candidate_registration(
      @planning.acquisition_choice_candidate(configuration.choice),
    ),
  )
  let source = match
    row_captured_source(issuer, run.attempt, observation).bind(source => {
      @query.bind_captured_query_registration(source, registration)
    }) {
    Ok(value) => value
    Err(issue) => return Err(Consumer(issue))
  }
  if run.physical is Some(physical) {
    guard row_capture_holding_bytes(observation) is Some(bytes) else {
      return Err(Physical(InvalidLimits))
    }
    match
      fund_measured_query_wire(
        physical,
        configuration.limits.retention,
        retained_bytes=observation.records.retention.measured.retained_bytes,
        received_bytes=observation.records.retention.measured.received_bytes,
      ) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
    let holding = match
      @resources.retain_allocation(physical.ledger, physical.reservation, bytes) {
      Ok(value) => value
      Err(issue) => return Err(Physical(issue))
    }
    physical.allocation = RowOwned(holding)
    match
      settle_row_capture_capacity(
        configuration.listing_rows is Some(ReportListingRows(_, _)) ||
        physical.provider_capacity is Some(_),
        physical,
      ) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
  }
  Ok({ run, observation: QueryObservation(observation), source, })
}

///|
/// Transfer the exact captured input and allocation to its checked task.
pub fn retain_row_capture_task(
  capture : RowSourceCapture,
  dag : @strategy.CapturedDAG,
  task : Int32,
) -> Result[Unit, RowHostIssue] {
  transfer_row_capture_task(capture, dag, task, pending=false)
}

///|
/// Complete the checked pending acquisition with the original RowRun's
/// holding. On refusal the allocation stays with the RowRun for cleanup.
pub fn complete_row_capture_task(
  capture : RowSourceCapture,
  dag : @strategy.CapturedDAG,
  task : Int32,
) -> Result[Unit, RowHostIssue] {
  transfer_row_capture_task(capture, dag, task, pending=true)
}

///|
fn transfer_row_capture_task(
  capture : RowSourceCapture,
  dag : @strategy.CapturedDAG,
  task : Int32,
  pending~ : Bool,
) -> Result[Unit, RowHostIssue] {
  let run = capture.run
  guard !run.closed &&
    run.physical is Some(physical) &&
    physical.allocation is RowOwned(holding) &&
    physical_equal(physical.ledger, @strategy.captured_dag_ledger(dag)) else {
    return Err(Physical(ForeignOwner))
  }
  let release_confirmed = () => run.closed
  if pending {
    match
      @strategy.complete_captured_acquisition(
        dag,
        task,
        capture.source,
        holding,
        release_confirmed~,
      ) {
      Ok(_) => ()
      Err(Physical(issue)) => return Err(Physical(issue))
      Err(ForeignCapture) => return Err(Physical(ForeignOwner))
      Err(_) => return Err(InvalidState)
    }
  } else {
    if !@strategy.captured_task_source_matches(dag, task, capture.source) {
      return Err(Physical(ForeignOwner))
    }
    match
      @strategy.retain_captured_task_allocation(
        dag,
        task,
        holding,
        release_confirmed~,
      ) {
      Ok(_) => ()
      Err(issue) => return Err(Physical(issue))
    }
  }
  physical.allocation = CapturedTaskOwned(dag, task)
  Ok(())
}

///|
pub fn row_capture_source(
  capture : RowSourceCapture,
) -> Result[@query.CapturedInputSource, @query.CapturedSourceIssue] {
  if capture.run.closed || !@query.captured_source_available(capture.source) {
    return Err(Unavailable)
  }
  Ok(capture.source)
}

///|
/// Lend the snapshot reference of the completed Query receipt. The caller
/// already owns the live capture and can compare the receipt without a read.
pub fn row_capture_query_snapshot_ref(capture : RowSourceCapture) -> String? {
  guard capture.observation is QueryObservation(observation) else {
    return None
  }
  Some(row_observation_cid(observation))
}

///|
/// Borrow the original admitted scan, not the acquisition's filtered/projected
/// output. Both remain in this RowRun's custody until its normal cleanup. This
/// port cannot issue Source evidence or substitute another captured input.
pub fn row_capture_original_read(
  capture : RowSourceCapture,
) -> @execution.SuppliedRelationRead? {
  if capture.observation is InputObservation(original) {
    return if row_capture_source(capture) is Ok(_) {
      Some(original.read)
    } else {
      None
    }
  }
  guard row_capture_source(capture) is Ok(_) &&
    capture.run.residual is Some(residual) &&
    capture.run.configuration is DirectConfiguration(configuration) else {
    return None
  }
  let query = @planning.query_material_owner(
    @planning.query_requirement_material(configuration.requirement),
  )
  match
    @execution.prepare_supplied_relation_read(
      @query.query_sequence_owner(query),
      @query.query_receipt_input_index(query),
      @query.query_receipt_rows(residual.receipt),
      fn() { row_capture_source(capture) is Ok(_) },
    ) {
    Ok(read) => Some(read)
    Err(_) => None
  }
}

///|
/// Compatibility handoff for unaccounted typed rows. Accounted providers must
/// charge their actual response body before decoding and consume its ticket.
pub fn accept_row_run_values(
  run : RowRun,
  columns : Array[String],
  rows : Array[Array[@admitted.CheckedValue]],
) -> Result[Int32, RowHostIssue] {
  guard !run.closed && run.attempt.state is Reading(read) else {
    return Err(InvalidState)
  }
  if run.physical is Some(_) || run.page_charge is Some(_) {
    abort_row_run(run)
    return Err(Physical(InvalidCharge))
  }
  match accept_row_source_values(read, columns, rows) {
    Ok(count) => Ok(count)
    Err(issue) => {
      abort_row_run(run)
      Err(Source(issue))
    }
  }
}

///|
/// Admit completed typed values with this attempt's final response ticket.
/// Earlier dependent responses follow the same original-prefix observation law
/// as JSON pages; a ticket alone proves neither that prefix nor permission.
/// Ownership and single consumption are checked before retaining any value.
pub fn accept_charged_row_run_values(
  run : RowRun,
  charge : RowPageCharge,
  columns : Array[String],
  rows : Array[Array[@admitted.CheckedValue]],
) -> Result[Int32, RowHostIssue] {
  guard !run.closed && run.attempt.state is Reading(read) else {
    return Err(InvalidState)
  }
  match consume_row_page_charge(run, charge) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  // Keep the existing page/column rejection before inspecting payload values.
  let indices = match row_source_value_indices(read, columns, rows.length()) {
    Ok(value) => value
    Err(issue) => {
      abort_row_run(run)
      return Err(Source(issue))
    }
  }
  for row in rows {
    if row.length() != columns.length() {
      cancel_row_source_read(read) |> ignore
      abort_row_run(run)
      return Err(Source(InvalidPage))
    }
  }
  if run.configuration is InputConfiguration(_) && run.physical is Some(_) {
    match fund_row_input_values(run, read, rows, charge.received_bytes) {
      Ok(_) => ()
      Err(issue) => {
        abort_row_run(run)
        return Err(issue)
      }
    }
  }
  match append_row_source_values(read, columns, rows, indices) {
    Ok(count) => Ok(count)
    Err(issue) => {
      abort_row_run(run)
      Err(Source(issue))
    }
  }
}
