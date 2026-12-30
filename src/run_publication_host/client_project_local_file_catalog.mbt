///|
/// The original Local member and its same prepared Catalog specification.
pub struct ClientProjectPreparedLocalFileCatalog {
  priv project_files : ClientProjectLocalFiles
  priv resolved_root : String
  priv prepared : @row_host.PreparedLocalFileSourceDeclaration
}

///|
/// An issued Catalog with its original Local Project member.
pub struct ClientProjectLocalFileCatalog {
  priv project_files : ClientProjectLocalFiles
  priv resolved_root : String
  declaration : @row_host.RowDeclaration
  scope_cid : String
  version_cid : String
}

///|
/// The Root locator selected by the installing Host for this same Catalog.
pub fn ClientProjectLocalFileCatalog::directory(self : Self) -> String {
  self.resolved_root
}

///|
fn local_file_catalog_wrapper_capacity(
  references : Int64,
  words : Int64,
  view_slots~ : Int64? = None,
) -> Result[Int64, @row_host.RowHostIssue] {
  let wrapper : @execution.PreparationRepresentationUnits = {
    record_headers: 1L,
    reference_slots: references,
    scalar_words: words,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  }
  let extent = if view_slots is Some(count) {
    @execution.preparation_array_representation(1L, count, false).bind(array => {
      @execution.compose_preparation_representation([wrapper, array])
    })
  } else {
    Some(wrapper)
  }
  match extent.bind(@execution.preparation_representation_cost) {
    Some(bytes) => Ok(bytes)
    None => Err(@row_host.InvalidSpecification)
  }
}

///|
/// Quote the actual first phase and its original-member wrapper. The
/// resolved Root comes from the installed Host holding this same member.
pub fn ClientProjectLocalFiles::catalog_specification_capacity(
  self : Self,
  resolved_root : String,
  limits : @row_host.LocalFileSourceDeclarationLimits,
) -> Result[Int64, @row_host.RowHostIssue] {
  @row_host.local_file_source_specification_construction_capacity(
    self.connection,
    resolved_root,
    limits,
    self.csv_tables.length(),
  ).bind(base => {
    local_file_catalog_wrapper_capacity(
      3L,
      1L,
      view_slots=Some(self.csv_tables.length().to_int64()),
    ).bind(wrapper => {
      match @execution.checked_preparation_add_product(base, wrapper, 1L) {
        Some(total) => Ok(total)
        None => Err(@row_host.InvalidSpecification)
      }
    })
  })
}

///|
/// Use the paid first phase for the same member and Root. CSV views come from
/// the typed original member, not a second declaration or transport wire.
pub fn ClientProjectLocalFiles::prepare_catalog_specification(
  self : Self,
  resolved_root : String,
  limits : @row_host.LocalFileSourceDeclarationLimits,
  csv_classification~ : (String, @environment.DataClassification)? = None,
) -> Result[ClientProjectPreparedLocalFileCatalog, @row_host.RowHostIssue] {
  let selected = match csv_classification {
    None => None
    Some((resource, classification)) => {
      let mut found = None
      for index, table in self.csv_tables {
        if table.view.resource == resource {
          if found is Some(_) {
            return Err(@row_host.InvalidSpecification)
          }
          found = Some(index)
        }
      }
      guard found is Some(index) else {
        return Err(@row_host.InvalidSpecification)
      }
      Some((index, classification))
    }
  }
  @row_host.prepare_local_file_source_declaration(
    self.connection,
    resolved_root,
    self.content_version,
    limits,
    self.csv_tables.map(table => table.view),
    files_classification=self.files_classification,
    csv_classification=selected,
  ).map(prepared => { project_files: self, resolved_root, prepared, })
}

///|
pub fn ClientProjectPreparedLocalFileCatalog::construction_capacity(
  self : Self,
) -> Result[Int64, @row_host.RowHostIssue] {
  self.prepared
  .construction_capacity()
  .bind(base => {
    local_file_catalog_wrapper_capacity(5L, 0L).bind(wrapper => {
      match @execution.checked_preparation_add_product(base, wrapper, 1L) {
        Some(total) => Ok(total)
        None => Err(@row_host.InvalidSpecification)
      }
    })
  })
}

