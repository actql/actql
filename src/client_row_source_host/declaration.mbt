// A provider-neutral static declaration for installed row sources: the
// Connector Catalog, SourceViews and Check Environment evidence members of
// views whose fields have fixed ActQL value types. A connector supplies the
// view specification from its own declaration; the common runtime generates
// (and on load regenerates) the canonical contracts, so the Host never trusts
// a connector-computed CID.

///|
#derive(Eq, Debug)
pub(all) struct RowField {
  name : String
  value_type : String
  nullable : Bool
}

///|
#derive(Eq, Debug)
pub(all) struct RowViewSpec {
  resource : String
  resource_kind : String
  fields : Array[RowField]
}

///|
pub struct RowDeclaredView {
  resource : String
  source_ref : String
  view_cid : String
  fields : Array[String]
  carrier_schema_cid : String
  data_policy_cid : String
  classification : String
}

///|
pub struct RowDeclaration {
  connector_id : String
  connector_registration : String
  connector_version : String
  catalog : String
  catalog_cid : String
  contracts : Array[String]
  views : Array[RowDeclaredView]
  view_bodies : Array[String]
  manifest_entry : String
  manifest_entry_cid : String
  priv file_read_profiles : Array[DeclaredFileReadProfile]?
  priv local_file_store : LocalFileStoreDeclaration?
}

///|
/// Carry a Catalog that adds Commands to the original Source views. The
/// Check Environment admits the complete Catalog and Command bodies together.
pub fn RowDeclaration::with_command_catalog(
  self : Self,
  catalog : String,
  catalog_cid : String,
  contracts : Array[String],
) -> Self {
  { ..self, catalog, catalog_cid, contracts, }
}

///|
#derive(Eq, Debug)
pub(all) enum RowDeclarationIssue {
  InvalidConnectorId
  InvalidRegistration
  InvalidView
  InvalidAcquisition
  UnsupportedType(String)
  DuplicateName(String)
  OutputLimit
}

///|
#derive(Eq, Debug)
pub(all) struct RowDeclarationLimits {
  max_bytes : Int32
  max_nodes : Int32
  max_depth : Int32
  max_views : Int32
  max_fields : Int32
}

///|
fn valid_connector_id(value : String) -> Bool {
  if value.length() == 0 || value.length() > 128 || value.contains("//") {
    return false
  }
  for index, character in value {
    let alnum = (character >= 'a' && character <= 'z') ||
      (character >= 'A' && character <= 'Z') ||
      (character >= '0' && character <= '9')
    if !alnum &&
      (
        index == 0 ||
        !(character == '.' ||
        character == '_' ||
        character == '-' ||
        character == '/')
      ) {
      return false
    }
  }
  !value.has_suffix("/")
}

///|
fn valid_name(value : String, max_units : Int32) -> Bool {
  if value.length() == 0 || value.length() > max_units {
    return false
  }
  for index, character in value {
    let alpha = (character >= 'a' && character <= 'z') ||
      (character >= 'A' && character <= 'Z') ||
      character == '_'
    let digit = character >= '0' && character <= '9'
    if !(alpha || (index > 0 && digit)) {
      return false
    }
  }
  true
}

///|
/// Canonical key order compares UTF-16 code units, not length.
fn key_before(left : String, right : String) -> Bool {
  let shorter = if left.length() < right.length() {
    left.length()
  } else {
    right.length()
  }
  for index in 0..<shorter {
    let a = left.code_unit_at(index)
    let b = right.code_unit_at(index)
    if a != b {
      return a < b
    }
  }
  left.length() < right.length()
}

///|
fn object(entries : Array[(String, Json)]) -> Json {
  let sorted = entries.copy()
  sorted.sort_by((a, b) => {
    if key_before(a.0, b.0) {
      -1
    } else if key_before(b.0, a.0) {
      1
    } else {
      0
    }
  })
  let map : Map[String, Json] = Map([])
  for entry in sorted {
    map[entry.0] = entry.1
  }
  Json::object(map)
}

