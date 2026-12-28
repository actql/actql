///|
fn installed_declared_http_list_limits(
  profile : InstalledHttpSourceProfile,
  size : InstalledHttpSourceDimensions,
  max_page_size : Int32?,
  single : Bool,
  followups : Bool,
  metadata_limit_fields~ : Array[String] = [],
) -> Result[
  InstalledJsonSourceReaderLimits,
  InstalledHttpSourceInstallationIssue,
] {
  if profile.default_policy is None &&
    max_page_size is Some(maximum) &&
    size.page_size > maximum {
    return Err(Limits)
  }
  if profile.default_policy is Some(policy) {
    let page_size = max_page_size.map_or(size.page_size, maximum => {
      Int32::min(size.page_size, maximum)
    })
    let limits = policy.limits
    let requests = if followups {
      size.requests
    } else {
      limits.quoted_responses
    }
    let size = { ..size, page_size, requests, }
    return Ok(
      installed_declared_http_list_dimensions(
        size,
        limits.cursor_bytes.to_int(),
        limits.identity_bytes,
        limits.target_bytes,
        limits.wire_bytes,
        limits.wire_nodes,
        limits.wire_depth,
        Int32::min(size.rows, size.page_size),
        single,
        followups,
      ),
    )
  }
  guard profile.list_limits(metadata_limit_fields) is Ok(fields) else {
    return Err(Limits)
  }
  let positive = installed_http_source_positive_int
  let cursor = if single { Some(1) } else { positive(fields, "maxCursorBytes") }
  let identity = if single {
    Some(size.value_text_bytes)
  } else {
    positive(fields, "maxIdentityBytes")
  }
  guard cursor is Some(cursor_bytes) &&
    identity is Some(identity_bytes) &&
    positive(fields, "maxTargetBytes") is Some(target_bytes) &&
    positive(fields, "maxRowsWireBytes") is Some(wire_bytes) &&
    positive(fields, "maxRowsWireNodes") is Some(wire_nodes) &&
    positive(fields, "maxRowsWireDepth") is Some(wire_depth) else {
    return Err(Limits)
  }
  let page_rows = Int32::min(size.rows, size.page_size)
  Ok(
    installed_declared_http_list_dimensions(
      size, cursor_bytes, identity_bytes, target_bytes, wire_bytes, wire_nodes, wire_depth,
      page_rows, single, followups,
    ),
  )
}

///|
fn installed_declared_http_list_dimensions(
  size : InstalledHttpSourceDimensions,
  cursor_bytes : Int32,
  identity_bytes : Int32,
  target_bytes : Int32,
  wire_bytes : Int32,
  wire_nodes : Int32,
  wire_depth : Int32,
  page_rows : Int32,
  single : Bool,
  followups : Bool,
) -> InstalledJsonSourceReaderLimits {
  {
    response_bytes: size.response_bytes,
    total_response_bytes: size.total_response_bytes,
    response_nodes: size.response_nodes,
    response_depth: size.response_depth,
    page_rows: if followups {
      1
    } else {
      page_rows
    },
    max_rows: size.rows,
    quoted_responses: size.requests,
    page_size: if single {
      page_rows
    } else {
      size.page_size
    },
    cursor_bytes: cursor_bytes.to_int64(),
    identity_bytes,
    target_bytes,
    value_nodes: size.value_nodes,
    value_text_bytes: size.value_text_bytes,
    wire_bytes,
    wire_nodes,
    wire_depth,
  }
}

///|
pub fn admit_installed_rest_list(
  adoption : InstalledHttpSourceAdoption,
  selected : @list.RestListDefinition,
  transform~ : @list.RestPageTransform? = None,
  missing_decode_page~ : String? = None,
) -> Result[InstalledHttpSourceDefinition, InstalledHttpSourceInstallationIssue] {
  admit_installed_rest_lists(
    adoption,
    [selected],
    transform~,
    missing_decode_page~,
  ).map(admitted => admitted.definition)
}

