///|
pub fn publish_installed_sheets_profile(
  input : @local.InstalledHttpProfilePublicationInput,
) -> Result[@local.InstalledHttpProfilePublication, String] {
  let origin = input.site.origin
  let limits = sheets_range_original_limits()
  guard origin.strip_prefix("https://") is Some(authority) &&
    @catalog.admit_sheets_publication_site(input.site_fields, limits)
    is Some(site) else {
    return Err("InvalidInstalledPublicationSite")
  }
  let rows = site.range.end_row - site.range.start_row
  let (sources, range_choice) = if input.effect {
    let sources = @decode.lookup_original_field(input.profile, "sources")
    let range = @decode.lookup_original_field(input.profile, "rangeCommand")
    guard rows <= 100 else { return Err("InvalidInstalledEffectProfile") }
    match (sources, range) {
      (Some(value), None) if installed_sheets_append_sources(value)
        is Some(sources) => (Some(sources), None)
      (None, Some(value)) if sheets_range_profile_choice(value) is Some(clear) =>
        (None, Some(clear))
      _ => return Err("InvalidInstalledEffectProfile")
    }
  } else {
    let profile = @local.installed_http_source_profile(
      input.profile,
      origin_units=origin.length(),
    )
    guard sheets_source_profile(profile) is Ok((_, _, range_choice)) &&
      profile.dimensions is Some(size) &&
      rows <= Int32::min(size.rows, size.page_size) else {
      return Err("InvalidInstalledSourceProfile")
    }
    (None, range_choice)
  }
  let (declaration, commands) = if range_choice is Some(clear) {
    guard sheets_range_effect_declaration(
        site.with_catalog(""),
        input.connector_id,
        origin,
        clear,
        limits,
        (_, _) => true,
      )
      is Ok((declaration, command)) else {
      return Err("InstalledSourcePublicationUnavailable")
    }
    let summary : Json = {
      "resource": Json(command.resource),
      "commandRef": Json(command.mapping_ref),
      "commandCid": Json(command.mapping_cid),
    }
    (declaration, [summary])
  } else {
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
    (declaration, [])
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
        resource: if range_choice is Some(_) {
          "range_target"
        } else {
          "rows"
        },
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
          if range_choice is Some(_) {
            site.range.sheet_id
          } else {
            site.append_sheet_id
          },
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
      if !input.effect {
        let (schemas, capabilities) = @local.row_declaration_evidence_members(
          declaration,
        ) catch {
          _ => return Err("InstalledSourcePublicationUnavailable")
        }
        fields["declared"] = {
          "catalog_cid": Json(declaration.catalog_cid),
          "catalog": Json(declaration.catalog),
          "source_views": Json::array(declaration.view_bodies.map(Json::string)),
          "contracts": Json::array(declaration.contracts.map(Json::string)),
          "manifest_entry": Json(declaration.manifest_entry),
          "evidence_schemas": Json::array(schemas.map(Json::string)),
          "evidence_capabilities": Json::array(capabilities.map(Json::string)),
        }
      } else if commands.is_empty() {
        fields["mappings"] = Json::array(summaries)
      } else {
        fields["commands"] = Json::array(commands)
      }
      Ok({
        declaration,
        mappings,
        seal: environment => {
          if environment is Some(cid) {
            fields["environmentCid"] = Json(cid)
          }
          Ok({ original: @utf8.encode(original), document, })
        },
      })
    },
  })
}
