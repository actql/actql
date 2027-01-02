///|
pub(all) enum InstalledProjectedHttpCatalog {
  RestoredPrimitive(
    connector_id~ : String,
    registration~ : String,
    revision~ : String,
    wire~ : String,
    original_catalog_cid~ : String,
  )
  RestoredRelation(
    connector_id~ : String,
    registration~ : String,
    revision~ : String,
    wire~ : String,
    original_catalog_cid~ : String,
  )
  /// Already retained by the original adoption Read.
  AdoptedDeclaration(@row_source_host.RowDeclaration)
}

///|
pub(all) struct InstalledProjectedHttpSource {
  catalog : InstalledProjectedHttpCatalog
  authentication : @http.RestAuth
  operations : FixedArray[InstalledHttpSourceOperation]
  quota_refusal : InstalledHttpQuotaObserver?
  max_page_size : Int32?
}

///|
pub struct InstalledProjectedHttpRead {
  priv columns : Array[String]
  priv column_contract : (Int32) -> @contract.Contract?
  priv limits : InstalledJsonSourceReaderLimits
  bounds : @list.ProjectedReadBounds
}

///|
priv enum InstalledProjectedWireReservation {
  ResponseQuote
  ProjectedRows
}

///|
// Keep the same positive wire-node floor as an unopened Reader.
let projected_wire_node_floor : Int32 = 1

///|
priv enum InstalledProjectedHttpReaderFactory {
  Pages(
    (InstalledHttpSourceReadSelection, InstalledProjectedHttpRead) -> Result[
      (
        InstalledHttpSourceCodec[InstalledHttpSourceCodecIssue],
        @execution.ExecutionCapacity?,
      ),
      InstalledHttpSourceCodecIssue,
    ],
    InstalledProjectedWireReservation,
  )
  AsyncQuery(
    (InstalledHttpSourceReadSelection) -> Result[
      InstalledHttpAsyncQueryCodec[InstalledHttpSourceCodecIssue],
      InstalledHttpSourceCodecIssue,
    ],
  )
}

///|
fn installed_projected_read_bounds(
  limits : InstalledJsonSourceReaderLimits,
  request_bytes : Int32,
) -> @list.ProjectedReadBounds {
  {
    page_size: limits.page_rows,
    max_requests: limits.quoted_responses,
    max_rows: limits.max_rows,
    max_bytes: limits.response_bytes,
    max_nodes: limits.response_nodes,
    max_depth: limits.response_depth,
    max_request_bytes: request_bytes,
  }
}

///|
pub fn admit_installed_projected_http_source(
  adoption : InstalledHttpSourceAdoption,
  definition : InstalledProjectedHttpSource,
  codec : (InstalledHttpSourceReadSelection, InstalledProjectedHttpRead) -> Result[
    InstalledHttpSourceCodec[InstalledHttpSourceCodecIssue],
    InstalledHttpSourceCodecIssue,
  ],
) -> Result[InstalledHttpSourceDefinition, InstalledHttpSourceInstallationIssue] {
  admit_installed_projected_http_source_with_layout(
    adoption,
    definition,
    (selection, read) => {
      codec(selection, read).map(original => (original, None))
    },
    wire_reservation=ProjectedRows,
  )
}

///|
/// Async jobs keep the same adopted declaration and projected response quote.
/// Their provider has only the phase codec from the adopted selection.
pub fn admit_installed_projected_http_async_query(
  adoption : InstalledHttpSourceAdoption,
  definition : InstalledProjectedHttpSource,
  prepare : (InstalledHttpSourceReadSelection) -> Result[
    InstalledHttpAsyncQueryCodec[InstalledHttpSourceCodecIssue],
    InstalledHttpSourceCodecIssue,
  ],
  metadata_limit_fields~ : Array[String],
) -> Result[InstalledHttpSourceDefinition, InstalledHttpSourceInstallationIssue] {
  admit_installed_projected_http_reader(
    adoption,
    definition,
    AsyncQuery(prepare),
    metadata_limit_fields,
  )
}

///|
/// Restore the Source views of a published Catalog that also contains Commands.
pub fn restore_installed_http_relation_views(
  adoption : InstalledHttpSourceAdoption,
  connector_id : String,
  registration : String,
  revision : String,
  views : Json,
) -> Result[InstalledProjectedHttpCatalog, InstalledHttpSourceInstallationIssue] {
  guard adoption.profile.dimensions is Some(size) else { return Err(Limits) }
  restore_installed_relation_row_declaration(
    connector_id,
    registration,
    revision,
    views,
    size.declaration_bytes,
    size.declaration_nodes,
    size.response_depth,
    adoption.fund,
  ).map(declaration => AdoptedDeclaration(declaration))
}

