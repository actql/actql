///|
pub let gcs_source_profile_version : String = "actql-installed-gcs-source/0.1"

///|
pub let gcs_source_origin : String = "https://storage.googleapis.com"

///|
fn gcs_source_limits(
  profile : @local.InstalledHttpSourceProfile,
) -> Result[GcsSourceReadLimits, @local.InstalledHttpSourceInstallationIssue] {
  let fields = profile.limits([
    "maxListingItems", "maxExaminedItems", "maxPages", "maxAttempts", "maxListingBytes",
    "maxDurationMs", "maxPathBytes", "maxPageBytes", "maxPageItems", "maxRequestBytes",
    "maxContentBytes",
  ])
  guard fields is Ok(fields) else { return Err(Limits) }
  let integer = field => {
    @decode.lookup(fields, field).bind(value => @decode.int32(value).to_option())
  }
  let positive = field => integer(field).filter(value => value > 0)
  guard positive("maxListingItems") is Some(listing_items) &&
    positive("maxExaminedItems") is Some(examined_items) &&
    listing_items <= examined_items &&
    positive("maxPages") is Some(pages) &&
    pages >= 2 &&
    positive("maxAttempts") is Some(attempts) &&
    attempts >= pages &&
    positive("maxListingBytes") is Some(listing_bytes) &&
    positive("maxDurationMs") is Some(duration_ms) &&
    positive("maxPathBytes") is Some(path_bytes) &&
    path_bytes <= 1024 &&
    positive("maxPageBytes") is Some(page_bytes) &&
    page_bytes <= 1073741823 &&
    positive("maxPageItems") is Some(page_items) &&
    page_items <= 1000 &&
    positive("maxRequestBytes") is Some(request_bytes) &&
    integer("maxContentBytes") is Some(content_bytes) &&
    content_bytes >= 0 &&
    content_bytes <= page_bytes else {
    return Err(Limits)
  }
  Ok({
    listing_items,
    examined_items,
    pages,
    attempts,
    listing_bytes,
    duration_ms,
    path_bytes,
    page_bytes,
    page_items,
    request_bytes,
    content_bytes,
  })
}

///|
fn gcs_adopted_source_scope(
  profile : @local.InstalledHttpSourceProfile,
) -> Result[GcsSourceScope, @local.InstalledHttpSourceInstallationIssue] {
  guard profile.fields([
      "connectorId", "project", "bucket", "prefix", "mediaType", "queryAliases",
    ])
    is Ok(fields) else {
    return Err(Profile)
  }
  let text = name => {
    @decode.lookup(fields, name).bind(value => @decode.text(value).to_option())
  }
  guard text("connectorId") is Some(connector) &&
    gcs_effect_token(connector, 128) &&
    text("project") is Some(project) &&
    gcs_effect_token(project, 128) &&
    text("bucket") is Some(bucket) &&
    gcs_effect_token(bucket, 222) &&
    text("prefix") is Some(prefix) &&
    @scalar.admit_utf8_length(prefix, 1024) is Ok(_) &&
    text("mediaType") is Some(media_type) &&
    !media_type.contains(";") &&
    !media_type.contains(" ") &&
    !media_type.contains("\t") &&
    @contract.admit_content_media_type_descriptor(media_type, 1024) is Ok(_) else {
    return Err(Profile)
  }
  Ok({ connector, project, bucket, prefix, media_type, })
}

///|
fn gcs_source_file_reference_valid(
  catalog : GcsAdoptedReadCatalog,
  wire : String,
) -> Bool {
  guard wire.length() <= 4096 else { return false }
  let value = @json.parse(wire) catch { _ => return false }
  guard value is Object(fields) else { return false }
  fields.length() == 8 &&
  fields.get("$actql_ref") == Some(Json("resource")) &&
  fields.get("version") == Some(Json("actql-resource-ref/0.1")) &&
  fields.get("provider_namespace") == Some(Json("gcs")) &&
  fields.get("resource_kind") == Some(Json("file")) &&
  fields.get("boundary_cid") == Some(Json(catalog.catalog_cid)) &&
  fields.get("authority_scope_cid") == Some(Json(catalog.scope_cid)) &&
  fields.get("provider_identity_cid") == Some(Json(catalog.provider_cid)) &&
  fields.get("identity_cid") is Some(String(identity)) &&
  mutation_cid(identity)
}

