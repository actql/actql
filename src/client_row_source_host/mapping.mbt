// Provider-neutral execution Mappings for installed row sources. A connector
// declares, in its own JSON, which Resources it can create rows in: the
// target schema, the primary identity (or explicit collection-only shape),
// the fields a create writes and must write, and its required permission. The
// common runtime generates (and on every load regenerates) the canonical
// `actql.mapping_contract/0.1` body, so the Host never trusts a
// connector-computed Mapping CID.

///|
#derive(Eq, Debug)
pub(all) struct RowWriteSpec {
  resource : String
  resource_kind : String
  primary_identity : String?
  collection_identity : Json?
  fields : Array[RowField]
  create_fields : Array[String]
  required_fields : Array[String]
  permission : String
  approval : String
}

///|
/// One target field of a create, written from a field of the Effect's source
/// result. `null_behavior` is "reject", "write_null" or "omit".
#derive(Eq, Debug)
pub(all) struct RowMappingSource {
  target : String
  field : String
  null_behavior : String
}

///|
pub struct RowMapping {
  resource : String
  mapping_ref : String
  mapping_cid : String
  body : String
  write_fields : Array[String]
  omittable : Array[String]
}

///|
#derive(Eq, Debug)
pub(all) enum RowMappingIssue {
  InvalidSpecification
  NotWritable(String)
  EmptyWrite
  DuplicateField(String)
  FieldNotWritable(String)
  MissingRequiredField(String)
  InvalidNullBehavior(String)
  OutputLimit
}

///|
fn spec_strings(value : Json?) -> Array[String]? {
  guard value is Some(Array(items)) else { return None }
  let out = []
  for item in items {
    guard item is String(text) else { return None }
    out.push(text)
  }
  Some(out)
}

///|
/// Parse a connector's write specification:
/// `{"writes":[{"resource","resource_kind","primary_identity","fields":[...],
/// "create":{"fields":[...],"required":[...],"permission":"...",
/// "approval":"required"|"none"}}]}`. `approval` is the Mapping's existing
/// `minimum_approval` requirement, stated by the connector for each write.
/// A collection-only declaration requires explicit null `primary_identity`
/// and a nonempty `collection_identity` object. Missing identity is invalid.
fn parse_row_writes(text : String) -> Array[RowWriteSpec]? {
  let parsed = @json.parse(text) catch { _ => return None }
  guard parsed is Object(root) &&
    root.length() == 1 &&
    root.get("writes") is Some(Array(writes)) else {
    return None
  }
  let specs = []
  for write in writes {
    guard write is Object(entries) &&
      spec_text(write, "resource") is Some(resource) &&
      spec_text(write, "resource_kind") is Some(resource_kind) &&
      entries.get("fields") is Some(Array(fields)) &&
      entries.get("create") is Some(Object(create)) &&
      create.length() == 4 &&
      spec_strings(create.get("fields")) is Some(create_fields) &&
      spec_strings(create.get("required")) is Some(required_fields) &&
      create.get("permission") is Some(String(permission)) &&
      create.get("approval") is Some(String(approval)) else {
      return None
    }
    let (primary_identity, collection_identity) = match
      entries.get("primary_identity") {
      Some(String(name)) if entries.length() == 5 => (Some(name), None)
      Some(Null) if entries.length() == 6 => {
        guard entries.get("collection_identity") is Some(Object(identity)) &&
          !identity.is_empty() else {
          return None
        }
        (None, Some(Json::object(identity)))
      }
      _ => return None
    }
    let declared = []
    for field in fields {
      guard field is Object(members) &&
        members.length() == 3 &&
        spec_text(field, "name") is Some(name) &&
        spec_text(field, "type") is Some(value_type) &&
        members.get("nullable") is Some(nullable) else {
        return None
      }
      let flag = match nullable {
        True => true
        False => false
        _ => return None
      }
      declared.push({ name, value_type, nullable: flag, })
    }
    specs.push({
      resource,
      resource_kind,
      primary_identity,
      collection_identity,
      fields: declared,
      create_fields,
      required_fields,
      permission,
      approval,
    })
  }
  Some(specs)
}