///|
pub fn restore_installed_relation_row_declaration(
  connector_id : String,
  registration : String,
  revision : String,
  views : Json,
  bytes : Int32,
  nodes : Int32,
  depth : Int32,
  fund : (Int64, Int64) -> Bool,
) -> Result[RowDeclaration, InstalledHttpSourceInstallationIssue] {
  guard @row_source_host.project_relation_declaration_input(
      views, bytes, nodes, depth,
    )
    is Ok(wire) else {
    return Err(Profile)
  }
  restore_installed_http_relation(
    connector_id,
    registration,
    revision,
    wire,
    None,
    fund,
  )
}

///|
fn restore_installed_http_relation(
  connector_id : String,
  registration : String,
  revision : String,
  wire : String,
  catalog_cid : String?,
  fund : (Int64, Int64) -> Bool,
) -> Result[
  @row_source_host.RowDeclaration,
  InstalledHttpSourceInstallationIssue,
] {
  @row_source_host.restore_funded_relation_row_declaration(
    connector_id,
    registration,
    revision,
    wire,
    catalog_cid,
    units => {
      guard @execution.preparation_representation_cost(units) is Some(bytes) &&
        fund(bytes, bytes) else {
        return Err(Limits)
      }
      Ok(())
    },
    _ => Profile,
  )
}

///|
/// Admit the original listing view and supply the same report quote to
/// preparation and the selected read's response accounting.
pub fn admit_installed_projected_http_file_listing(
  adoption : InstalledHttpSourceAdoption,
  definition : InstalledProjectedHttpSource,
  codec : (InstalledHttpSourceReadSelection, InstalledProjectedHttpRead) -> Result[
    InstalledHttpSourceCodec[InstalledHttpSourceCodecIssue],
    InstalledHttpSourceCodecIssue,
  ],
  resource~ : String,
  version_bytes~ : Int32,
  media_type_bytes~ : Int32,
) -> Result[InstalledHttpSourceAdmission, InstalledHttpSourceInstallationIssue] {
  guard adoption.profile.dimensions is Some(size) &&
    @row_source_host.row_http_listing_report_inventory(
      size.rows,
      size.response_bytes,
      size.total_response_bytes,
      version_bytes,
      media_type_bytes,
    )
    is Some(report) else {
    return Err(Limits)
  }
  admit_installed_projected_http_source_with_layout(
    adoption,
    definition,
    (selection, read) => {
      // A Whole listing funds its retained report through the RowRun's
      // input receiver. Only the combined Query quote includes that report.
      let input_owns_report = selection.selected
        is OriginalWholeRead(_, _, _, { listing_report: true, .. })
      let listing = if !input_owns_report &&
        selection.target_resource() == Some(resource) {
        Some(report)
      } else {
        None
      }
      codec(selection, read).map(value => (value, listing))
    },
    metadata_limit_fields=["maxListingDurationMs"],
  ).map(definition => {
    ..installed_http_source_admission(definition),
    listing: Some((resource, report)),
  })
}

///|
fn admit_installed_projected_http_source_with_layout(
  adoption : InstalledHttpSourceAdoption,
  definition : InstalledProjectedHttpSource,
  codec : (InstalledHttpSourceReadSelection, InstalledProjectedHttpRead) -> Result[
    (
      InstalledHttpSourceCodec[InstalledHttpSourceCodecIssue],
      @execution.ExecutionCapacity?,
    ),
    InstalledHttpSourceCodecIssue,
  ],
  metadata_limit_fields~ : Array[String] = [],
  wire_reservation~ : InstalledProjectedWireReservation = ResponseQuote,
) -> Result[InstalledHttpSourceDefinition, InstalledHttpSourceInstallationIssue] {
  admit_installed_projected_http_reader(
    adoption,
    definition,
    Pages(codec, wire_reservation),
    metadata_limit_fields,
  )
}