///|
/// Issue the declaration once from the same prepared specification after the
/// installed caller funds this second phase.
pub fn ClientProjectPreparedLocalFileCatalog::issue(
  self : Self,
) -> Result[ClientProjectLocalFileCatalog, @row_host.RowHostIssue] {
  self.prepared
  .issue()
  .map(value => {
    let (declaration, scope_cid, version_cid) = value
    {
      project_files: self.project_files,
      resolved_root: self.resolved_root,
      declaration,
      scope_cid,
      version_cid,
    }
  })
}

///|
/// Attach the physical response codec to the originally issued View, after
/// funding the descriptor in the Read that installed the local collection.
pub fn[E] ClientProjectLocalFileCatalog::bind_content_profile(
  self : Self,
  reserve : (
    @execution.PreparationRepresentationUnits,
    @execution.PreparationRepresentationUnits,
  ) -> Result[Unit, E],
  invalid : E,
) -> Result[ClientProjectLocalFileCatalog, E] {
  let declaration = self.declaration
  guard declaration.views.iter().find_first(view => view.resource == "contents")
    is Some(view) else {
    return Ok(self)
  }
  guard @row_host.installed_row_read_profile_construction_inventory(
      declaration,
      view.source_ref,
    )
    is Some((peak, retained)) else {
    return Err(invalid)
  }
  reserve(peak, retained).bind(_ => {
    @row_host.bind_installed_row_read_profile(declaration, view.source_ref)
    .map_err(_ => invalid)
    .map(bound => { ..self, declaration: bound, })
  })
}

///|
/// The installed CSV Source's file, page and admitted total-row ceilings.
pub(all) struct ClientProjectLocalCsvSourceLimits {
  max_file_bytes : Int64
  max_page_bytes : Int32
  max_rows : Int32
}

///|
#derive(Eq, Debug)
pub(all) enum ClientProjectLocalCsvSourceIssue {
  ForeignOriginal
  SourceUnavailable
  ReadDenied
  InvalidLimits
}

///|
/// Quote the selected CSV table's admitted transport without opening its file.
pub fn ClientProjectLocalFileCatalog::csv_transport(
  self : Self,
  resource : String,
  limits : ClientProjectLocalCsvSourceLimits,
) -> @row_host.LocalCsvPageTransport? {
  self.csv_table(resource).bind(table => limits.quote(table))
}

///|
fn ClientProjectLocalFileCatalog::csv_table(
  self : Self,
  resource : String,
) -> @row_host.LocalCsvTable? {
  self.project_files.csv_tables
  .iter()
  .find_first(table => table.view.resource == resource)
}

///|
fn ClientProjectLocalCsvSourceLimits::quote(
  self : Self,
  table : @row_host.LocalCsvTable,
) -> @row_host.LocalCsvPageTransport? {
  let page_bytes = self.max_page_bytes.to_int64()
  let file_bytes = self.max_file_bytes
  let columns = table.column_names.length().to_int64()
  guard columns > 0L && file_bytes > 0L && file_bytes <= 2147483647L else {
    return None
  }
  // Bound total rows by the file's separators and independent row limit.
  // The page size bounds only one encoded page.
  let rows = Int64::min(
    self.max_rows.to_int64(),
    Int64::max(1L, (file_bytes + 1L) / columns),
  )
  table.page_transport(file_bytes, page_bytes, rows)
}

///|
pub(all) enum ClientProjectCsvOriginal {
  CsvWhole(@acquisition.SourceAcquisition)
  CsvQuery(@planning.QueryRequirement)
}

///|
/// A CSV Source selected from the original, admitted Check. Holding
/// this choice pays for its geometry but grants no read and opens no root.
pub struct ClientProjectLocalCsvSource {
  priv check : ClientProjectLocalFileCheck
  priv catalog : ClientProjectLocalFileCatalog
  priv original : ClientProjectCsvOriginal
  priv table : @row_host.LocalCsvTable
  transport : @row_host.LocalCsvPageTransport
  max_page_bytes : Int32
}