///|
fn canonical_text(
  value : Json,
  limits : RowDeclarationLimits,
) -> String raise @encode.EncodeFailure {
  let writer = @encode.writer(
    limits.max_bytes,
    limits.max_nodes,
    limits.max_depth,
  )
  @encode.emit_json(value, writer)
  @encode.finish(writer)
}

///|
fn canonical_cid(
  value : Json,
  limits : RowDeclarationLimits,
) -> String raise @encode.EncodeFailure {
  let writer = @encode.hashing_writer(
    limits.max_bytes,
    limits.max_nodes,
    limits.max_depth,
  )
  @encode.emit_json(value, writer)
  "sha256:" + @encode.finish_hash(writer)
}

///|
/// A self-addressed entry_: the CID excludes only its own key.
fn seal(
  entries : Array[(String, Json)],
  key : String,
  limits : RowDeclarationLimits,
) -> (Json, String) raise @encode.EncodeFailure {
  let cid = canonical_cid(object(entries), limits)
  (object([..entries, (key, Json::string(cid))]), cid)
}

///|
fn ref_cid(reference : Json) -> String {
  match reference {
    Object(entries) =>
      match entries.get("cid") {
        Some(String(cid)) => cid
        _ => ""
      }
    _ => ""
  }
}

///|
/// The ActQL value types a row field may declare: exact JSON spellings that
/// value admission accepts without provider-specific conversion.
fn supported_type(value_type : String) -> Bool {
  ["string", "number", "boolean", "timestamp", "date"].contains(value_type)
}

///|
priv struct Envelopes {
  prefix : String
  version : String
  limits : RowDeclarationLimits
  texts : Array[String]
  values : Array[Json]
  cids : Array[String]
}

///|
fn row_declaration_contract_fields(
  id : String,
  version : String,
  kind : String,
  body : Json,
) -> Array[(String, Json)] {
  [
    ("schema", Json("actql.contract/0.1")),
    ("id", Json(id)),
    ("version", Json(version)),
    ("kind", Json(kind)),
    ("body", body),
  ]
}

///|
fn Envelopes::add(
  self : Envelopes,
  name : String,
  kind : String,
  body : Json,
) -> Json raise @encode.EncodeFailure {
  let id = self.prefix + "/" + name
  let (envelope, cid) = seal(
    row_declaration_contract_fields(id, self.version, kind, body),
    "cid",
    self.limits,
  )
  if !self.cids.contains(cid) {
    self.cids.push(cid)
    self.values.push(envelope)
    self.texts.push(canonical_text(envelope, self.limits))
  }
  object([("id", Json(id)), ("version", Json(self.version)), ("cid", Json(cid))])
}

///|
/// Generate the declaration of `views` for one installed connector. The
/// registration and revision are the installed implementation's, verified by
/// the Host against the installation; they are not authority here.
pub fn generate_row_declaration(
  connector_id : String,
  connector_registration : String,
  connector_version : String,
  views : Array[RowViewSpec],
  limits : RowDeclarationLimits,
) -> Result[RowDeclaration, RowDeclarationIssue] {
  generate_row_declaration_impl(
    connector_id,
    connector_registration,
    connector_version,
    views,
    None,
    None,
    None,
    None,
    None,
    limits,
  )
}