///|
fn distinct(names : Array[String]) -> Bool {
  let seen = []
  for name in names {
    if seen.contains(name) {
      return false
    }
    seen.push(name)
  }
  true
}

///|
/// Every declared write is checked, not only the one a Mapping is asked for,
/// so a conflicting declaration is never selected by its position.
fn check_write_specs(specs : Array[RowWriteSpec]) -> Bool {
  !specs.is_empty() &&
  distinct(specs.map(spec => spec.resource)) &&
  specs.all(check_write_spec)
}

///|
fn check_write_spec(spec : RowWriteSpec) -> Bool {
  let names = spec.fields.map(field => field.name)
  valid_name(spec.resource, 255) &&
  valid_name(spec.resource_kind, 64) &&
  !spec.fields.is_empty() &&
  spec.fields.all(field => {
    valid_name(field.name, 255) && supported_type(field.value_type)
  }) &&
  distinct(names) &&
  distinct(spec.create_fields) &&
  distinct(spec.required_fields) &&
  (match spec.primary_identity {
    Some(identity) =>
      spec.fields.any(field => field.name == identity && !field.nullable)
    None => spec.collection_identity is Some(_)
  }) &&
  !spec.create_fields.is_empty() &&
  spec.create_fields.all(name => {
    names.contains(name) && Some(name) != spec.primary_identity
  }) &&
  spec.required_fields.all(name => spec.create_fields.contains(name)) &&
  !spec.permission.is_empty() &&
  spec.permission.length() <= 128 &&
  (spec.approval == "required" || spec.approval == "none")
}

///|
/// Select a writable Resource from the connector's admitted write sidecar.
pub fn row_write_spec_from_writes(
  writes_json : String,
  resource : String,
) -> Result[RowWriteSpec, RowMappingIssue] {
  guard parse_row_writes(writes_json) is Some(specs) else {
    return Err(InvalidSpecification)
  }
  if !check_write_specs(specs) {
    return Err(InvalidSpecification)
  }
  guard specs.search_by(spec => spec.resource == resource) is Some(index) else {
    return Err(NotWritable(resource))
  }
  Ok(specs[index])
}