///|
fn gcs_keyed_http_codec(
  catalog : GcsAdoptedReadCatalog,
  limits : GcsSourceReadLimits,
  list_path : String,
) -> @local.InstalledHttpKeyedContent {
  let response_headers = [
    "content-encoding", "content-range", "x-goog-generation", "x-goog-metageneration",
  ]
  {
    resource: "contents",
    operation: {
      name: "gcs:file:read",
      route: FixedPath(list_path, ChildPath),
      verb: Get,
      metadata: SelectedMetadataResource,
      request_headers: [("accept-encoding", "identity"), ("range", "")],
      response_headers,
    },
    duration_ms: limits.duration_ms,
    verify_reference: wire => gcs_source_file_reference_valid(catalog, wire),
    prepare: (key, path) => {
      guard catalog.check_file_locator(key, path) &&
        prepare_gcs_versioned_content_target(
          catalog.scope.bucket,
          catalog.scope.prefix,
          path,
          key.version,
          limits.request_bytes,
        )
        is Some(target) &&
        target.metadata_request(limits.page_bytes) is Some(request) else {
        return Err(IdentityMismatch)
      }
      Ok({
        request,
        accept: receipt => {
          guard target.admit_metadata_response(
              receipt,
              limits.content_bytes.to_int64(),
              gcs_source_object_limits(limits),
            )
            is Ok(metadata) &&
            metadata.media_type == catalog.scope.media_type &&
            target.media_request(metadata) is Some(request) else {
            return Err(InvalidResponse)
          }
          Ok({
            request,
            accept: async fn(receipt, charge, current, yield_turn) noraise {
              guard metadata.check_media_response(receipt) is Ok(_) else {
                return Err(InvalidResponse)
              }
              verify_gcs_stored_content(
                metadata,
                receipt.response.body,
                charge,
                current,
                yield_turn,
              )
              .map_err(_ => {
                @local.InstalledHttpSourceCodecIssue::InvalidResponse
              })
              .map(digest => {
                name: metadata.object_name,
                media_type: metadata.media_type,
                digest,
              })
            },
          })
        },
      })
    },
  }
}

///|
fn gcs_source_object_limits(
  limits : GcsSourceReadLimits,
) -> ObjectMetadataLimits {
  {
    max_bytes: limits.page_bytes,
    max_nodes: limits.page_bytes,
    max_depth: 64,
    max_metadata_entries: limits.page_bytes,
  }
}

///|
fn gcs_source_list_response(
  catalog : GcsAdoptedReadCatalog,
  limits : GcsSourceReadLimits,
  prefix : String,
  is_objects : Bool,
  reply : @local.InstalledHttpSourceAcceptedReply,
  remaining : Int64,
) -> Result[
  @local.InstalledHttpSourceConsumed,
  @local.InstalledHttpSourceCodecIssue,
] {
  let status = reply.receipt.response
  guard status.headers.all(header => {
    header.0 != "content-encoding" || header.1 == "identity"
  }) else {
    return Err(InvalidResponse)
  }
  let object_limits = gcs_source_object_limits(limits)
  if !is_objects {
    guard metadata_cursor(status.body, object_limits) is Ok(original) &&
      admit_gcs_file_listing_page(
        original,
        catalog.scope.bucket,
        prefix,
        limits.page_items,
        path => catalog.file_reference(path),
      )
      is Ok(projected) else {
      return Err(InvalidResponse)
    }
    return Ok(@local.installed_http_source_consumed(FileListing(projected)))
  }
  let page_size = remaining.min(limits.page_items.to_int64()).to_int()
  guard admit_object_metadata_page(
      status.body,
      catalog.scope.bucket,
      prefix,
      page_size,
      object_limits,
    )
    is Ok(page) else {
    return Err(InvalidResponse)
  }
  let rows = []
  let keys = []
  for index in 0..<object_metadata_page_count(page) {
    guard object_metadata_page_at(page, index) is Some(item) &&
      object_metadata_source_row(item) is Ok(row) &&
      catalog.file_reference(item.name) is Some(reference) else {
      return Err(InvalidResponse)
    }
    row["resource"] = reference
    rows.push(Json::object(row))
    keys.push(item.name)
  }
  let rows_wire = Json::array(rows).stringify()
  guard @scalar.admit_utf8_length(rows_wire, limits.page_bytes) is Ok(_) else {
    return Err(ResponseCapacity)
  }
  Ok({
    observed_rows: rows.length(),
    projection: Rows({
      rows_wire,
      row_count: rows.length(),
      row_keys: Some(keys),
      position: page.next_token
      .map(value => @local.InstalledHttpSourcePosition::Cursor(value))
      .unwrap_or(Done),
    }),
  })
}

