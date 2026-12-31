///|
let bigquery_adopted_limit_fields : Array[String] = [
  "maxFields", "maxNameBytes", "maxSchemaBytes", "maxResults", "timeoutMs", "pollDelayMs",
  "maximumBytesBilled",
]

///|
fn bigquery_source_fields(
  profile : @local.InstalledHttpSourceProfile,
) -> Result[
  (@decode.ObjectView, String),
  @local.InstalledHttpSourceInstallationIssue,
] {
  guard profile.fields([
      "connectorId", "resource", "project", "dataset", "table", "location", "metadataPath",
      "queryAliases", "key",
    ])
    is Ok(fields) &&
    @local.installed_http_source_absolute_path(fields, "metadataPath")
    is Some(path) else {
    return Err(Profile)
  }
  Ok((fields, path))
}

///|
pub fn bigquery_source_selected_files(
  profile : @local.InstalledHttpSourceProfile,
) -> Result[Array[String], @local.InstalledHttpSourceInstallationIssue] {
  bigquery_source_fields(profile).map(value => [value.1])
}

///|
fn bigquery_job_operations(
  project_component : String,
) -> FixedArray[@local.InstalledHttpSourceOperation] {
  let project = "/bigquery/v2/projects/" + project_component
  let submit : @local.InstalledHttpSourceOperation = {
    name: bigquery_sql_read_operation,
    route: FixedPath(project + "/jobs", ExactPath),
    verb: JsonPost,
    metadata: NoMetadataAuthorization,
    request_headers: [("user-agent", "actql-bigquery/0.1")],
    response_headers: ["content-encoding"],
  }
  let observe = {
    ..submit,
    route: FixedPath(project + "/jobs", ChildPath),
    verb: @local.InstalledHttpSourceMethod::Get,
  }
  FixedArray::from_array([
    submit,
    observe,
    { ..observe, route: FixedPath(project + "/queries", ChildPath), },
  ])
}