///|
pub fn admit_installed_rest_lists(
  adoption : InstalledHttpSourceAdoption,
  sources : Array[@list.RestListDefinition],
  transform~ : @list.RestPageTransform? = None,
  missing_decode_page~ : String? = None,
) -> Result[InstalledHttpSourceAdmission, InstalledHttpSourceInstallationIssue] {
  guard sources is [first, ..] else { return Err(Profile) }
  let decoder_available_or_restored = match
    (first.transform, transform, missing_decode_page) {
    (Some(_), Some(_), None) | (None, None, None) => true
    (Some(_), None, Some(connection)) => !connection.is_empty()
    _ => false
  }
  guard decoder_available_or_restored else { return Err(Profile) }
  let definitions = []
  for selected in sources {
    guard selected.connector == first.connector &&
      selected.origin == first.origin &&
      selected.transform == first.transform else {
      return Err(Profile)
    }
    definitions.push(installed_rest_list_definition(selected))
  }
  admit_installed_declared_http_lists(adoption, definitions, (), transform~).map(admitted => {
      if missing_decode_page is Some(connection) {
        {
          ..admitted,
          definition: {
            ..admitted.definition,
            reader: Pages(_ => Err(ProjectDecodePageRequired(connection))),
          },
        }
      } else {
        admitted
      }
    },
  )
}

///|
fn installed_rest_list_definition(
  selected : @list.RestListDefinition,
) -> @list.HttpListDefinition[Unit] {
  let request_headers = [("accept", "application/json")]
  if selected.version_header is Some(header) {
    request_headers.push(header)
  }
  {
    registration: selected.connector,
    revision: selected.connector + "/0.1",
    resource_kind: selected.resource_kind,
    authentication: @http.rest_bearer_auth(),
    list: selected.list,
    max_page_size: selected.page_limit,
    request_headers,
    response_headers: [],
  }
}

///|
pub fn[B] admit_installed_declared_http_list(
  adoption : InstalledHttpSourceAdoption,
  definition : @list.HttpListDefinition[B],
  binding : B,
  configuration_fields~ : Array[String] = [],
  followup~ : @list.HttpDetailRead? = None,
  transform~ : @list.RestPageTransform? = None,
) -> Result[InstalledHttpSourceDefinition, InstalledHttpSourceInstallationIssue] {
  admit_installed_declared_http_lists(
    adoption,
    [definition],
    binding,
    configuration_fields~,
    followup~,
    transform~,
  ).map(admitted => admitted.definition)
}

///|
priv struct InstalledDeclaredHttpListRead {
  view : @row_source_host.RowRelationViewSpec
  columns : Int32
  capacity : @execution.ExecutionCapacity
  operations : FixedArray[InstalledHttpSourceOperation]
  reader : InstalledHttpSourceReaderFactory
}

///|
fn[B] admit_installed_declared_http_lists(
  adoption : InstalledHttpSourceAdoption,
  definitions : Array[@list.HttpListDefinition[B]],
  binding : B,
  configuration_fields~ : Array[String] = [],
  followup~ : @list.HttpDetailRead? = None,
  transform~ : @list.RestPageTransform? = None,
) -> Result[InstalledHttpSourceAdmission, InstalledHttpSourceInstallationIssue] {
  guard definitions is [first, ..] else { return Err(Profile) }
  let profile = adoption.profile
  guard profile.fields(["connectorId", "queryAliases"] + configuration_fields)
    is Ok(fields) &&
    @decode.nonempty_text_field(fields, "connectorId") is Some(connector_id) else {
    return Err(Profile)
  }
  let reads = Map([])
  let views = []
  let mut columns = 0
  // The Host applies this allowance to each Source read. Response and cursor
  // accounting still come from the resource's own reader below.
  let mut retained_bytes = 0L
  let mut execution_bytes = 0L
  for definition in definitions {
    let read = match
      prepare_installed_declared_http_list(
        adoption,
        definition,
        binding,
        followup~,
        transform~,
      ) {
      Ok(read) => read
      Err(issue) => return Err(issue)
    }
    guard !reads.contains(read.view.resource) else { return Err(Profile) }
    reads[read.view.resource] = read
    views.push(read.view)
    columns = Int32::max(columns, read.columns)
    retained_bytes = Int64::max(retained_bytes, read.capacity.retained_bytes)
    execution_bytes = Int64::max(execution_bytes, read.capacity.execution_bytes)
  }
  guard profile.dimensions is Some(size) &&
    @execution.execution_capacity(retained_bytes, execution_bytes)
    is Some(capacity) else {
    return Err(Limits)
  }
  let limits : @row_source_host.RowDeclarationLimits = {
    max_bytes: size.declaration_bytes,
    max_nodes: size.declaration_nodes,
    max_depth: size.response_depth,
    max_views: views.length(),
    max_fields: columns,
  }
  let classifications = views.map(view => {
    profile.site_classification(view.resource)
  })
  let declaration = if views.length() == 1 {
    @row_source_host.generate_relation_row_declaration(
      connector_id,
      first.registration,
      first.revision,
      views,
      limits,
      classifications=Some(classifications),
    ).map_err(_ => Profile)
  } else {
    @row_source_host.generate_funded_relation_row_declaration(
      connector_id,
      first.registration,
      first.revision,
      views,
      units => {
        guard @execution.preparation_representation_cost(units) is Some(bytes) &&
          (adoption.fund)(bytes, bytes) else {
          return Err(Limits)
        }
        Ok(())
      },
      _ => Profile,
      classifications=Some(classifications),
      limits=Some(limits),
    )
  }
  declaration.map(declaration => {
    let common : InstalledHttpSourceDefinition = {
      connector_id,
      authentication: first.authentication,
      declaration,
      capacity,
      operations: [],
      reader: Pages(selection => {
        guard selection.target_resource().bind(name => reads.get(name))
          is Some({ reader: Pages(prepare), .. }) else {
          return Err(InvalidResponse)
        }
        prepare(selection)
      }),
    }
    if views.length() == 1 && reads.get(first.list.resource) is Some(read) {
      installed_http_source_admission({
        ..common,
        operations: read.operations,
        reader: read.reader,
      })
    } else {
      let resource_operations = Map([])
      for name, read in reads {
        resource_operations[name] = read.operations
      }
      { ..installed_http_source_admission(common), resource_operations, }
    }
  })
}