///|
/// Shared generation preserves the existing primitive declaration bytes.
/// A complete Relation schema body is admitted separately by the same common
/// schema reader used for Check Environment Catalogs, not inferred here.
fn generate_row_declaration_impl(
  connector_id : String,
  connector_registration : String,
  connector_version : String,
  views : Array[RowViewSpec],
  schemas : Array[Json]?,
  requests : Array[(Json, Json, Json?)]?,
  classifications : Array[@environment.DataClassification]?,
  resource_identities : Array[Json?]?,
  local_file_root : String?,
  limits : RowDeclarationLimits,
  pushdown~ : Array[Array[@environment.PushdownOperation]]? = None,
) -> Result[RowDeclaration, RowDeclarationIssue] {
  if !valid_connector_id(connector_id) {
    return Err(InvalidConnectorId)
  }
  if !valid_name(connector_registration, 64) ||
    !connector_version.has_prefix(connector_registration + "/") {
    return Err(InvalidRegistration)
  }
  if views.is_empty() || views.length() > limits.max_views {
    return Err(InvalidView)
  }
  if schemas is Some(bodies) && bodies.length() != views.length() {
    return Err(InvalidView)
  }
  if requests is Some(bodies) && bodies.length() != views.length() {
    return Err(InvalidView)
  }
  if classifications is Some(values) && values.length() != views.length() {
    return Err(InvalidView)
  }
  if resource_identities is Some(values) && values.length() != views.length() {
    return Err(InvalidView)
  }
  if pushdown is Some(values) && values.length() != views.length() {
    return Err(InvalidView)
  }
  let resources = []
  for view in views {
    if !valid_name(view.resource, 255) ||
      !valid_name(view.resource_kind, 64) ||
      view.fields.is_empty() ||
      view.fields.length() > limits.max_fields {
      return Err(InvalidView)
    }
    if resources.contains(view.resource) {
      return Err(DuplicateName(view.resource))
    }
    resources.push(view.resource)
    let names = []
    for field in view.fields {
      if schemas is None && !valid_name(field.name, 255) {
        return Err(InvalidView)
      }
      if names.contains(field.name) {
        return Err(DuplicateName(field.name))
      }
      if schemas is None && !supported_type(field.value_type) {
        return Err(UnsupportedType(field.value_type))
      }
      names.push(field.name)
    }
  }
  try {
    let envelopes : Envelopes = {
      prefix: connector_id,
      version: connector_version,
      limits,
      texts: [],
      values: [],
      cids: [],
    }
    let declared = []
    let members = []
    let mut acquisition_work = limits.max_nodes
    for view_index, view in views {
      let classification = match classifications {
        None => "unknown"
        Some(values) =>
          @environment.data_classification_name(values[view_index])
      }
      let source_ref = "connector://" +
        connector_id +
        "/" +
        view.resource +
        "#records"
      let name = view.resource + "/records"
      let request = envelopes.add(
        name + "/request",
        "request_schema",
        match requests {
          Some(bodies) => bodies[view_index].0
          None =>
            object([
              ("type", Json("object")),
              ("nullable", Json(false)),
              ("additional_properties", Json(false)),
              ("fields", object([])),
            ])
        },
      )
      let row = envelopes.add(
        name + "/row",
        "carrier_schema",
        match schemas {
          Some(bodies) => bodies[view_index]
          None =>
            object([
              ("type", Json("object")),
              ("nullable", Json(false)),
              ("additional_properties", Json(false)),
              (
                "fields",
                object(
                  view.fields.map(field => {
                    (
                      field.name,
                      object([
                        ("nullable", Json::boolean(field.nullable)),
                        ("type", Json(field.value_type)),
                      ]),
                    )
                  }),
                ),
              ),
            ])
        },
      )
      let facts = envelopes.add(
        name + "/facts",
        "carrier_facts",
        match requests {
          Some(bodies) => bodies[view_index].1
          None => object([])
        },
      )
      let policy = envelopes.add(
        name + "/policy",
        "data_policy",
        object([
          ("version", Json("actql-source-data-policy/0.1")),
          ("source_ref", Json(source_ref)),
          ("classification", Json(classification)),
        ]),
      )
      let operations = match pushdown {
        None => [Json("projection")]
        Some(by_view) => {
          let names : Array[String] = []
          for operation in by_view[view_index] {
            let name = operation.declared_name()
            if names.contains(name) {
              return Err(InvalidView)
            }
            names.push(name)
          }
          names.sort()
          names.map(Json::string)
        }
      }
      let operations = Json::array(operations)
      let pushdown = envelopes.add(
        name + "/pushdown",
        "pushdown",
        object([
          ("version", Json("actql-source-view-pushdown/0.1")),
          ("carrier", Json("relation")),
          ("operations", operations),
        ]),
      )
      let acquisition_spec = match requests {
        Some(bodies) => bodies[view_index].2
        None => None
      }
      let acquisition = match
        row_acquisition_body(
          acquisition_spec, request, limits, acquisition_work,
        ) {
        Ok((body, used)) => {
          acquisition_work -= used
          body
        }
        Err(issue) => return Err(issue)
      }
      let view_fields = [
        ("schema", Json("actql.source_view/0.1")),
        ("connector_id", Json(connector_id)),
        ("connector_version", Json(connector_version)),
        ("resource_kind", Json(view.resource_kind)),
        ("view_id", Json("records")),
        ("view_version", Json(connector_version)),
        ("acquisition", acquisition),
        (
          "request_processing",
          object([("mutates_business_state", Json(false))]),
        ),
        (
          "output",
          object([
            ("carrier", Json("relation")),
            ("schema", row),
            ("facts", facts),
            ("data_policy", policy),
          ]),
        ),
        (
          "pushdown",
          object([("contract", pushdown), ("operations", operations)]),
        ),
      ]
      if resource_identities is Some(values) &&
        values[view_index] is Some(identity) {
        view_fields.push(("resource_identity", identity))
      }
      let (body, view_cid) = seal(view_fields, "contract_cid", limits)
      members.push((view_cid, body))
      declared.push({
        resource: view.resource,
        source_ref,
        view_cid,
        fields: view.fields.map(field => field.name),
        carrier_schema_cid: ref_cid(row),
        data_policy_cid: ref_cid(policy),
        classification,
      })
    }
    members.sort_by((a, b) => {
      if key_before(a.0, b.0) {
        -1
      } else if key_before(b.0, a.0) {
        1
      } else {
        0
      }
    })
    // Include the Local Command and its two role contracts before the
    // original Catalog is sealed. The collection Mapping uses that seal.
    let store = match local_file_root {
      None => None
      Some(_) => {
        let command = local_file_store_command(connector_id, limits)
        for
          (value, cid) in [
            (command.input, command.input_cid),
            (command.output, command.output_cid),
          ] {
          if envelopes.cids.contains(cid) {
            return Err(DuplicateName(command.id))
          }
          envelopes.cids.push(cid)
          envelopes.values.push(value)
          envelopes.texts.push(canonical_text(value, limits))
        }
        Some(command)
      }
    }
    let commands = match store {
      None => []
      Some(command) => [command.body]
    }
    let indexed = []
    for index, cid in envelopes.cids {
      indexed.push((cid, index))
    }
    indexed.sort_by((a, b) => {
      if key_before(a.0, b.0) {
        -1
      } else if key_before(b.0, a.0) {
        1
      } else {
        0
      }
    })
    let (catalog, catalog_cid) = seal(
      [
        ("schema", Json("actql.connector_catalog/0.1")),
        ("connector_id", Json(connector_id)),
        ("connector_version", Json(connector_version)),
        ("source_views", Json::array(members.map(entry => entry.1))),
        ("commands", Json::array(commands)),
        (
          "contracts",
          Json::array(indexed.map(entry => envelopes.values[entry.1])),
        ),
      ],
      "catalog_cid",
      limits,
    )
    let entry = object([
      ("connector", Json(connector_registration)),
      ("connector_id", Json(connector_id)),
      ("connector_version", Json(connector_version)),
    ])
    let manifest_entry_cid = canonical_cid(entry, limits)
    let local_file_store = match (local_file_root, store) {
      (Some(root), Some(command)) =>
        Some(
          local_file_store_declaration(
            connector_id, root, catalog_cid, manifest_entry_cid, command, limits,
          ),
        )
      _ => None
    }
    let ordered = members.map(entry_ => {
      let mut found = declared[0]
      for view in declared {
        if view.view_cid == entry_.0 {
          found = view
        }
      }
      found
    })
    Ok({
      connector_id,
      connector_registration,
      connector_version,
      catalog: canonical_text(catalog, limits),
      catalog_cid,
      contracts: indexed.map(entry => envelopes.texts[entry.1]),
      views: ordered,
      view_bodies: members.map(entry_ => canonical_text(entry_.1, limits)),
      manifest_entry: canonical_text(entry, limits),
      manifest_entry_cid,
      file_read_profiles: None,
      local_file_store,
    })
  } catch {
    _ => Err(OutputLimit)
  }
}