///|
pub fn restore_installed_primitive_row_declaration(
  connector_id : String,
  registration : String,
  revision : String,
  wire : String,
  catalog_cid : String?,
  fund : (Int64, Int64) -> Bool,
) -> Result[
  @row_source_host.RowDeclaration,
  InstalledHttpSourceInstallationIssue,
] {
  // The installed declaration has the same construction bound as its Source.
  let basis = 6L * (connector_id.length().to_int64() + wire.length().to_int64()) +
    64L
  guard installed_source_construction_capacity(
      4L * basis,
      8L * basis,
      8L * basis,
      0L,
      0L,
      0L,
    )
    is Some(capacity) &&
    fund(capacity.retained_bytes, capacity.execution_bytes) else {
    return Err(Limits)
  }
  @row_source_host.restore_row_declaration(
    connector_id, registration, revision, wire, catalog_cid,
  ).map_err(_ => Profile)
}

///|
fn admit_installed_projected_http_reader(
  adoption : InstalledHttpSourceAdoption,
  definition : InstalledProjectedHttpSource,
  reader : InstalledProjectedHttpReaderFactory,
  metadata_limit_fields : Array[String],
) -> Result[InstalledHttpSourceDefinition, InstalledHttpSourceInstallationIssue] {
  guard adoption.profile.dimensions is Some(size) else { return Err(Limits) }
  let limits = match
    installed_declared_http_list_limits(
      adoption.profile,
      size,
      definition.max_page_size,
      false,
      false,
      metadata_limit_fields~,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let declaration = match definition.catalog {
    AdoptedDeclaration(original) => original
    RestoredPrimitive(
      connector_id~,
      registration~,
      revision~,
      wire~,
      original_catalog_cid~,
    ) =>
      match
        restore_installed_primitive_row_declaration(
          connector_id,
          registration,
          revision,
          wire,
          Some(original_catalog_cid),
          adoption.fund,
        ) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
    RestoredRelation(
      connector_id~,
      registration~,
      revision~,
      wire~,
      original_catalog_cid~,
    ) =>
      match
        restore_installed_http_relation(
          connector_id,
          registration,
          revision,
          wire,
          Some(original_catalog_cid),
          adoption.fund,
        ) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
  }
  let columns = declaration.views
    .iter()
    .fold(init=0, (count, view) => Int32::max(count, view.fields.length()))
  guard installed_projected_http_capacity(
      limits,
      columns,
      size.request_bytes,
      0L,
      0,
      0,
      empty_projected_response_structure,
    )
    is Some(capacity) else {
    return Err(Limits)
  }
  let project = fn(
    selection : InstalledHttpSourceReadSelection,
  ) -> Result[(Array[String], Int32), InstalledHttpSourceCodecIssue] {
    guard selection.columns() is Some(columns) &&
      selection.source_identity() is Some((source_ref, _)) &&
      @row_source_host.row_declaration_view(declaration, source_ref)
      is Some(view) else {
      return Err(InvalidResponse)
    }
    // Acquisition projection may omit keys that the checked physical
    // view still decodes. Reserve that view's width alongside key storage.
    Ok((columns, view.fields.length()))
  }
  let reader : InstalledHttpSourceReaderFactory = match reader {
    Pages(prepare, wire_reservation) =>
      Pages(selection => {
        project(selection).bind(selected => {
          let (columns, physical_columns) = selected
          let projection = {
            columns,
            column_contract: index => selection.column_contract(index),
            limits,
            bounds: installed_projected_read_bounds(limits, size.request_bytes),
          }
          prepare(selection, projection).map(prepared => {
            let (codec, layout) = prepared
            let quote_limits = match wire_reservation {
              ResponseQuote => limits
              // The codec funds the wire nodes against this same quote
              // before writing. Keep the parser, receipt prefix, checked
              // values and wire/text buffers in the response reservation.
              ProjectedRows =>
                { ..limits, wire_nodes: projected_wire_node_floor, }
            }
            installed_with_projected_response_accounting(
              { ..codec, quota_refusal: definition.quota_refusal, },
              quote_limits,
              physical_columns,
              size.request_bytes,
              (_, _) => Ok(layout),
            )
          })
        })
      })
    AsyncQuery(prepare) =>
      AsyncQuery(selection => {
        project(selection).bind(selected => {
          prepare(selection).map(codec => {
            let width = selected.1 +
              (if codec.ordered is Some(_) {
                installed_http_order_witness_columns().length()
              } else {
                0
              })
            let quote = installed_projected_response_accountant(
              limits,
              width,
              size.request_bytes,
              (_, _) => Ok(None),
            )
            (codec, quote)
          })
        })
      })
  }
  Ok({
    connector_id: declaration.connector_id,
    authentication: definition.authentication,
    declaration,
    capacity,
    operations: definition.operations,
    reader,
  })
}

///|
fn installed_with_projected_response_accounting(
  codec : InstalledHttpSourceCodec[InstalledHttpSourceCodecIssue],
  limits : InstalledJsonSourceReaderLimits,
  columns : Int32,
  request_bytes : Int32,
  layout : (
    InstalledHttpSourceAcceptedReply,
    InstalledProjectedResponseStructure,
  ) -> Result[@execution.ExecutionCapacity?, InstalledHttpSourceCodecIssue],
) -> InstalledHttpSourceCodec[InstalledHttpSourceCodecIssue] {
  {
    ..codec,
    response_capacity: Some(
      installed_projected_response_accountant(
        limits, columns, request_bytes, layout,
      ),
    ),
  }
}

///|
fn installed_projected_response_accountant(
  limits : InstalledJsonSourceReaderLimits,
  columns : Int32,
  request_bytes : Int32,
  layout : (
    InstalledHttpSourceAcceptedReply,
    InstalledProjectedResponseStructure,
  ) -> Result[@execution.ExecutionCapacity?, InstalledHttpSourceCodecIssue],
) -> InstalledHttpSourceResponseCapacity[InstalledHttpSourceCodecIssue] {
  let mut structure = empty_projected_response_structure
  (_, reply) => {
    structure = structure.observe(
      reply.body(),
      limits.response_nodes,
      limits.response_depth,
    )
    layout(reply, structure).bind(layout => {
      installed_projected_http_response_capacity(
        limits,
        columns,
        request_bytes,
        reply,
        structure,
        layout~,
      )
    })
  }
}

///|
priv struct InstalledProjectedResponseStructure {
  prefix_nodes : Int64
  largest_nodes : Int32
  key_bytes : Int64
  largest_key_bytes : Int32
}

///|
let empty_projected_response_structure : InstalledProjectedResponseStructure = {
  prefix_nodes: 0L,
  largest_nodes: 0,
  key_bytes: 0L,
  largest_key_bytes: 0,
}

///|
fn InstalledProjectedResponseStructure::observe(
  self : Self,
  body : Bytes,
  max_nodes : Int32,
  max_depth : Int32,
) -> Self {
  let original = @source.observe_json_wire_structure(body, max_depth)
  let nodes = Int32::min(max_nodes, original.node_upper)
  {
    prefix_nodes: self.prefix_nodes + nodes.to_int64(),
    largest_nodes: Int32::max(self.largest_nodes, nodes),
    key_bytes: self.key_bytes + original.key_bytes.to_int64(),
    largest_key_bytes: Int32::max(
      self.largest_key_bytes,
      original.largest_key_bytes,
    ),
  }
}

///|
fn InstalledProjectedResponseStructure::workspace(
  self : Self,
  bytes : Int32,
  nodes : Int32,
  depth : Int32,
) -> @execution.PreparationRepresentationUnits? {
  // Values continue to use the observed body extent. Only the actual key
  // bytes require canonical key storage and one key's normalization scratch.
  installed_source_response_workspace_with_key_extent(
    bytes,
    nodes,
    depth,
    Int64::min(self.key_bytes, bytes.to_int64()).to_int(),
    Int32::min(self.largest_key_bytes, bytes),
  )
}

///|
fn installed_projected_http_response_capacity(
  limits : InstalledJsonSourceReaderLimits,
  columns : Int32,
  request_bytes : Int32,
  reply : InstalledHttpSourceAcceptedReply,
  structure : InstalledProjectedResponseStructure,
  layout~ : @execution.ExecutionCapacity? = None,
) -> Result[@execution.ExecutionCapacity, InstalledHttpSourceCodecIssue] {
  match
    installed_projected_http_capacity(
      limits,
      columns,
      request_bytes,
      reply.received_bytes,
      reply.received_responses,
      reply.largest_received_body,
      structure,
    ) {
    Some(value) =>
      match layout {
        None => Ok(value)
        Some(layout) =>
          match @execution.add_execution_capacity(value, layout) {
            Some(required) => Ok(required)
            None => Err(ResponseCapacity)
          }
      }
    None => Err(ResponseCapacity)
  }
}

///|
fn installed_projected_http_capacity(
  limits : InstalledJsonSourceReaderLimits,
  columns : Int32,
  request_bytes : Int32,
  received_bytes : Int64,
  received_responses : Int32,
  largest_body : Int32,
  structure : InstalledProjectedResponseStructure,
) -> @execution.ExecutionCapacity? {
  guard received_bytes <= limits.total_response_bytes &&
    received_responses <= limits.quoted_responses &&
    largest_body <= limits.response_bytes else {
    return None
  }
  // Opening a reader owns no response or output page. Charge the decoder and
  // projected writer before consume, once a body has actually been received.
  let working_limits = if received_responses == 0 {
    {
      ..limits,
      page_rows: 1,
      value_nodes: 1,
      value_text_bytes: 1,
      wire_bytes: 1,
      wire_nodes: projected_wire_node_floor,
    }
  } else {
    limits
  }
  guard installed_streamed_source_sequence_capacity_for_limits(
      working_limits,
      columns,
      0,
      request_bytes,
      received_bytes,
      received_responses,
      largest_body,
      measure_read_progress=true,
      observed_response_nodes=Some(structure.largest_nodes.max(1)),
      response_workspace=(bytes, nodes, depth) => {
        structure.workspace(bytes, nodes, depth)
      },
    )
    is Some(reader) &&
    // Fund the lexical controls and depth-bounded scalar stack at opening,
    // before an accepted reply can enter the scan.
    @execution.json_source_preflight_capacity(
      limits.response_depth,
      object_width_depth=limits.response_depth,
    )
    is Some(measurement) &&
    @execution.add_execution_capacity(reader, measurement) is Some(reader) else {
    return None
  }
  if received_bytes == 0L {
    return Some(reader)
  }
  // A continued page may still borrow text and collections from earlier
  // received bodies. Keep a bounded decoded envelope in addition to the
  // Reader's current parser, projected row wire and original byte buffers.
  guard received_bytes <= 2147483647L else { return None }
  let bytes = received_bytes.to_int()
  // Each body was counted while still in its original bytes. Structural
  // tokens and string length are independent dimensions of the same prefix.
  let nodes = Int64::min(received_bytes, structure.prefix_nodes).to_int()
  guard structure.workspace(bytes.max(1), nodes.max(1), limits.response_depth)
    is Some(prefix) &&
    @execution.preparation_execution_capacity({
      retained: prefix,
      workspace: {
        record_headers: 0L,
        reference_slots: 0L,
        scalar_words: 0L,
        owned_utf16_units: 0L,
        owned_wire_bytes: 0L,
      },
      retained_nodes: 0L,
      workspace_nodes: 0L,
      retained_bytes: 0L,
      workspace_bytes: 0L,
    })
    is Some(retained) &&
    @execution.add_execution_capacity(reader, retained) is Some(required) else {
    return None
  }
  Some(required)
}

///|
/// Adapt the provider's decoded page to this original acquisition.
pub fn InstalledProjectedHttpRead::project_page(
  self : Self,
  reply : InstalledHttpSourceAcceptedReply,
  page : @reader.Page[Array[Json]],
  identity : String,
  remaining_rows : Int64,
) -> Result[InstalledHttpSourceProjection, InstalledHttpSourceCodecIssue] {
  match page {
    Observation => Ok(Observation)
    ContinuePage => Ok(ContinuePage)
    Rows(rows, _, position, _) => {
      let position = match position {
        More => InstalledHttpSourcePosition::More
        Done => InstalledHttpSourcePosition::Done
        Cursor(value) => InstalledHttpSourcePosition::Cursor(value)
        EmptyTail(value) => InstalledHttpSourcePosition::EmptyTail(value)
        Verify(_, _) => return Err(InvalidResponse)
      }
      self.rows(reply, rows, Some(identity), position, remaining_rows)
    }
    _ => Err(InvalidResponse)
  }
}

///|
/// Project the one reference bound by the Host to this selected resource.
pub fn InstalledProjectedHttpRead::project_installed_reference(
  self : Self,
  reply : InstalledHttpSourceAcceptedReply,
  selection : InstalledHttpSourceReadSelection,
  remaining_rows : Int64,
) -> Result[InstalledHttpSourceProjection, InstalledHttpSourceCodecIssue] {
  guard selection.reference is Some((issuer, original)) &&
    selection.target_resource() == Some(original.resource) else {
    return Err(InvalidResponse)
  }
  guard remaining_rows > 0L else { return Err(RowBound) }
  guard @scalar.utf8_length_within(
      original.identity,
      self.limits.identity_bytes,
    )
    is Some(_) else {
    return Err(ResponseCapacity)
  }
  if !fund_projected_page_wire(reply, self.limits.wire_nodes) {
    return Err(ResponseCapacity)
  }
  let row = match self.columns {
    [] => []
    [column] if column == original.column => {
      guard (self.column_contract)(0) is Some(contract) else {
        return Err(InvalidResponse)
      }
      let limits = self.limits
      match
        @admitted.issue_reference(issuer, contract, original.wire, {
          max_bytes: limits.wire_bytes,
          max_nodes: limits.wire_nodes,
          max_depth: limits.wire_depth,
          max_text_units: limits.value_text_bytes,
        }) {
        Ok(value) => [value]
        Err(_) => return Err(InvalidResponse)
      }
    }
    _ => return Err(InvalidResponse)
  }
  Ok(
    TypedRows({
      columns: self.columns,
      rows: [row],
      row_keys: Some([original.identity]),
      position: Done,
    }),
  )
}

///|
/// Complete one ordered, keyless response from the original acquisition.
pub fn InstalledProjectedHttpRead::project_keyless_rows(
  self : Self,
  reply : InstalledHttpSourceAcceptedReply,
  rows : Array[Json],
  remaining_rows : Int64,
) -> Result[InstalledHttpSourceProjection, InstalledHttpSourceCodecIssue] {
  self.rows(reply, rows, None, Done, remaining_rows)
}

///|
fn fund_projected_page_wire(
  reply : InstalledHttpSourceAcceptedReply,
  nodes : Int32,
) -> Bool {
  let additional = (nodes - projected_wire_node_floor).max(0)
  @execution.execution_capacity_inventory(
    [],
    [{ unit: ValueNodeSlots, count: additional.to_int64(), copies: 1, }],
    SeparateDimensions,
  )
  is Some(wire) &&
  (reply.fund_workspace)(wire)
}

///|
fn projected_wire_cell_nodes(
  contract : @contract.Contract,
  work : @admitted.ContractValueNodeWork,
) -> Int64? {
  match contract.shape {
    // Both admitted temporal values emit a single string, independent of
    // the size of their separately charged text buffers.
    @contract.Date | @contract.Timestamp => Some(1L)
    _ => @admitted.contract_value_node_bound(contract, work, 0)
  }
}

///|
fn InstalledProjectedHttpRead::projected_wire_node_bound(
  self : Self,
  rows : Array[Json],
) -> Int32 {
  let cap = self.limits.wire_nodes.to_int64()
  // One outer array plus one object per projected row. Key encoding does
  // not consume a value node. For open arrays borrow only their length;
  // the writer still admits each actual value against the selected contract.
  let count = rows.length().to_int64()
  let mut nodes = 1L + count
  let work = @admitted.ContractValueNodeWork::new(
    client_local_schema_proof_work(),
  )
  for index, name in self.columns {
    guard (self.column_contract)(index) is Some(contract) else {
      return cap.to_int()
    }
    match contract.shape {
      @contract.Array(item, ..) => {
        guard projected_wire_cell_nodes(item, work) is Some(child) else {
          return cap.to_int()
        }
        nodes += count
        for row in rows {
          if row is Object(fields) && fields.get(name) is Some(Array(items)) {
            nodes += items.length().to_int64() * child
          }
          if nodes >= cap {
            return cap.to_int()
          }
        }
      }
      _ => {
        guard projected_wire_cell_nodes(contract, work) is Some(child) else {
          return cap.to_int()
        }
        nodes += count * child
      }
    }
    if nodes >= cap {
      return cap.to_int()
    }
  }
  nodes.to_int()
}

///|
/// Encode provider-projected JSON in the order of the original acquisition.
fn InstalledProjectedHttpRead::rows(
  self : Self,
  reply : InstalledHttpSourceAcceptedReply,
  rows : Array[Json],
  key : String?,
  position : InstalledHttpSourcePosition,
  remaining_rows : Int64,
) -> Result[InstalledHttpSourceProjection, InstalledHttpSourceCodecIssue] {
  let limits = self.limits
  if rows.length() > limits.page_rows ||
    rows.length().to_int64() > remaining_rows {
    return Err(RowBound)
  }
  if position is Cursor(cursor) &&
    @scalar.admit_utf8_length64(cursor, limits.cursor_bytes) is Err(_) {
    return Err(ResponseCapacity)
  }
  if !fund_projected_page_wire(reply, self.projected_wire_node_bound(rows)) {
    return Err(ResponseCapacity)
  }
  let keys = match key {
    None => None
    Some(key) => {
      let keys = Array(capacity=rows.length())
      for row in rows {
        guard row is Object(cells) &&
          cells.get(key) is Some(String(identity)) &&
          !identity.is_empty() else {
          return Err(InvalidResponse)
        }
        guard @scalar.utf8_length_within(identity, limits.identity_bytes)
          is Some(_) else {
          return Err(ResponseCapacity)
        }
        keys.push(identity)
      }
      Some(keys)
    }
  }
  @list.projected_json_rows_wire(
    rows,
    self.columns,
    self.column_contract,
    {
      max_nodes: limits.value_nodes,
      max_depth: limits.response_depth,
      max_text_bytes: limits.value_text_bytes,
    },
    (limits.wire_bytes, limits.wire_nodes, limits.wire_depth),
  )
  .map_err(declared_http_list_issue)
  .map(rows_wire => {
    Rows({ rows_wire, row_count: rows.length(), row_keys: keys, position, })
  })
}

///|
/// Bind an internal listing, such as the parents of a projected view, to
/// the same admitted targets and page limits as the public listing path.
pub fn InstalledProjectedHttpRead::list_request(
  self : Self,
  request : @list.RequestSpec,
  cursor : String?,
  remaining : Int64,
) -> Result[InstalledHttpSourceRequest, InstalledHttpSourceCodecIssue] {
  installed_declared_http_list_query_target(
    request,
    self.limits,
    cursor,
    remaining,
  )
}

///|
pub fn InstalledProjectedHttpRead::decode_limits(
  self : Self,
) -> @list.DecodeLimits {
  let limits = self.limits
  {
    max_bytes: limits.response_bytes,
    max_nodes: limits.response_nodes,
    max_depth: limits.response_depth,
    max_rows: limits.page_rows,
    max_cursor_bytes: limits.cursor_bytes.to_int(),
    max_value_nodes: limits.value_nodes,
    max_value_text_bytes: limits.value_text_bytes,
  }
}

///|
/// Lend the contract of a selected field before a custom codec admits it.
pub fn InstalledProjectedHttpRead::selected_column_contract(
  self : Self,
  name : String,
) -> @contract.Contract? {
  self.columns.search(name).bind(index => (self.column_contract)(index))
}

///|
pub fn InstalledProjectedHttpRead::target_bytes(self : Self) -> Int32 {
  self.limits.target_bytes
}

///|
pub fn InstalledProjectedHttpRead::total_response_bytes(self : Self) -> Int64 {
  self.limits.total_response_bytes
}

///|
pub fn InstalledProjectedHttpRead::check_identity(
  self : Self,
  reply : InstalledHttpSourceAcceptedReply,
  preparation : InstalledHttpIdentityList,
) -> Result[Unit, InstalledHttpSourceCodecIssue] {
  installed_http_identity_observation(self, preparation).bind(observation => {
    observation.accept(
      reply,
      {
        max_input_bytes: self.bounds.max_bytes,
        max_nodes: self.bounds.max_nodes,
        max_depth: self.bounds.max_depth,
      },
      @list.NormalizeKeys,
    )
  })
}

///|
/// Keep the original typed values and keys when selecting the checked
/// acquisition's columns from a coalesced provider page.
pub fn InstalledProjectedHttpRead::checked_rows(
  self : Self,
  columns : Array[String],
  rows : Array[Array[@admitted.CheckedValue]],
  keys : Array[String],
) -> Result[InstalledHttpSourceProjection, InstalledHttpSourceCodecIssue] {
  guard rows.length() == keys.length() else { return Err(InvalidResponse) }
  let indices = []
  for name in self.columns {
    guard columns.search(name) is Some(index) else {
      return Err(InvalidResponse)
    }
    indices.push(index)
  }
  let projected = []
  for row in rows {
    guard row.length() == columns.length() else { return Err(InvalidResponse) }
    projected.push(indices.map(index => row[index]))
  }
  Ok(
    TypedRows({
      columns: self.columns,
      rows: projected,
      row_keys: Some(keys),
      position: Done,
    }),
  )
}
