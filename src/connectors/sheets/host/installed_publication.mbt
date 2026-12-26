///|
pub fn publish_installed_sheets_profile(
  input : @local.InstalledHttpProfilePublicationInput,
) -> Result[@local.InstalledHttpProfilePublication, String] {
  let origin = input.site.origin
  let limits : @catalog.Limits = {
    max_bytes: 2000000,
    max_nodes: 200000,
    max_depth: 32,
    max_cells: 6400,
  }
  guard origin.strip_prefix("https://") is Some(authority) &&
    @catalog.admit_sheets_publication_site(input.site_fields, limits)
    is Some(site) else {
    return Err("InvalidInstalledPublicationSite")
  }
  let rows = site.range.end_row - site.range.start_row
  let sources = if input.effect {
    guard rows <= 100 &&
      @decode.lookup_original_field(input.profile, "sources").bind(
        installed_sheets_append_sources,
      )
      is Some(sources) else {
      return Err("InvalidInstalledEffectProfile")
    }
    Some(sources)
  } else {
    let profile = @local.installed_http_source_profile(
      input.profile,
      origin_units=origin.length(),
    )
    guard sheets_source_profile(profile) is Ok((_, _, None)) &&
      profile.dimensions is Some(size) &&
      rows <= Int32::min(size.rows, size.page_size) else {
      return Err("InvalidInstalledSourceProfile")
    }
    None
  }
  guard @local.restore_installed_primitive_row_declaration(
      input.connector_id,
      "sheets",
      "sheets/0.1",
      site.views(false).stringify(),
      None,
      (_, _) => true,
    )
    is Ok(declaration) else {
    return Err("InstalledSourcePublicationUnavailable")
  }
  let publication = site.with_catalog(declaration.catalog_cid)
  let (mappings, summaries) = if sources is Some(sources) {
    guard prepare_installed_sheets_append_mapping(
        publication,
        declaration,
        sources,
        (_, _) => true,
      )
      is Ok(mapping) else {
      return Err("RowSourceMappingInvalidSpecification")
    }
    let summaries : Array[Json] = [
      {
        "resource": Json(mapping.resource),
        "kind": "create",
        "target": Json(
          "connector://" + input.connector_id + "/" + mapping.resource,
        ),
        "mappingRef": Json(mapping.mapping_ref),
        "mappingCid": Json(mapping.mapping_cid),
      },
    ]
    ([mapping.body], summaries)
  } else {
    ([], [])
  }
  let (verb, path, headers) = @catalog.range_target_http_read(
    site.spreadsheet_id,
  )
  Ok({
    connection: "sheets:" + authority.to_owned() + "/" + site.spreadsheet_id,
    revision: "sheets/0.1",
    command: None,
    max_retained_response_bytes: limits.max_bytes.to_int64(),
    reads: [
      {
        resource: "rows",
        request: {
          operation: "sheets:grid:read",
          verb,
          path,
          headers: [("accept", "application/json"), ..headers],
          response_headers: [],
          body: b"",
          max_request_bytes: 0,
          max_response_bytes: limits.max_bytes,
        },
      },
    ],
    observe: (_, receipts) => {
      guard receipts is [receipt] &&
        receipt.response.accepted &&
        receipt.response.status >= 200 &&
        receipt.response.status < 300 &&
        @catalog.check_target(
          receipt.response.body,
          site.spreadsheet_id,
          site.range,
          site.append_sheet_id,
          site.columns,
          limits,
        )
        is Ok(_) &&
        publication.seal(input.connector_id, origin, limits)
        is Some((document, original)) &&
        document is Object(fields) else {
        return Err("SheetsTargetUnverified")
      }
      // The bytes selected for adoption are the existing publication record.
      // The caller also needs the Mapping summary returned by publishEffect.
      if input.effect {
        fields["mappings"] = Json::array(summaries)
      }
      Ok({
        declaration,
        mappings,
        seal: _ => Ok({ original: @utf8.encode(original), document, }),
      })
    },
  })
}