///|
pub fn row_declaration_view(
  declaration : RowDeclaration,
  source_ref : String,
) -> RowDeclaredView? {
  for view in declaration.views {
    if view.source_ref == source_ref {
      return Some(view)
    }
  }
  None
}

///|
fn row_evidence_schema_fields(
  view : RowDeclaredView,
) -> Array[(String, String)] {
  [
    ("carrier_schema_contract_cid", view.carrier_schema_cid),
    ("data_classification", view.classification),
    ("output_carrier", "relation"),
    ("read_mode", "snapshot"),
    ("source_contract_cid", view.view_cid),
    ("source_data_policy_cid", view.data_policy_cid),
    ("source_ref", view.source_ref),
    ("source_view_contract_cid", view.view_cid),
  ]
}

///|
fn row_evidence_capability_fields(
  view : RowDeclaredView,
) -> Array[(String, String)] {
  [
    ("read_mode", "snapshot"),
    ("source_contract_cid", view.view_cid),
    ("source_ref", view.source_ref),
    ("source_view_contract_cid", view.view_cid),
  ]
}

///|
const ROW_EVIDENCE_CAPABILITY_IDS = "capability_contract_cids"

///|
fn row_evidence_capability_ids(
  declaration : RowDeclaration,
  view : RowDeclaredView,
) -> Array[String] {
  let query = @planning.query_evidence_contract_identity()
  let profile = row_declaration_file_read_profile(declaration, view.source_ref).map(
    @publication.publication_contract_identity,
  )
  match profile {
    Some(cid) if cid < query => [cid, query]
    Some(cid) if cid > query => [query, cid]
    _ => [query]
  }
}