///|
pub fn admit_gcs_registered_http_source(
  adoption : @local.InstalledHttpSourceAdoption,
  original : @local.InstalledHttpSourceSiteRead,
) -> Result[
  @local.InstalledHttpSourceAdmission,
  @local.InstalledHttpSourceInstallationIssue,
] {
  guard adoption.origin == gcs_source_origin &&
    original.site.secret is Environment(_) else {
    return Err(Site)
  }
  guard gcs_adopted_source_scope(adoption.profile) is Ok(scope) else {
    return Err(Profile)
  }
  let limits = match gcs_source_limits(adoption.profile) {
    Ok(limits) => limits
    Err(issue) => return Err(issue)
  }
  guard restore_gcs_read_catalog(scope, limits, true, adoption.fund)
    is Some(catalog) &&
    @http.encode_async_query_component(scope.bucket, limits.request_bytes)
    is Some(bucket) &&
    @local.installed_json_source_reader_policy(0, adoption.origin.length())
    is Some(policy) else {
    return Err(Profile)
  }
  let list_path = "/storage/v1/b/" + bucket + "/o"
  let media_text = Int64::min(1024L, limits.page_bytes.to_int64())
  let count = limits.listing_items.to_int64()
  guard @local.installed_http_listing_report_capacity(
      count,
      (count * (20L + media_text)).min(limits.listing_bytes.to_int64()),
      media_text,
    )
    is Some(report) else {
    return Err(Limits)
  }
  let policy_limits = policy.limits
  let limits_for_json = {
    ..policy_limits,
    response_bytes: limits.page_bytes,
    total_response_bytes: limits.listing_bytes.to_int64(),
    page_rows: limits.page_items,
    page_size: limits.page_items,
    max_rows: limits.listing_items,
    quoted_responses: limits.attempts,
  }
  guard policy.capacity({
      limits: limits_for_json,
      columns: 12,
      declaration_bytes: policy.declaration_bytes,
      declaration_nodes: policy.declaration_nodes,
      followups: None,
    })
    is Ok(capacity) else {
    return Err(Limits)
  }
  let definition : @local.InstalledHttpSourceDefinition = {
    connector_id: scope.connector,
    authentication: @http.rest_bearer_auth(),
    declaration: catalog.declaration,
    capacity,
    operations: [
      {
        name: "gcs:file:list",
        route: FixedPath(list_path, ExactPath),
        verb: Get,
        metadata: NoMetadataAuthorization,
        request_headers: [("accept-encoding", "identity")],
        response_headers: ["content-encoding"],
      },
    ],
    codec: selection => {
      guard selection.target_resource() is Some("files" | "objects" as resource) else {
        return Err(InvalidResponse)
      }
      let objects = resource == "objects"
      let prefix = if objects {
        guard selection.request_wire() is Some(wire) &&
          object_listing_prefix(
            scope.prefix,
            @utf8.encode(wire),
            gcs_source_object_limits(limits),
          )
          is Ok(prefix) else {
          return Err(InvalidResponse)
        }
        prefix
      } else {
        scope.prefix
      }
      Ok({
        request: (cursor, remaining) => {
          let size = if objects {
            remaining.min(limits.page_items.to_int64()).to_int()
          } else {
            limits.page_items
          }
          guard @http.credential_query_target(
              list_path,
              gcs_listing_query(prefix, size, cursor)[:],
              limits.request_bytes,
            )
            is Some(target) else {
            return Err(InvalidResponse)
          }
          Ok(
            Some({ operation: "gcs:file:list", path: target.text(), body: b"", }),
          )
        },
        consume: (_, accepted, remaining) => {
          gcs_source_list_response(
            catalog, limits, prefix, objects, accepted, remaining,
          )
        },
        response_capacity: None,
        quota_refusal: None,
        retire: None,
      })
    },
  }
  Ok({
    ..@local.installed_http_source_admission(definition),
    published_catalog_cid: catalog.catalog_cid,
    keyed_content: Some(gcs_keyed_http_codec(catalog, limits, list_path)),
    collection: Some((installation, fund) => {
      catalog
      .prepare_upload_collection(installation, fund)
      .map(original => @local.AdoptedStoreCommandDeclaration::{
        target_ref: "connector://" + scope.connector + "/objects",
        mapping_ref: "mapping:" + scope.connector + ".gcs.objects.upload.v1",
        command_ref: "command:" + scope.connector + ".gcs.upload.v1",
        mapping_member_cid: collection_cid(original.mapping),
        catalog_member_cid: collection_cid(original.catalog),
        resource_kind: "file_collection",
        resource_wire: object_collection_resource_json(original.binding),
      })
    }),
    listing: Some(("files", report)),
    read_settings: Some(
      (
        {
          response_bytes: limits.page_bytes,
          response_nodes: limits.page_bytes,
          response_depth: 64,
          total_response_bytes: limits.listing_bytes.to_int64(),
          rows: limits.listing_items,
          pages: limits.pages,
          requests: limits.attempts,
          page_size: limits.page_items,
          request_bytes: limits.request_bytes,
          value_nodes: policy_limits.value_nodes,
          value_text_bytes: policy_limits.value_text_bytes,
          declaration_bytes: policy.declaration_bytes,
          declaration_nodes: policy.declaration_nodes,
        },
        policy.secret_bytes,
      ),
    ),
  })
}
