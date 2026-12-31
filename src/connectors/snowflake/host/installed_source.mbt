///|
let snowflake_adopted_limit_fields : Array[String] = [
  "maxColumns", "maxNameBytes", "maxDescriptionBytes", "maxPartitions", "maxContractPairs",
  "timeoutSeconds", "pollDelayMs",
]

///|
fn snowflake_source_fields(
  profile : @local.InstalledHttpSourceProfile,
) -> Result[
  (@decode.ObjectView, String),
  @local.InstalledHttpSourceInstallationIssue,
] {
  guard profile.fields([
      "connectorId", "resource", "database", "schema", "table", "metadataPath", "queryAliases",
      "key",
    ])
    is Ok(fields) &&
    @local.installed_http_source_absolute_path(fields, "metadataPath")
    is Some(path) else {
    return Err(Profile)
  }
  Ok((fields, path))
}

///|
pub fn snowflake_source_selected_files(
  profile : @local.InstalledHttpSourceProfile,
) -> Result[Array[String], @local.InstalledHttpSourceInstallationIssue] {
  snowflake_source_fields(profile).map(value => [value.1])
}

///|
fn snowflake_statement_operations(
  authentication : String,
) -> FixedArray[@local.InstalledHttpSourceOperation] {
  let submit : @local.InstalledHttpSourceOperation = {
    name: snowflake_sql_read_operation,
    route: FixedPath(@read.statement_collection_path, ExactPath),
    verb: JsonPost,
    metadata: NoMetadataAuthorization,
    request_headers: [
      ("user-agent", "actql-snowflake/0.1"),
      ("x-snowflake-authorization-token-type", authentication),
    ],
    response_headers: ["content-encoding"],
  }
  [
    submit,
    {
      ..submit,
      route: FixedPath(@read.statement_collection_path, ChildPath),
      verb: Get,
    },
  ]
}

