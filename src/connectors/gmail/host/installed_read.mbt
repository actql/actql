///|
fn gmail_read_codec(
  read : GmailReadProfile,
  path : String,
  wire : GmailSourceProjectionLimits,
  selected : @local.ClientInstalledOriginalSourceRead,
) -> Result[
  @local.InstalledHttpSourceCodec[@local.InstalledHttpSourceCodecIssue],
  @local.InstalledHttpSourceCodecIssue,
] {
  let names = match selected {
    OriginalQueryRead(_, _, acquisition, _) =>
      @rows.row_acquisition_columns(acquisition)
    OriginalWholeRead(_, _, acquisition, _) =>
      @rows.row_input_acquisition_columns(acquisition)
    SourceOccurrenceMismatch => return Err(InvalidResponse)
  }
  let columns = match read {
    Labels(_) => @catalog.gmail_label_list_column_names()
    Threads(_) => @catalog.gmail_thread_column_names()
  }
  let unique : Set[String] = Set([])
  for name in names {
    if !columns.contains(name) || unique.contains(name) {
      return Err(InvalidResponse)
    }
    unique.insert(name)
  }
  match read {
    Labels(limits) => Ok(gmail_labels_codec(path, names, limits, wire))
    Threads(list, detail, page_size) =>
      Ok(gmail_threads_codec(path, names, page_size, list, detail, wire))
  }
}

///|
pub fn admit_gmail_source_definition(
  profile : @decode.Cursor,
  site : @decode.Cursor,
) -> Result[
  @local.InstalledHttpSourceDefinition,
  @local.InstalledHttpSourceInstallationIssue,
] {
  let profile = match read_gmail_source_profile(profile) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let site = match read_gmail_source_site(site) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let read = profile.read
  let wire = profile.wire
  let metadata_responses = match read {
    Labels(_) => 0
    Threads(_) => profile.max_rows
  }
  let requests = profile.max_pages + metadata_responses
  let columns = match read {
    Labels(_) => @catalog.gmail_label_list_column_names().length()
    Threads(_) => @catalog.gmail_thread_column_names().length()
  }
  let (
    resource,
    resource_kind,
    max_bytes,
    max_nodes,
    max_depth,
    page_rows,
    page_size,
    cursor_bytes,
    identity_bytes,
    value_nodes,
    value_text,
  ) = match read {
    Labels(limits) =>
      (
        "labels",
        "gmail_labels",
        limits.max_bytes,
        limits.max_nodes,
        limits.max_depth,
        limits.max_rows,
        limits.max_rows,
        1,
        limits.max_value_text_bytes,
        limits.max_value_nodes,
        limits.max_value_text_bytes,
      )
    Threads(list, detail, page_size) =>
      (
        "threads",
        "gmail_threads",
        list.max_bytes,
        list.max_nodes,
        list.max_depth,
        1,
        page_size,
        list.max_token_bytes,
        list.max_id_bytes,
        detail.max_value_nodes,
        Int32::max(1, detail.max_value_text_bytes),
      )
  }
  let capacity_limits = [
    max_bytes,
    profile.total_response_bytes,
    max_nodes,
    max_depth,
    page_rows,
    profile.max_rows,
    requests,
    page_size,
    cursor_bytes,
    identity_bytes,
    wire.target_bytes,
    value_nodes,
    value_text,
    wire.wire_bytes,
    wire.wire_nodes,
    wire.wire_depth,
  ]
  let capacity = match read {
    Labels(_) =>
      @local.installed_json_source_reader_capacity(
        capacity_limits,
        columns,
        profile.max_secret_bytes,
      )
    Threads(_) =>
      @local.installed_json_followup_source_reader_capacity(
        capacity_limits,
        columns,
        profile.max_secret_bytes,
        Int32::min(page_size, profile.max_rows),
        0,
      )
  }
  guard @local.installed_json_source_reader_profile(
      metadata_responses,
      site.origin.length(),
    )
    is Some(policy) &&
    capacity_limits.iter().zip(policy.iter()).all(pair => pair.0 <= pair.1) &&
    columns <= policy[16] &&
    profile.max_declaration_bytes <= policy[20] &&
    profile.max_declaration_nodes <= policy[21] &&
    profile.max_secret_bytes <= policy[22] &&
    profile.max_secret_bytes <= @local.installed_source_reader_policy()[0] &&
    capacity is Some(capacity) &&
    @http.encode_async_query_component(profile.mailbox, wire.target_bytes)
    is Some(mailbox) else {
    return Err(Limits)
  }
  let schema = match read {
    Labels(_) =>
      @catalog.gmail_label_list_schema_wire(
        profile.max_declaration_bytes,
        profile.max_declaration_nodes,
        max_depth,
      ).to_option()
    Threads(_) =>
      @catalog.gmail_thread_schema_wire(
        profile.max_declaration_bytes,
        profile.max_declaration_nodes,
        max_depth,
      ).to_option()
  }
  guard schema is Some(schema_wire) else { return Err(Profile) }
  let facts_wire = match read {
    Labels(_) => @catalog.gmail_label_list_facts_wire()
    Threads(_) => @catalog.gmail_thread_facts_wire()
  }
  guard @rows.generate_relation_row_declaration(
      profile.connector_id,
      "gmail",
      "gmail/0.1",
      [
        {
          resource,
          resource_kind,
          schema_wire,
          schema_cid: "sha256:" + @sha.hex(@utf8.encode(schema_wire)),
          request_schema_wire: None,
          facts_wire: Some(facts_wire),
          acquisition_wire: None,
        },
      ],
      {
        max_bytes: profile.max_declaration_bytes,
        max_nodes: profile.max_declaration_nodes,
        max_depth,
        max_views: 1,
        max_fields: columns,
      },
    )
    is Ok(declaration) else {
    return Err(Profile)
  }
  let input_limits = @local.installed_row_input_policy(
    profile.max_rows,
    max_bytes,
    max_nodes,
    max_depth,
    page_rows,
  )
  let path = "/gmail/v1/users/\{mailbox}/\{resource}"
  let operations : FixedArray[@local.InstalledHttpSourceOperation] = match
    read {
    Labels(_) =>
      [
        {
          name: label_list_operation,
          path,
          route: ExactPath,
          verb: Get,
          max_responses: 1,
        },
      ]
    Threads(_) =>
      [
        {
          name: thread_list_operation,
          path,
          route: ExactPath,
          verb: Get,
          max_responses: profile.max_pages,
        },
        {
          name: thread_read_operation,
          path,
          route: ChildPath,
          verb: Get,
          max_responses: profile.max_rows,
        },
      ]
  }
  Ok({
    site: site.credential,
    origin: site.origin,
    ca_path: site.ca_path,
    public_key_path: site.public_key_path,
    secret_path: site.secret_path,
    connection: "gmail:" + profile.connector_id,
    registration: "gmail",
    revision: "gmail/0.1",
    profile_site_path: profile.site_path,
    account_wire: profile.account,
    declaration,
    capacity,
    input_limits,
    bounds: {
      page: input_limits.page,
      max_rows: profile.max_rows,
      max_pages: profile.max_pages,
      max_responses: requests,
      transfer_bytes: profile.total_response_bytes.to_int64(),
      execution_bytes: max_bytes.to_int64(),
    },
    max_secret_bytes: profile.max_secret_bytes,
    max_ca_bytes: profile.max_ca_bytes,
    operations,
    codec: selected => gmail_read_codec(read, path, wire, selected),
  })
}