///|
/// Bound the two original evidence member writers from the same field and
/// capability values they emit. Count a separator for every entry, including
/// a head entry which may not need one. This quote creates no output wire.
pub fn row_declaration_evidence_view_emission(
  declaration : RowDeclaration,
  view : RowDeclaredView,
) -> (Int64, Int64, Int32)? {
  let schema = row_evidence_schema_fields(view)
  let capability = row_evidence_capability_fields(view)
  let ids = row_evidence_capability_ids(declaration, view)
  // Two object wrappers, the capability key, colon, array and its separator.
  let mut bytes = 8L + ROW_EVIDENCE_CAPABILITY_IDS.length().to_int64() + 2L
  let mut text = ROW_EVIDENCE_CAPABILITY_IDS.length()
  for fields in [schema, capability] {
    for (key, value) in fields {
      guard @encode.quoted_string_construction_extent(value)
        is Some((quoted, _)) else {
        return None
      }
      bytes += key.length().to_int64() + quoted + 4L
      text = Int32::max(text, Int32::max(key.length(), value.length()))
    }
  }
  for cid in ids {
    guard @encode.quoted_string_construction_extent(cid) is Some((quoted, _)) else {
      return None
    }
    bytes += quoted + 1L
    text = Int32::max(text, cid.length())
  }
  let nodes = 3L +
    schema.length().to_int64() +
    capability.length().to_int64() +
    ids.length().to_int64()
  Some((bytes, nodes, text))
}

///|
/// The Check Environment source evidence members of every declared view:
/// its schema snapshot and this implementation's capability (the common
/// broad-receipt process-evidence contract).
pub fn row_declaration_evidence_members(
  declaration : RowDeclaration,
) -> (Array[String], Array[String]) raise @encode.EncodeFailure {
  let schemas = []
  let capabilities = []
  for view in declaration.views {
    let schema = @encode.writer(4096, 64, 8)
    @encode.begin_object(schema)
    for (key, value) in row_evidence_schema_fields(view) {
      @encode.key(schema, key)
      @encode.string_value(schema, value)
    }
    @encode.end_object(schema)
    schemas.push(@encode.finish(schema))
    let capability = @encode.writer(4096, 64, 8)
    @encode.begin_object(capability)
    @encode.key(capability, ROW_EVIDENCE_CAPABILITY_IDS)
    @encode.begin_array(capability)
    for cid in row_evidence_capability_ids(declaration, view) {
      @encode.string_value(capability, cid)
    }
    @encode.end_array(capability)
    for (key, value) in row_evidence_capability_fields(view) {
      @encode.key(capability, key)
      @encode.string_value(capability, value)
    }
    @encode.end_object(capability)
    capabilities.push(@encode.finish(capability))
  }
  (schemas, capabilities)
}