///|
/// Choose a supported declared CSV from the installed Plan. The
/// request caller must supply the Source retained by that same Request.
pub fn[E] ClientProjectLocalFileCheck::prepare_csv_source(
  self : Self,
  original : ClientProjectCsvOriginal,
  account : @authorization.AdmittedAccountConfiguration,
  principal : String,
  limits : ClientProjectLocalCsvSourceLimits,
  prepare : (@execution.PreparationRepresentationUnits) -> Result[Unit, E],
  issue : (ClientProjectLocalCsvSourceIssue) -> E,
) -> Result[ClientProjectLocalCsvSource, E] {
  guard physical_equal(account, self.account) && principal == self.principal else {
    return Err(issue(ForeignOriginal))
  }
  match
    prepare({
      // Use bounded scans of retained declarations and one evidence, decision,
      // transfer, and source record. No new schema, path or wire is built here.
      record_headers: 24L,
      reference_slots: 48L,
      scalar_words: 32L,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    }) {
    Ok(_) => ()
    Err(cause) => return Err(cause)
  }
  let mode = match original {
    CsvWhole(acquisition) => @acquisition.source_acquisition_mode(acquisition)
    CsvQuery(requirement) => {
      let sequence = @planning.query_material_owner(
        @planning.query_requirement_material(requirement),
      )
      let query = @query.query_sequence_requirement(sequence)
      guard @acquisition.pipeline_request_at(
          @acquisition.query_acquisition_owner(query),
          @acquisition.query_acquisition_source_index(query),
        )
        is Some(@acquisition.Direct(mode, _)) else {
        return Err(issue(ForeignOriginal))
      }
      mode
    }
  }
  let input = @acquisition.mode_input(mode)
  let selected = @acquisition.declaration(input)
  let facts = match original {
    CsvWhole(acquisition) =>
      @planning.source_acquisition_evidence_facts(acquisition)
    CsvQuery(requirement) =>
      @planning.query_requirement_source_evidence_facts(requirement)
  }
  guard facts is Some(facts) else { return Err(issue(ForeignOriginal)) }
  let mut catalog = None
  for candidate in self.catalogs {
    if candidate.project_files.connection == selected.connector {
      guard catalog is None else { return Err(issue(ForeignOriginal)) }
      catalog = Some(candidate)
    }
  }
  guard catalog is Some(catalog) &&
    @row_host.row_declaration_view(catalog.declaration, facts.source_ref)
    is Some(view) &&
    view.resource == selected.resource &&
    view.view_cid == facts.source_contract_cid &&
    view.carrier_schema_cid == facts.carrier_schema_contract_cid &&
    view.data_policy_cid == facts.source_data_policy_cid &&
    @acquisition.selected_cid(input) == view.view_cid else {
    return Err(issue(ForeignOriginal))
  }
  guard @authorization.evaluate_account(account, {
      principal,
      connection: selected.connector,
      resource: view.resource,
      operation: "read",
    })
    is Allow(_) else {
    return Err(issue(ReadDenied))
  }
  guard catalog.csv_table(view.resource) is Some(table) else {
    return Err(issue(SourceUnavailable))
  }
  guard limits.quote(table) is Some(transport) &&
    transport.transfer_bytes > 0L &&
    transport.transfer_bytes <= 2147483647L &&
    transport.max_rows <= 2147483647L else {
    return Err(issue(InvalidLimits))
  }
  Ok({
    check: self,
    catalog,
    original,
    table,
    transport,
    max_page_bytes: limits.max_page_bytes,
  })
}

///|
/// The exact declaration to supply to the installed plan. This projection
/// does not create a second Source or provide an alternate provider route.
pub fn ClientProjectLocalCsvSource::declaration(
  self : Self,
) -> @row_host.RowDeclaration {
  self.catalog.declaration
}

///|
/// The original plan acquisition, held until the same response closes.
pub struct ClientProjectLocalCsvSelection {
  priv source : ClientProjectLocalCsvSource
  priv acquisition : @row_host.RowResponseSelection
}

///|
/// Bind the paid selection to the same Whole Plan acquisition.
pub fn ClientProjectLocalCsvSource::bind_input(
  self : Self,
  acquisition : @row_host.RowInputAcquisition,
) -> Result[
  ClientProjectLocalCsvSelection,
  @row_host.LocalCsvWholeResponseIssue,
] {
  guard self.original is CsvWhole(original) else {
    return Err(@row_host.Row(@row_host.ForeignDeclaration))
  }
  @row_host.bind_input_response_original(
    acquisition,
    self.catalog.declaration,
    original,
  )
  .map(acquisition => { source: self, acquisition, })
  .map_err(issue => @row_host.Row(issue))
}

