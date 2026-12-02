///|
/// A bounded metadata projection of the original declared Relation. This
/// creates existing Mapping DATA only: the provider must independently own its
/// record-id meaning, observation, permissions, current checks and cleanup.
/// No proposed value or writable field is introduced for DELETE.
pub fn prepare_row_delete_mapping(
  declaration : RowDeclaration,
  resource : String,
  primary_identity : String,
  permission : String,
  approval : String,
  limits : RowDeclarationLimits,
) -> Result[RowMapping, RowMappingIssue] {
  if limits.max_bytes <= 0 ||
    limits.max_nodes <= 0 ||
    limits.max_depth <= 0 ||
    limits.max_fields <= 0 ||
    limits.max_views <= 0 {
    return Err(InvalidSpecification)
  }
  if primary_identity.is_empty() ||
    permission.is_empty() ||
    (approval != "none" && approval != "required") ||
    declaration.views.length() > limits.max_views {
    return Err(InvalidSpecification)
  }
  let (resource_kind, schema) = match
    mapping_original_relation(declaration, resource, primary_identity, limits) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let writer = @encode.writer(
    limits.max_bytes,
    limits.max_nodes,
    limits.max_depth,
  ) catch {
    _ => return Err(OutputLimit)
  }
  let schema_wire = try {
    @contract.emit_checked(schema, writer)
    @encode.finish(writer)
  } catch {
    _ => {
      @encode.cancel_writer(writer)
      return Err(OutputLimit)
    }
  }
  let target_schema = @json.parse(schema_wire) catch {
    _ => return Err(InvalidSpecification)
  }
  try {
    let request_cid = canonical_cid(
      object([
        ("resource", Json(resource)),
        ("kind", Json("delete")),
        ("key", Json::null()),
        ("target_schema", target_schema),
        ("write_fields", Json::array([])),
        ("row_mapping", object([])),
      ]),
      limits,
    )
    let mapping_ref = "mapping:" +
      declaration.connector_id +
      "/" +
      resource +
      "/delete-" +
      request_cid[7:23].to_owned() +
      ".v1"
    let identity = canonical_cid(
      object([
        ("version", Json("actql.resource_identity/0.1")),
        ("provider_namespace", Json(declaration.connector_registration)),
        ("resource_kind", Json(resource_kind)),
        ("provider_id_field", Json(primary_identity)),
        ("output_field", Json(primary_identity)),
        ("boundary_topology", Json("connector_connection")),
      ]),
      limits,
    )
    let (mapping, mapping_cid) = seal(
      [
        ("schema", Json("actql.mapping_contract/0.1")),
        ("version", Json(declaration.connector_version)),
        ("mapping_ref", Json(mapping_ref)),
        (
          "target_ref",
          Json(("connector://" + declaration.connector_id + "/" + resource)),
        ),
        ("connector_manifest_cid", Json(declaration.manifest_entry_cid)),
        ("resource_identity_cid", Json(identity)),
        ("target_schema", target_schema),
        (
          "target_schema_identity",
          Json(canonical_cid(target_schema, limits)),
        ),
        ("primary_identity", Json(primary_identity)),
        ("writable_fields", Json::array([])),
        ("required_fields", Json::array([])),
        ("conversions", Json::array([])),
        (
          "permission_rules",
          Json::array([
            object([
              ("effect_kind", Json("delete")),
              ("selector_class", Json("id")),
              ("write_fields", Json::array([])),
              ("permissions", Json::array([Json(permission)])),
            ]),
          ]),
        ),
        ("required_permissions", Json::array([])),
        ("minimum_approval", Json(approval)),
        ("row_mapping", object([])),
      ],
      "mapping_contract_cid",
      limits,
    )
    Ok({
      resource,
      mapping_ref,
      mapping_cid,
      body: canonical_text(mapping, limits),
      write_fields: [],
      omittable: [],
    })
  } catch {
    _ => Err(OutputLimit)
  }
}
