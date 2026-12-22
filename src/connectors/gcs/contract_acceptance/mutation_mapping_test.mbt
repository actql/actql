///|
fn mutation_original_declaration(
  listing_scope : String?,
) -> @row.RowDeclaration raise {
  // Same objects field types as the ordinary GCS declaration, issued here by
  // its actual Common declaration Owner. No provider/credential I/O is used.
  let text : Json = { "type": "string", "nullable": true }
  let integer : Json = {
    "type": "decimal",
    "precision": 19,
    "scale": 0,
    "nullable": false,
  }
  let schema : Json = {
    "resource": {
      "type": "resource_ref",
      "resource_kind": "file",
      "nullable": false,
    },
    "version": { "type": "string", "nullable": false },
    "name": { "type": "string", "nullable": false },
    "size": integer,
    "content_type": text,
    "generation": integer,
    "metageneration": integer,
    "storage_class": text,
    "updated": { "type": "timestamp", "nullable": true },
    "md5": text,
    "crc32c": text,
    "metadata": { "type": "json", "nullable": true },
  }
  let objects : @row.RowRelationViewSpec = {
    resource: "objects",
    resource_kind: "file",
    schema_wire: canonical(schema),
    schema_cid: cid(schema),
    request_schema_wire: Some(
      canonical({
        "type": "object",
        "nullable": false,
        "additional_properties": false,
        "fields": { "prefix": text },
      }),
    ),
    facts_wire: Some("{}"),
    acquisition_wire: Some(
      "{\"authority\":\"read_metadata\",\"kind\":\"scan\"}",
    ),
  }
  let limits : @row.RowDeclarationLimits = {
    max_bytes: 100000,
    max_nodes: 20000,
    max_depth: 64,
    max_views: 4,
    max_fields: 32,
  }
  let generate = fn(views) {
    @row.generate_relation_row_declaration(
      "exports", "gcs", "gcs/0.1", views, limits,
    ).unwrap()
  }
  guard listing_scope is Some(scope) else { return generate([objects]) }
  let files = { ..objects, resource: "files", }
  let preliminary = generate([objects, files])
  let file_view = preliminary.views
    .iter()
    .find_first(view => view.resource == "files")
    .unwrap()
  let listing = canonical({
    "file_listing": {
      "version": "actql-file-list/0.1",
      "kind": "file_listing",
      "admitted_scope_contract_cid": Json(scope),
      "listing_schema_contract_cid": Json(file_view.carrier_schema_cid),
      "allow_unfiltered_listing": true,
      "selectable": ["paths", "glob"],
      "max_listing_items": 3,
      "max_examined_items": 9,
      "max_listing_pages": 4,
      "max_request_attempts": 4,
      "max_listing_bytes": 32768,
      "max_listing_duration_ms": 10000,
      "maximum_path_length": 1024,
      "version_capability": {
        "contract_cid": Json("sha256:" + "d".repeat(64)),
        "required_nonnull": true,
      },
    },
  })
  generate([objects, { ..files, facts_wire: Some(listing), }])
}