///|
/// The Mapping of one create from an Effect's source result into a declared
/// writable Resource of `declaration`'s connector.
pub fn prepare_row_mapping(
  declaration : RowDeclaration,
  writes_json : String,
  resource : String,
  sources : Array[RowMappingSource],
) -> Result[RowMapping, RowMappingIssue] {
  let spec = match row_write_spec_from_writes(writes_json, resource) {
    Ok(spec) => spec
    Err(issue) => return Err(issue)
  }
  if sources.is_empty() {
    return Err(EmptyWrite)
  }
  let targets = []
  for source in sources {
    if targets.contains(source.target) {
      return Err(DuplicateField(source.target))
    }
    targets.push(source.target)
    if !spec.create_fields.contains(source.target) {
      return Err(FieldNotWritable(source.target))
    }
    guard spec.fields.search_by(field => field.name == source.target)
      is Some(field_index) else {
      return Err(FieldNotWritable(source.target))
    }
    let field = spec.fields[field_index]
    let valid = match source.null_behavior {
      "reject" => true
      "write_null" => field.nullable
      "omit" => !spec.required_fields.contains(source.target)
      _ => false
    }
    if !valid || source.field.is_empty() {
      return Err(InvalidNullBehavior(source.target))
    }
  }
  for name in spec.required_fields {
    if !targets.contains(name) {
      return Err(MissingRequiredField(name))
    }
  }
  let written = targets.copy()
  written.sort_by((a, b) => {
    if key_before(a, b) {
      -1
    } else if key_before(b, a) {
      1
    } else {
      0
    }
  })
  let required = spec.required_fields.copy()
  required.sort_by((a, b) => {
    if key_before(a, b) {
      -1
    } else if key_before(b, a) {
      1
    } else {
      0
    }
  })
  let schema_names = match spec.primary_identity {
    Some(identity) => [identity, ..written]
    None => written
  }
  let schema_fields = schema_names.map(name => {
    let field = spec.fields[spec.fields
      .search_by(item => item.name == name)
      .unwrap()]
    (
      name,
      object([
        ("nullable", Json::boolean(field.nullable)),
        ("type", Json(field.value_type)),
      ]),
    )
  })
  let target_schema = object([
    ("type", Json("object")),
    ("nullable", Json(false)),
    ("additional_properties", Json(false)),
    ("fields", object(schema_fields)),
  ])
  let row_mapping = sources.map(source => {
    (
      source.target,
      object([
        ("field", Json(source.field)),
        ("null_behavior", Json(source.null_behavior)),
      ]),
    )
  })
  let resource_identity = match spec.primary_identity {
    Some(identity) =>
      object([
        ("version", Json("actql.resource_identity/0.1")),
        ("provider_namespace", Json(declaration.connector_registration)),
        ("resource_kind", Json(spec.resource_kind)),
        ("provider_id_field", Json(identity)),
        ("output_field", Json(identity)),
        ("boundary_topology", Json("connector_connection")),
      ])
    None =>
      object([
        ("version", Json("actql.collection_resource_identity/0.1")),
        ("provider_namespace", Json(declaration.connector_registration)),
        ("resource_kind", Json(spec.resource_kind)),
        (
          "target_ref",
          Json("connector://" + declaration.connector_id + "/" + resource),
        ),
        ("collection_identity", spec.collection_identity.unwrap()),
        ("boundary_topology", Json("connector_connection")),
      ])
  }
  let primary_wire = match spec.primary_identity {
    Some(identity) => Json(identity)
    None => Json::null()
  }
  try {
    let request_identity = canonical_cid(
      object(
        [
          ("resource", Json(resource)),
          ("kind", Json("create")),
          ("key", Json::null()),
          // Row-addressable request preimages remain unchanged. Collection-only
          // mapping references must also distinguish their exact bound collection.
          ..if spec.primary_identity is None {
            [("collection_identity", spec.collection_identity.unwrap())]
          } else {
            []
          },
          ("target_schema", target_schema),
          ("write_fields", Json::array(written.map(name => Json(name)))),
          ("row_mapping", object(row_mapping)),
        ],
      ),
      declaration_limits,
    )
    let mapping_ref = "mapping:" +
      declaration.connector_id +
      "/" +
      resource +
      "/create-" +
      request_identity[7:23].to_owned() +
      ".v1"
    let (mapping, mapping_cid) = seal(
      [
        ("schema", Json("actql.mapping_contract/0.1")),
        ("mapping_ref", Json(mapping_ref)),
        ("version", Json(declaration.connector_version)),
        (
          "target_ref",
          Json("connector://" + declaration.connector_id + "/" + resource),
        ),
        ("connector_manifest_cid", Json(declaration.manifest_entry_cid)),
        (
          "resource_identity_cid",
          Json(canonical_cid(resource_identity, declaration_limits)),
        ),
        ("target_schema", target_schema),
        (
          "target_schema_identity",
          Json(canonical_cid(target_schema, declaration_limits)),
        ),
        ("primary_identity", primary_wire),
        ("writable_fields", Json::array(written.map(name => Json(name)))),
        ("required_fields", Json::array(required.map(name => Json(name)))),
        ("conversions", Json::array([])),
        (
          "permission_rules",
          Json::array([
            object([
              ("effect_kind", Json("create")),
              ("selector_class", Json("none")),
              ("write_fields", Json::array(written.map(name => Json(name)))),
              ("permissions", Json::array([Json(spec.permission)])),
            ]),
          ]),
        ),
        ("required_permissions", Json::array([])),
        ("minimum_approval", Json(spec.approval)),
        ("row_mapping", object(row_mapping)),
      ],
      "mapping_contract_cid",
      declaration_limits,
    )
    let omittable = sources
      .filter(source => source.null_behavior == "omit")
      .map(source => source.target)
    Ok({
      resource,
      mapping_ref,
      mapping_cid,
      body: canonical_text(mapping, declaration_limits),
      write_fields: written,
      omittable,
    })
  } catch {
    _ => Err(OutputLimit)
  }
}