///|
pub fn admit_snowflake_http_source(
  adoption : @local.InstalledHttpSourceAdoption,
  site : @local.InstalledHttpSourceSiteRead,
) -> Result[
  @local.InstalledHttpSourceAdmission,
  @local.InstalledHttpSourceInstallationIssue,
] {
  let profile = adoption.profile
  let (fields, path) = match snowflake_source_fields(profile) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let site_text = name => {
    adoption.site_fields
    .get(name)
    .bind(value => @decode.text(value).to_option())
  }
  guard site_text("warehouse") is Some(warehouse) &&
    site_text("role") is Some(role) &&
    !warehouse.is_empty() &&
    !warehouse.contains("\u0000") &&
    !role.is_empty() &&
    !role.contains("\u0000") &&
    site_text("authenticationType") is Some(authentication) else {
    return Err(Site)
  }
  let key_pair = match
    (authentication, site.site.secret, adoption.site_fields.get("keyPair")) {
    ("OAUTH" | "KEYPAIR_JWT", Environment(_), None) => None
    ("KEYPAIR_JWT", Resolver, Some(original)) => {
      guard snowflake_adopted_key_pair(original) is Some(selected) else {
        return Err(Site)
      }
      Some(selected)
    }
    _ => return Err(Site)
  }
  guard @decode.nonempty_text_field(fields, "connectorId") is Some(connector_id) &&
    @decode.nonempty_text_field(fields, "resource") is Some(resource) &&
    @decode.nonempty_text_field(fields, "database") is Some(database) &&
    @decode.nonempty_text_field(fields, "schema") is Some(schema) &&
    @decode.nonempty_text_field(fields, "table") is Some(table) &&
    adoption.files.get(path) is Some(file) &&
    @decode.closed_object(file.cursor, [
      "version", "connectorId", "resource", "database", "schema", "table", "apiOrigin",
      "bodies",
    ])
    is Ok(metadata) &&
    @decode.nonempty_text_field(metadata, "version") ==
    Some("actql-snowflake-read-metadata/0.1") &&
    @decode.nonempty_text_field(metadata, "apiOrigin") == Some(adoption.origin) &&
    ["connectorId", "resource", "database", "schema", "table"].all(name => {
      @decode.nonempty_text_field(metadata, name) ==
      @decode.nonempty_text_field(fields, name)
    }) &&
    @decode.lookup(metadata, "bodies") is Some(bodies) &&
    @decode.array_length(bodies) is Some(count) &&
    count > 0 else {
    return Err(Profile)
  }
  let positive = @local.installed_http_source_positive_int
  guard profile.dimensions is Some(size) &&
    profile.list_limits(snowflake_adopted_limit_fields) is Ok(limits) &&
    positive(limits, "maxColumns") is Some(max_columns) &&
    positive(limits, "maxNameBytes") is Some(max_name_bytes) &&
    positive(limits, "maxDescriptionBytes") is Some(max_description_bytes) &&
    positive(limits, "maxPartitions") is Some(max_partitions) &&
    positive(limits, "maxIdentityBytes") is Some(max_handle) &&
    positive(limits, "maxContractPairs") is Some(max_contract_pairs) &&
    positive(limits, "timeoutSeconds") is Some(timeout) &&
    @decode.lookup(limits, "pollDelayMs") is Some(raw_poll) &&
    @decode.int32(raw_poll) is Ok(poll_delay) &&
    poll_delay >= 0 &&
    size.request_bytes > 0 &&
    count <= max_partitions else {
    return Err(Limits)
  }
  let response : @catalog.ResponseLimits = {
    max_bytes: size.response_bytes,
    max_nodes: size.response_nodes,
    max_depth: size.response_depth,
    max_columns,
    max_name_units: max_name_bytes,
    max_handle_units: max_handle,
    max_partitions,
    max_rows: size.page_size,
    max_total_rows: size.rows.to_int64(),
  }
  let description_limits : @description.DescriptionLimits = {
    max_columns,
    max_name_bytes,
    max_schema_bytes: max_description_bytes,
    max_nodes: size.response_nodes,
    max_depth: size.response_depth,
  }
  let declaration_limits = @description.read_declaration_limits(
    size.declaration_bytes,
    size.declaration_nodes,
    size.response_depth,
    max_columns,
  )
  let encoded = []
  for index in 0..<count {
    guard @decode.element_at(bodies, index) is Some(body) &&
      @decode.text(body) is Ok(body) else {
      return Err(Profile)
    }
    encoded.push(body)
  }
  let key = match adoption.relation_key(fields, declaration_limits) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let key_facts_geometry = key.map_or((2, 1), key => (key.bytes, key.nodes))
  let wire = match
    adoption.decode_base64_bodies(encoded, response.max_bytes, (sizes, units) => {
      @description.read_declaration_construction_capacity(
        sizes,
        units,
        database.length() + schema.length() + table.length(),
        resource.length(),
        connector_id.length(),
        "snowflake/0.1".length(),
        response,
        description_limits,
        declaration_limits,
        key_facts_geometry~,
        declared_key=key is Some(_),
      )
    }) {
    Ok(value) => value
    Err(Capacity | BodyLimit) => return Err(Limits)
    Err(InvalidEncoding) => return Err(Profile)
  }
  guard @description.table_target(database, schema, table, max_name_bytes)
    is Ok(target) &&
    @description.project_table_description_bodies(
      target, wire, response, description_limits,
    )
    is Ok(description) else {
    return Err(Profile)
  }
  let all_columns = Array::makei(
    @description.description_column_count(description),
    index => @description.description_column_name(description, index).unwrap(),
  )
  guard @description.prepare_read_projection(
      description, all_columns, description_limits,
    )
    is Ok(full) &&
    key.map_or(true, key => {
      key.matches_columns(name => {
        @description.read_projection_column_contract(full, name)
      })
    }) &&
    @description.generate_read_declaration(
      full,
      resource,
      connector_id,
      "snowflake/0.1",
      declaration_limits,
      key_facts=key.map(key => key.wire),
    )
    is Ok(declaration) else {
    return Err(Profile)
  }
  @local.admit_installed_projected_http_async_query(
    adoption,
    {
      catalog: AdoptedDeclaration(declaration),
      authentication: @http.rest_bearer_auth(),
      operations: snowflake_statement_operations(authentication),
      quota_refusal: None,
      max_page_size: None,
    },
    selection => {
      guard selection.target_resource() == Some(resource) &&
        selection.columns() is Some(names) &&
        @description.prepare_read_projection(
          description, names, description_limits,
        )
        is Ok(projection) else {
        return Err(InvalidResponse)
      }
      let request_id = @read.statement_request_id_for_invocation(
        selection.invocation_cid,
      )
      let contracts = []
      for index, name in names {
        guard selection.column_contract(index) is Some(contract) else {
          return Err(InvalidResponse)
        }
        contracts.push((name, contract))
      }
      let ordered = match
        selection
        .prepare_ordered_query()
        .bind(candidate => {
          match candidate {
            Some(order) =>
              order.render(
                @description.read_projection_statement(projection),
                @description.snowflake_ordered_sql_dialect(projection),
                size.request_bytes,
              )
            None => Ok(None)
          }
        }) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      if ordered is Some(ordered) {
        let witness = @local.installed_http_order_witness_columns(
          number=@contract.decimal_contract(19, 0, nullable=false).unwrap(),
        )
        if @local.installed_http_ordered_column_contracts(
            contracts.map(field => field.1),
            witness~,
          )
          is Some(ordered_contracts) &&
          @description.snowflake_ordered_projection(
            projection,
            ordered.sql.projection,
          )
          is Some(projected) &&
          @read.prepare_statement_request_material(
            projected,
            index => selection.column_contract(index),
            request_id,
            warehouse,
            role,
            timeout,
            size.request_bytes,
          )
          is Ok(request) {
          let names = names + witness.map(field => field.0)
          let limits = {
            ..response,
            max_columns: Int32::max(response.max_columns, names.length()),
            max_name_units: witness.fold(init=response.max_name_units, (
              max,
              field,
            ) => Int32::max(max, field.0.length())),
          }
          return Ok(
            snowflake_statement_codec(
              request,
              names.mapi((index, name) => (name, ordered_contracts[index])),
              limits,
              max_contract_pairs,
              poll_delay.to_int64(),
              ordered=Some(ordered),
            ),
          )
        }
      }
      guard selection.prepare_with_leading_filter(
          projection,
          (projection, expression) => {
            @description.prefilter_read_projection(
              projection,
              expression,
              size.request_bytes,
            )
          },
          projection => {
            @read.prepare_statement_request_material(
              projection,
              index => selection.column_contract(index),
              request_id,
              warehouse,
              role,
              timeout,
              size.request_bytes,
            )
          },
        )
        is Ok((_, request)) else {
        return Err(InvalidResponse)
      }
      Ok(
        snowflake_statement_codec(
          request,
          contracts,
          response,
          max_contract_pairs,
          poll_delay.to_int64(),
        ),
      )
    },
    metadata_limit_fields=snowflake_adopted_limit_fields,
  ).map(definition => {
    ..@local.installed_http_source_admission(definition),
    key_pair,
    keyless_resource: Some(resource),
  })
}