///|
fn[B] prepare_installed_declared_http_list(
  adoption : InstalledHttpSourceAdoption,
  definition : @list.HttpListDefinition[B],
  binding : B,
  followup~ : @list.HttpDetailRead?,
  transform~ : @list.RestPageTransform?,
) -> Result[InstalledDeclaredHttpListRead, InstalledHttpSourceInstallationIssue] {
  let profile = adoption.profile
  guard profile.dimensions is Some(size) &&
    installed_json_source_reader_policy(
      if followup is Some(_) {
        size.rows
      } else {
        0
      },
      adoption.origin.length(),
    )
    is Some(policy) else {
    return Err(Limits)
  }
  let limits = match
    installed_declared_http_list_limits(
      profile,
      size,
      definition.max_page_size,
      definition.list.cursor is Single,
      followup is Some(_),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let list = definition.list
  let fields = match followup {
    Some(detail) => detail.columns
    None => list.columns.map(column => (column.name, column.contract))
  }
  let columns = fields.map(column => column.0)
  let sized_limits = if followup is Some(_) {
    { ..limits, value_text_bytes: Int32::max(1, limits.value_text_bytes), }
  } else {
    limits
  }
  guard sized_limits.within(policy.limits) &&
    columns.length() <= policy.columns &&
    size.declaration_bytes <= policy.declaration_bytes &&
    size.declaration_nodes <= policy.declaration_nodes &&
    installed_projected_http_capacity(
      sized_limits,
      columns.length(),
      size.request_bytes,
      0L,
      0,
      0,
      empty_projected_response_structure,
    )
    is Some(capacity) else {
    return Err(Limits)
  }
  guard installed_declared_http_list_view(
      list,
      definition.resource_kind,
      fields,
      size,
    )
    is Ok(view) else {
    return Err(Profile)
  }
  let route = list.request
  let operation = (name, match_path) => InstalledHttpSourceOperation::{
    name,
    route: FixedPath(route.path, match_path),
    verb: Get,
    metadata: NoMetadataAuthorization,
    request_headers: definition.request_headers,
    response_headers: definition.response_headers,
  }
  let operations = [operation(route.operation, ExactPath)]
  if followup is Some(detail) {
    operations.push(operation(detail.request_operation, ChildPath))
  }
  if transform is Some(_) && followup is Some(_) {
    return Err(Limits)
  }
  Ok({
    view,
    columns: columns.length(),
    capacity,
    operations: FixedArray::from_array(operations),
    reader: Pages(selection => {
      guard selection.columns() is Some(names) &&
        @list.select_columns(columns[:], names[:]) is Ok(_) else {
        return Err(InvalidResponse)
      }
      let selected = if followup is None {
        bind_installed_declared_http_list(
          list,
          names[:],
          index => selection.column_contract(index),
          limits.value_nodes,
        )
      } else {
        Ok(list)
      }
      selected.bind(list => {
        let codec = installed_declared_http_list_codec(
          { ..definition, list, },
          binding,
          limits,
          names,
          followup~,
          transform~,
        )
        account_installed_declared_http_list(
          codec,
          definition,
          sized_limits,
          columns.length(),
          size.request_bytes,
          followup,
          transforms_rows=transform is Some(_),
        )
      })
    }),
  })
}

///|
fn[B] account_installed_declared_http_list(
  codec : InstalledHttpSourceCodec[InstalledHttpSourceCodecIssue],
  definition : @list.HttpListDefinition[B],
  limits : InstalledJsonSourceReaderLimits,
  columns : Int32,
  request_bytes : Int32,
  followup : @list.HttpDetailRead?,
  transforms_rows~ : Bool = false,
) -> Result[
  InstalledHttpSourceCodec[InstalledHttpSourceCodecIssue],
  InstalledHttpSourceCodecIssue,
] {
  let fixed_target = match followup {
    None => None
    Some(detail) => {
      guard @http.credential_query_target(
          definition.list.request.path + "/",
          detail.request_query[:],
          limits.target_bytes,
        )
        is Some(target) else {
        return Err(InvalidResponse)
      }
      Some(target.text().length().to_int64())
    }
  }
  Ok(
    installed_with_projected_response_accounting(
      codec,
      limits,
      columns,
      request_bytes,
      (reply, structure) => {
        if transforms_rows {
          // The callback borrows only the rows text. Hold that slice, the
          // largest admissible returned string and its UTF-8 encoding before
          // entering it. The preflight scanner is shared with the envelope.
          // Include the row decoder, its funding callback and their references.
          let output = limits.response_bytes.to_int64()
          guard @execution.preparation_representation_cost({
              record_headers: 3L + 2L,
              reference_slots: 4L,
              scalar_words: 0L,
              owned_utf16_units: reply.body().length().max(2).to_int64() +
              output,
              owned_wire_bytes: output,
            }).bind(cost => @execution.execution_capacity(0L, cost))
            is Some(buffers) else {
            return Err(ResponseCapacity)
          }
          return Ok(Some(buffers))
        }
        guard fixed_target is Some(fixed_target) else { return Ok(None) }
        let children = Int64::min(
          limits.max_rows.to_int64(),
          structure.prefix_nodes,
        )
        let batch = Int64::min(limits.page_size.to_int64(), children)
        // A child key is decoded from an original parent body. One batch's
        // escaped path segments use at most three bytes per original byte.
        let child_text = reply.received_bytes
        let target_text = batch * fixed_target +
          3L * reply.largest_received_body.to_int64()
        match
          installed_followup_inventory_capacity(
            children, child_text, batch, target_text, 0L,
          ) {
          Some(extra) => Ok(Some(extra))
          None => Err(ResponseCapacity)
        }
      },
    ),
  )
}

///|
fn[B] installed_declared_http_list_view(
  list : @list.ListSpec[B],
  resource_kind : String,
  fields : Array[(String, @contract.Contract)],
  size : InstalledHttpSourceDimensions,
) -> Result[@row_source_host.RowRelationViewSpec, @list.ListIssue] {
  installed_http_source_relation_view(
    {
      resource: list.resource,
      resource_kind,
      fields,
      facts_wire: @list.facts_wire(list),
    },
    size,
  )
}

///|
fn installed_http_source_relation_view(
  definition : InstalledHttpSourceRelationView,
  size : InstalledHttpSourceDimensions,
) -> Result[@row_source_host.RowRelationViewSpec, @list.ListIssue] {
  @list.declared_schema_wire(
    definition.fields,
    size.declaration_bytes,
    size.declaration_nodes,
    size.response_depth,
  ).map(schema_wire => {
    resource: definition.resource,
    resource_kind: definition.resource_kind,
    schema_wire,
    schema_cid: "sha256:" + @sha.hex(@utf8.encode(schema_wire)),
    request_schema_wire: None,
    facts_wire: Some(definition.facts_wire),
    acquisition_wire: None,
  })
}

///|
fn[B] installed_declared_http_list_codec(
  definition : @list.HttpListDefinition[B],
  binding : B,
  limits : InstalledJsonSourceReaderLimits,
  columns : Array[String],
  followup~ : @list.HttpDetailRead? = None,
  transform~ : @list.RestPageTransform? = None,
) -> InstalledHttpSourceCodec[InstalledHttpSourceCodecIssue] {
  let route = definition.list.request
  {
    request: (cursor, remaining) => {
      let page_rows = if followup is Some(_) {
        limits.page_size.to_int64()
      } else {
        remaining
      }
      installed_declared_http_list_query_target(
        route, limits, cursor, page_rows,
      ).map(request => Some(request))
    },
    retire: None,
    quota_refusal: None,
    response_capacity: None,
    consume: (_, reply, remaining) => {
      (match followup {
        None =>
          installed_declared_http_list_page(
            definition.list,
            binding,
            limits,
            columns,
            reply.body(),
            provider_page_limit=definition.max_page_size,
            transform=transform.map(decode => (decode, reply.fund_workspace)),
          ).map(page => TypedRows(page))
        Some(detail) =>
          installed_declared_http_followup_page(
            definition, binding, detail, limits, columns, reply, remaining,
          )
      }).map(installed_http_source_consumed)
    },
  }
}

///|
fn installed_declared_http_list_query_target(
  route : @list.RequestSpec,
  limits : InstalledJsonSourceReaderLimits,
  cursor : String?,
  remaining : Int64,
) -> Result[InstalledHttpSourceRequest, InstalledHttpSourceCodecIssue] {
  guard remaining > 0L else { return Err(InvalidResponse) }
  let size = Int64::min(remaining, limits.page_size.to_int64()).to_int()
  let query = @list.request_query(route, size, cursor)
  installed_declared_http_list_target(
    route.operation,
    route.path,
    query[:],
    limits.target_bytes,
  )
}

///|
fn installed_declared_http_list_target(
  operation : String,
  path : String,
  query : ArrayView[(String, String)],
  target_bytes : Int32,
) -> Result[InstalledHttpSourceRequest, InstalledHttpSourceCodecIssue] {
  guard @http.credential_query_target(path, query, target_bytes) is Some(target) else {
    return Err(InvalidResponse)
  }
  Ok({ operation, path: target.text(), body: b"", })
}

///|
/// Use the contracts of this original acquisition when constructing typed
/// cells. The definition still owns the projection and unselected columns.
fn[B] bind_installed_declared_http_list(
  list : @list.ListSpec[B],
  names : ArrayView[String],
  contract : (Int32) -> @contract.Contract?,
  max_pairs : Int32,
) -> Result[@list.ListSpec[B], InstalledHttpSourceCodecIssue] {
  let columns = list.columns.copy()
  guard @list.select_columns(@list.column_names(list)[:], names) is Ok(selected) else {
    return Err(InvalidResponse)
  }
  for index, entry in selected {
    let column = columns[entry.1]
    guard contract(index) is Some(original) else { return Err(InvalidResponse) }
    let matches = @contract.type_equal(column.contract, original, max_pairs) catch {
      _ => return Err(ResponseCapacity)
    }
    guard matches else { return Err(InvalidResponse) }
    columns[entry.1] = { ..column, contract: original, }
  }
  Ok({ ..list, columns, })
}

///|
fn[B] installed_declared_http_list_page(
  list : @list.ListSpec[B],
  binding : B,
  limits : InstalledJsonSourceReaderLimits,
  columns : Array[String],
  body : Bytes,
  provider_page_limit~ : Int32? = None,
  keys~ : @list.ResponseKeys = NormalizeKeys,
  seek~ : @list.OrderedSeek? = None,
  value_depth~ : Int32? = None,
  wire_limits~ : @list.ListWireProjectionLimits? = None,
  transform~ : (@list.RestPageTransform, (@execution.ExecutionCapacity) -> Bool)? = None,
) -> Result[InstalledHttpSourceTypedPage, InstalledHttpSourceCodecIssue] {
  @list.read_response(
    list,
    binding,
    body,
    installed_declared_http_decode_limits(limits),
    max_key_text_bytes=Some(limits.identity_bytes),
    provider_page_limit~,
    keys~,
    seek~,
    value_depth~,
    wire_limits~,
    transform=transform.map(pair => pair.0),
    fund_transformed_rows=transform.map(pair => {
      let (_, fund) = pair
      rows => fund_installed_rest_rows(rows, limits, fund)
    }),
  )
  .bind(page => {
    let position = page.next_cursor.map_or(InstalledHttpSourcePosition::Done, cursor => {
      Cursor(cursor)
    })
    @list.project_page_values(page, columns[:]).map(rows => InstalledHttpSourceTypedPage::{
      columns,
      rows,
      row_keys: Some(@list.page_keys(page).to_owned()),
      position,
    })
  })
  .map_err(declared_http_list_issue)
}

///|
fn fund_installed_rest_rows(
  rows : Bytes,
  limits : InstalledJsonSourceReaderLimits,
  fund : (@execution.ExecutionCapacity) -> Bool,
) -> Bool {
  let structure = empty_projected_response_structure.observe(
    rows,
    limits.response_nodes,
    limits.response_depth,
  )
  guard structure
    .workspace(
      rows.length().max(1),
      structure.largest_nodes.max(1),
      limits.response_depth,
    )
    .bind(@execution.preparation_representation_cost)
    .bind(cost => @execution.execution_capacity(0L, cost))
    is Some(workspace) else {
    return false
  }
  fund(workspace)
}

///|
fn installed_declared_http_decode_limits(
  limits : InstalledJsonSourceReaderLimits,
) -> @list.DecodeLimits {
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
fn[B] installed_declared_http_followup_page(
  definition : @list.HttpListDefinition[B],
  binding : B,
  detail : @list.HttpDetailRead,
  limits : InstalledJsonSourceReaderLimits,
  columns : Array[String],
  reply : InstalledHttpSourceAcceptedReply,
  remaining : Int64,
) -> Result[InstalledHttpSourceProjection, InstalledHttpSourceCodecIssue] {
  let input_limits : @list.DecodeLimits = {
    max_bytes: limits.response_bytes,
    max_nodes: limits.response_nodes,
    max_depth: limits.response_depth,
    max_rows: limits.page_size,
    max_cursor_bytes: limits.cursor_bytes.to_int(),
    max_value_nodes: limits.page_size,
    max_value_text_bytes: limits.response_bytes,
  }
  if reply.followup_key is Some(key) {
    return detail
      .rows_wire(
        reply.body(),
        key,
        columns[:],
        {
          ..input_limits,
          max_value_nodes: limits.value_nodes,
          max_value_text_bytes: limits.value_text_bytes,
        },
        (limits.wire_bytes, limits.wire_nodes, limits.wire_depth),
      )
      .map(rows_wire => {
        InstalledHttpSourceProjection::Rows({
          rows_wire,
          row_count: 1,
          row_keys: Some([key]),
          position: Done,
        })
      })
      .map_err(declared_http_list_issue)
  }
  let page = match
    @list.read_response(
      definition.list,
      binding,
      reply.body(),
      input_limits,
      max_key_text_bytes=Some(limits.identity_bytes),
      provider_page_limit=definition.max_page_size,
    ) {
    Ok(page) => page
    Err(issue) => return Err(declared_http_list_issue(issue))
  }
  if @list.row_count(page).to_int64() > remaining {
    return Err(ResponseCapacity)
  }
  let requests = []
  for key in @list.page_keys(page) {
    guard key != "." &&
      key != ".." &&
      @http.encode_async_query_component(key, limits.target_bytes)
      is Some(segment) &&
      @http.credential_query_target(
        definition.list.request.path + "/" + segment,
        detail.request_query[:],
        limits.target_bytes,
      )
      is Some(target) else {
      return Err(InvalidResponse)
    }
    requests.push(InstalledHttpSourceFollowup::{
      key,
      request: {
        operation: detail.request_operation,
        path: target.text(),
        body: b"",
      },
    })
  }
  Ok(
    Followups(
      FixedArray::from_array(requests),
      page.next_cursor.map_or(Done, cursor => Cursor(cursor)),
    ),
  )
}

///|
pub fn declared_http_list_issue(
  issue : @list.ListIssue,
) -> InstalledHttpSourceCodecIssue {
  match issue {
    BudgetExceeded => ResponseCapacity
    DuplicateKey(_) => DuplicateIdentity
    _ => InvalidResponse
  }
}