///|
fn mutation_common_environment(
  writes : Array[(@gcs.ObjectMutationKind, Array[String])],
  listing_scope~ : String? = None,
) -> (Bytes, String, String) raise {
  let declaration = mutation_original_declaration(listing_scope)
  let wire = canonical({
    "connector_id": "exports",
    "connector_registration": "gcs",
    "connector_version": "gcs/0.1",
    "catalog": Json(declaration.catalog),
    "catalog_cid": Json(declaration.catalog_cid),
    "contracts": Json(declaration.contracts),
    "views": Json::array(
      declaration.views.map(view => {
        "source_ref": Json(view.source_ref),
        "view_cid": Json(view.view_cid),
      }),
    ),
    "manifest_entry": Json(declaration.manifest_entry),
    "manifest_entry_cid": Json(declaration.manifest_entry_cid),
  })
  let mappings = writes.map(write => {
    let (kind, permissions) = write
    let binding = @gcs.prepare_object_mutation_binding(
      kind,
      "bucket",
      "in/",
      declaration.catalog_cid,
      "sha256:" + "2".repeat(64),
      "sha256:" + "3".repeat(64),
      permissions,
      {
        metadata: {
          max_bytes: 8192,
          max_nodes: 1000,
          max_depth: 16,
          max_metadata_entries: 10,
        },
        max_path_bytes: 4096,
        max_body_bytes: 8192,
        max_identity_bytes: 16384,
      },
    ).unwrap()
    let mapping = @gcs.object_mutation_mapping_json(binding, wire, "exports", {
      max_bytes: 100000,
      max_nodes: 20000,
      max_depth: 64,
    }).unwrap()
    @json.parse(mapping)
  })
  let (schemas, capabilities) = @row.row_declaration_evidence_members(
    declaration,
  )
  let body : Json = {
    "version": "actql-check-environment/0.1",
    "schema_snapshots": body_sorted(schemas.map(wire => @json.parse(wire))),
    "connector_capabilities": body_sorted(
      capabilities.map(wire => @json.parse(wire)),
    ),
    "mapping_contracts": body_sorted(mappings),
    "source_views": body_sorted(
      declaration.view_bodies.map(wire => @json.parse(wire)),
    ),
    "command_contracts": [],
    "model_task_contracts": [],
    "contract_registry": body_sorted(
      declaration.contracts.map(wire => @json.parse(wire)),
    ),
    "connector_catalogs": [@json.parse(declaration.catalog)],
    "host_policy_profile": {},
    "connector_manifest": {
      "version": "actql-connectors/0.1",
      "connectors": [@json.parse(declaration.manifest_entry)],
    },
  }
  let expected = cid(body)
  guard body is Object(fields) else { abort("environment") }
  fields["evidence_bundle_cid"] = Json(expected)
  (@utf8.encode(canonical(body)), expected, declaration.catalog_cid)
}

///|
test "GCS mutation Mapping reaches actual Common Catalog roles and Mapping admission" {
  for kind in [@gcs.PatchMetadata, @gcs.DeleteObject] {
    let (wire, expected, _) = mutation_common_environment([
      (
        kind,
        [
          "storage.objects.get", "storage.objects.update", "storage.objects.delete",
        ],
      ),
    ])
    let original = @environment.read(wire, expected, caps()).unwrap()
    let refs = references(catalogs(original))
    let policies = @environment.check_source_data_policies(refs, {
      max_work: 100000,
      max_policies: 100,
    }).unwrap()
    @environment.check_protocol_value_contracts(policies, {
      max_envelopes: 100,
      contracts: value_caps(),
    }).unwrap()
    |> ignore
    let mappings = @environment.check_mapping_contract_shapes(
      original,
      caps(),
      100000,
    ).unwrap()
    let mapping = @environment.mapping_shape_at(mappings, 0).unwrap()
    assert_eq(
      @environment.mapping_shape_primary_identity(mapping),
      Some("name"),
    )
    assert_eq(
      @environment.mapping_shape_target(mapping),
      "connector://exports/objects",
    )
    let (kind, other, fields) = match kind {
      @gcs.PatchMetadata => ("update", "delete", ["content_type", "metadata"])
      @gcs.DeleteObject => ("delete", "update", [])
    }
    let permission = @environment.select_mapping_permissions(
      mapping, kind, "id", fields, 100000,
    ).unwrap()
    assert_eq(
      @environment.mapping_permission_rule(permission),
      (kind, "id", fields),
    )
    assert_true(
      @environment.select_mapping_permissions(
        mapping, other, "id", fields, 100000,
      )
      is Err(_),
    )
    assert_true(
      @environment.select_mapping_permissions(
        mapping, kind, "none", fields, 100000,
      )
      is Err(_),
    )
    @environment.check_mapping_conversions(mapping, 100000).unwrap() |> ignore
    @environment.check_mapping_row_fields(mapping, 100000).unwrap() |> ignore
  }
}