///|
/// Bind the paid selection to the same Query Plan acquisition.
pub fn ClientProjectLocalCsvSource::bind_query(
  self : Self,
  acquisition : @row_host.RowAcquisition,
) -> Result[
  ClientProjectLocalCsvSelection,
  @row_host.LocalCsvWholeResponseIssue,
] {
  guard self.original is CsvQuery(requirement) else {
    return Err(@row_host.Row(@row_host.ForeignDeclaration))
  }
  @row_host.bind_query_response_original(
    acquisition,
    self.catalog.declaration,
    requirement,
  )
  .map(acquisition => { source: self, acquisition, })
  .map_err(issue => @row_host.Row(issue))
}

///|
/// Match the exact Check held by the selected Request and its physical run.
pub fn ClientProjectLocalCsvSelection::matches_check(
  self : Self,
  check : ClientProjectLocalFileCheck,
) -> Bool {
  physical_equal(self.source.check, check)
}

///|
pub fn ClientProjectLocalCsvSelection::transport(
  self : Self,
) -> @row_host.LocalCsvPageTransport {
  self.source.transport
}

///|
pub fn ClientProjectLocalCsvSelection::declaration(
  self : Self,
) -> @row_host.RowDeclaration {
  self.source.catalog.declaration
}

///|
/// Re-evaluate read access through the same Check and original Account before
/// the installed owner opens the file or uses the returned response.
pub fn ClientProjectLocalCsvSelection::read_current(
  self : Self,
  check : ClientProjectLocalFileCheck,
  account : @authorization.AdmittedAccountConfiguration,
  principal : String,
) -> Bool {
  self.matches_check(check) &&
  physical_equal(account, check.account) &&
  principal == check.principal &&
  @authorization.evaluate_account(account, {
    principal,
    connection: self.source.catalog.project_files.connection,
    resource: self.source.table.view.resource,
    operation: "read",
  })
  is Allow(_)
}

///|
/// Complete paid setup before the installed owner performs any physical read.
/// Return the held Root and declared relative path with the same Run receiver.
pub fn ClientProjectLocalCsvSelection::file_locator(
  self : Self,
) -> (String, String) {
  (self.source.catalog.resolved_root, self.source.table.path)
}

///|
/// Narrow this selection to its original file extent before the caller
/// funds and opens the same generation. The acquisition and locator are kept.
pub fn ClientProjectLocalCsvSelection::observed_extent_transport(
  self : Self,
  observed_bytes : Int64,
) -> Self? {
  let source = self.source
  source.table
  .observed_extent_transport(
    source.transport,
    source.max_page_bytes,
    observed_bytes,
  )
  .map(pair => {
    let (transport, max_page_bytes) = pair
    // The observed extent narrows the CSV response, but the same RowRun
    // still opens its admitted page in this shared execution workspace.
    let page_bytes = match self.acquisition {
      @row_host.InputResponse(input) =>
        @row_host.row_input_acquisition_limits(input).page.max_bytes
      @row_host.QueryResponse(_) => source.max_page_bytes
    }
    let transport = {
      ..transport,
      execution_bytes: Int64::max(
        transport.execution_bytes,
        page_bytes.to_int64(),
      ),
    }
    { ..self, source: { ..source, transport, max_page_bytes, }, }
  })
}

///|
pub fn ClientProjectLocalCsvSelection::prepare_response(
  self : Self,
  borrow : @row_host.RowRunResponseBorrow,
) -> Result[
  (String, String, @row_host.LocalCsvWholeResponse),
  @row_host.LocalCsvWholeResponseIssue,
] {
  match (@row_host.row_run_response_selection(borrow), self.acquisition) {
    (Ok(@row_host.InputResponse(actual)), @row_host.InputResponse(original)) if physical_equal(
        actual, original,
      ) => ()
    (Ok(@row_host.QueryResponse(actual)), @row_host.QueryResponse(original)) if physical_equal(
        actual, original,
      ) => ()
    (Err(issue), _) => return Err(@row_host.Row(issue))
    _ => return Err(@row_host.Row(@row_host.ForeignDeclaration))
  }
  let source = self.source
  @row_host.prepare_local_csv_whole_response(
    borrow,
    source.catalog.declaration,
    source.table,
    source.transport,
    source.max_page_bytes,
  ).map(response => (source.catalog.resolved_root, source.table.path, response))
}