///|
pub fn admit_bigquery_http_source(
  adoption : @local.InstalledHttpSourceAdoption,
  _ : @local.InstalledHttpSourceSiteRead,
) -> Result[
  @local.InstalledHttpSourceAdmission,
  @local.InstalledHttpSourceInstallationIssue,
] {
  let profile = adoption.profile
  let (fields, path) = match bigquery_source_fields(profile) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard @decode.nonempty_text_field(fields, "connectorId") is Some(connector_id) &&
    @decode.nonempty_text_field(fields, "resource") is Some(resource) &&
    @decode.nonempty_text_field(fields, "project") is Some(project) &&
    @decode.nonempty_text_field(fields, "dataset") is Some(dataset) &&
    @decode.nonempty_text_field(fields, "table") is Some(table) &&
    @decode.nonempty_text_field(fields, "location") is Some(location) &&
    adoption.files.get(path) is Some(file) &&
    @decode.closed_object(file.cursor, [
      "version", "connectorId", "resource", "project", "dataset", "table", "location",
      "apiOrigin", "body",
    ])
    is Ok(metadata) &&
    @decode.nonempty_text_field(metadata, "version") ==
    Some("actql-bigquery-read-metadata/0.1") &&
    @decode.nonempty_text_field(metadata, "connectorId") == Some(connector_id) &&
    @decode.nonempty_text_field(metadata, "resource") == Some(resource) &&
    @decode.nonempty_text_field(metadata, "project") == Some(project) &&
    @decode.nonempty_text_field(metadata, "dataset") == Some(dataset) &&
    @decode.nonempty_text_field(metadata, "table") == Some(table) &&
    @decode.nonempty_text_field(metadata, "location") == Some(location) &&
    @decode.nonempty_text_field(metadata, "apiOrigin") == Some(adoption.origin) &&
    @decode.nonempty_text_field(metadata, "body") is Some(encoded) else {
    return Err(Profile)
  }
  guard profile.dimensions is Some(size) &&
    profile.list_limits(bigquery_adopted_limit_fields) is Ok(limits) &&
    @local.installed_http_source_positive_int(limits, "maxFields")
    is Some(max_fields) &&
    @local.installed_http_source_positive_int(limits, "maxNameBytes")
    is Some(max_name_bytes) &&
    @local.installed_http_source_positive_int(limits, "maxSchemaBytes")
    is Some(max_schema_bytes) &&
    @local.installed_http_source_positive_int(limits, "maxIdentityBytes")
    is Some(max_job_bytes) &&
    @local.installed_http_source_positive_int(limits, "maxCursorBytes")
    is Some(max_page_token_bytes) &&
    @local.installed_http_source_positive_int(limits, "maxResults")
    is Some(max_results) &&
    size.rows >= size.page_size &&
    @decode.lookup(limits, "timeoutMs") is Some(raw_timeout) &&
    @decode.int32(raw_timeout) is Ok(timeout) &&
    timeout >= 0 &&
    @decode.lookup(limits, "pollDelayMs") is Some(raw_poll) &&
    @decode.int32(raw_poll) is Ok(poll) &&
    poll >= 0 &&
    @decode.nonempty_text_field(limits, "maximumBytesBilled")
    is Some(raw_maximum) &&
    @scalar.read_decimal_int64(raw_maximum) is Ok(maximum) &&
    maximum > 0L &&
    maximum.to_string() == raw_maximum &&
    size.request_bytes > 0 &&
    @local.installed_http_source_route_component(profile, project)
    is Ok(project_component) &&
    @local.installed_http_source_route_component(profile, location) is Ok(_) else {
    return Err(Limits)
  }
  let description_limits : @catalog.DescriptionLimits = {
    max_bytes: size.response_bytes,
    max_nodes: size.response_nodes,
    max_depth: size.response_depth,
    max_fields,
    max_name_bytes,
    max_schema_bytes,
  }
  let declaration_limits = @catalog.read_declaration_limits(
    size.declaration_bytes,
    size.declaration_nodes,
    size.response_depth,
    max_fields,
  )
  let key = match adoption.relation_key(fields, declaration_limits) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let key_facts_geometry = key.map_or((2, 1), key => (key.bytes, key.nodes))
  let wire = match
    adoption.decode_base64_body(encoded, description_limits.max_bytes, (
      bytes,
      units,
    ) => {
      @catalog.read_declaration_construction_capacity(
        bytes,
        units,
        project.length() + dataset.length() + table.length(),
        resource.length(),
        connector_id.length(),
        "bigquery/0.1".length(),
        description_limits,
        declaration_limits,
        key_facts_geometry~,
      )
    }) {
    Ok(value) => value
    Err(Capacity | BodyLimit) => return Err(Limits)
    Err(InvalidEncoding) => return Err(Profile)
  }
  guard @catalog.table_target(project, dataset, table, max_name_bytes)
    is Ok(target) &&
    @catalog.project_table_description(target, wire, description_limits)
    is Ok(description) else {
    return Err(Profile)
  }
  let columns = Array::makei(@catalog.description_column_count(description), index => {
    @catalog.column_name(
      @catalog.description_column(description, index).unwrap(),
    )
  })
  guard @catalog.prepare_read_projection(
      description, columns, description_limits,
    )
    is Ok(full) &&
    key.map_or(true, key => {
      key.matches_columns(name => {
        @catalog.read_projection_column_contract(full, name)
      })
    }) &&
    @catalog.generate_read_declaration(
      full,
      resource,
      connector_id,
      "bigquery/0.1",
      declaration_limits,
      key_facts=key.map(key => key.wire),
    )
    is Ok(declaration) else {
    return Err(Profile)
  }
  let query_limits : @catalog.QueryLimits = {
    description: description_limits,
    max_rows: size.page_size,
    max_total_rows: size.rows.to_int64(),
    max_value_nodes: size.value_nodes,
    max_value_text_bytes: size.value_text_bytes,
    max_job_bytes,
    max_page_token_bytes,
  }
  @local.admit_installed_projected_http_async_query(
    adoption,
    {
      catalog: AdoptedDeclaration(declaration),
      authentication: @http.rest_bearer_auth(),
      operations: bigquery_job_operations(project_component),
      quota_refusal: None,
      max_page_size: None,
    },
    selection => {
      guard selection.target_resource() == Some(resource) &&
        selection.columns() is Some(names) &&
        @catalog.prepare_read_projection(description, names, description_limits)
        is Ok(projection) &&
        @catalog.query_job_for_acquisition(
          project,
          location,
          selection.invocation_cid,
          max_job_bytes,
        )
        is Ok(job) else {
        return Err(InvalidResponse)
      }
      let contracts = []
      for index in 0..<names.length() {
        guard selection.column_contract(index) is Some(contract) else {
          return Err(InvalidResponse)
        }
        contracts.push(contract)
      }
      // The candidate is selected before any lease can submit a request. If
      // the physical schema or request extent cannot carry the proof, keep the
      // existing full reader and let Common execute Sort/Take.
      let ordered = match
        selection
        .prepare_ordered_query()
        .bind(candidate => {
          match candidate {
            Some(order) =>
              order.render(
                @catalog.read_projection_statement(projection),
                @catalog.bigquery_ordered_sql_dialect(projection),
                size.request_bytes,
              )
            None => Ok(None)
          }
        }) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      if ordered is Some(ordered) {
        let witness = @local.installed_http_order_witness_columns()
        if @local.installed_http_ordered_column_contracts(contracts)
          is Some(ordered_contracts) &&
          @catalog.bigquery_ordered_projection(
            projection,
            ordered.sql.projection,
            witness,
          )
          is Some(projected) &&
          @read.prepare_job_transport(
            projected,
            job,
            maximum,
            max_results,
            timeout,
            size.request_bytes,
          )
          is Ok(transport) {
          let geometry = witness.fold(init=0, (bytes, field) => {
            bytes + field.0.length() + 7
          })
          let limits = {
            ..query_limits,
            description: {
              ..description_limits,
              max_fields: Int64::min(
                2147483647L,
                description_limits.max_fields.to_int64() +
                witness.length().to_int64(),
              ).to_int(),
              max_name_bytes: Int64::min(
                2147483647L,
                description_limits.max_name_bytes.to_int64() +
                geometry.to_int64(),
              ).to_int(),
            },
          }
          return Ok(
            bigquery_installed_job_codec(
              transport,
              projected,
              job,
              ordered_contracts,
              limits,
              poll.to_int64(),
              ordered=Some(ordered),
            ),
          )
        }
      }
      guard selection.prepare_with_leading_filter(
          projection,
          (projection, expression) => {
            @catalog.prefilter_read_projection(
              projection,
              expression,
              size.request_bytes,
            )
          },
          projection => {
            @read.prepare_job_transport(
              projection,
              job,
              maximum,
              max_results,
              timeout,
              size.request_bytes,
            )
          },
        )
        is Ok((projection, transport)) else {
        return Err(InvalidResponse)
      }
      Ok(
        bigquery_installed_job_codec(
          transport,
          projection,
          job,
          contracts,
          query_limits,
          poll.to_int64(),
        ),
      )
    },
    metadata_limit_fields=bigquery_adopted_limit_fields,
  ).map(definition => {
    ..@local.installed_http_source_admission(definition),
    keyless_resource: Some(resource),
  })
}
