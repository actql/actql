///|
#derive(Eq, Debug)
pub(all) enum MappingShapeIssue {
  InvalidLimits
  MappingLimit
  WorkLimit
  InvalidMapping(Int32)
  IdentityMismatch(Int32)
  TargetSchemaMismatch(Int32)
  InvalidTargetSchema(Int32)
  DuplicateMapping(String)
  Manifest(ConnectorManifestIssue)
  /// `connector_manifest_cid` names no entry of the environment's manifest.
  ManifestUnresolved(Int32)
  /// `target_ref` is not a Resource of the referenced entry's connection.
  ForeignTarget(Int32)
}

///|
pub struct MappingContractShape {
  connector : ConnectorManifestEntry
  store_command : StoreCommandReference?
  item : Member
  mapping_ref : String
  target_ref : String
  cid : String
  target_schema : @row.Schema
  primary_identity : String?
  priv primary_tuple : Array[String]?
  writable_fields : Array[String]
  required_fields : Array[String]
  priv approval_required : Bool
}

///|
pub fn mapping_shape_approval_required(value : MappingContractShape) -> Bool {
  value.approval_required
}

///|
pub struct MappingContractShapes {
  environment : WireEnvironment
  entries : Array[MappingContractShape]
  by_ref : Map[String, Int32]
  work : Int32
}

///|
pub fn mapping_shape_count(value : MappingContractShapes) -> Int32 {
  value.entries.length()
}

///|
pub fn mapping_shape_at(
  value : MappingContractShapes,
  index : Int32,
) -> MappingContractShape? {
  value.entries.get(index)
}

///|
pub fn mapping_shape_for(
  value : MappingContractShapes,
  reference : String,
) -> MappingContractShape? {
  match value.by_ref.get(reference) {
    Some(index) => Some(value.entries[index])
    None => None
  }
}

///|
pub fn mapping_shape_environment(
  value : MappingContractShapes,
) -> WireEnvironment {
  value.environment
}

///|
pub fn mapping_shape_work(value : MappingContractShapes) -> Int32 {
  value.work
}

///|
pub fn mapping_shape_member(value : MappingContractShape) -> Member {
  value.item
}

///|
pub fn mapping_shape_reference(value : MappingContractShape) -> String {
  value.mapping_ref
}

///|
pub fn mapping_shape_target(value : MappingContractShape) -> String {
  value.target_ref
}

///|
pub fn mapping_shape_cid(value : MappingContractShape) -> String {
  value.cid
}

///|
pub fn mapping_shape_target_schema(value : MappingContractShape) -> @row.Schema {
  value.target_schema
}

///|
pub fn mapping_shape_primary_identity(value : MappingContractShape) -> String? {
  value.primary_identity
}

///|
pub fn mapping_shape_tuple_field_count(value : MappingContractShape) -> Int32 {
  value.primary_tuple.map(fields => fields.length()).unwrap_or(0)
}

///|
pub fn mapping_shape_tuple_field_at(
  value : MappingContractShape,
  ordinal : Int32,
) -> String? {
  value.primary_tuple.bind(fields => fields.get(ordinal))
}

///|
pub fn mapping_shape_writable_fields(
  value : MappingContractShape,
) -> Array[String] {
  value.writable_fields.copy()
}

///|
pub fn mapping_shape_required_fields(
  value : MappingContractShape,
) -> Array[String] {
  value.required_fields.copy()
}

///|
pub fn mapping_shape_required_field_count(
  value : MappingContractShape,
) -> Int32 {
  value.required_fields.length()
}

///|
pub fn mapping_shape_required_field_at(
  value : MappingContractShape,
  index : Int32,
) -> String? {
  value.required_fields.get(index)
}

///|
priv suberror MappingShapeStop {
  MappingShapeStop(MappingShapeIssue)
}

///|
fn mapping_shape_required(
  object : @decode.ObjectView,
  key : String,
  index : Int32,
) -> @decode.Cursor raise MappingShapeStop {
  match @decode.lookup(object, key) {
    Some(value) => value
    None => raise MappingShapeStop(InvalidMapping(index))
  }
}

///|
fn mapping_shape_text(
  object : @decode.ObjectView,
  key : String,
  index : Int32,
) -> String raise MappingShapeStop {
  match @decode.text(mapping_shape_required(object, key, index)) {
    Ok(value) if !value.is_empty() => value
    _ => raise MappingShapeStop(InvalidMapping(index))
  }
}

///|
fn mapping_shape_cid_text(
  object : @decode.ObjectView,
  key : String,
  index : Int32,
) -> String raise MappingShapeStop {
  let value = mapping_shape_text(object, key, index)
  if !mapping_cid_valid(value) {
    raise MappingShapeStop(InvalidMapping(index))
  }
  value
}

///|
fn mapping_cid_valid(value : String) -> Bool {
  if value.length() != 71 || !value.has_prefix("sha256:") {
    return false
  }
  for at in 7..<value.length() {
    let digit = value[at].to_int()
    if !((digit >= 0x30 && digit <= 0x39) || (digit >= 0x61 && digit <= 0x66)) {
      return false
    }
  }
  true
}

///|
fn mapping_shape_names(
  object : @decode.ObjectView,
  key : String,
  index : Int32,
  schema : @row.Schema,
  max_work : Int32,
  work : Ref[Int32],
) -> Array[String] raise MappingShapeStop {
  let array = mapping_shape_required(object, key, index)
  let count = match @decode.array_length(array) {
    Some(value) => value
    None => raise MappingShapeStop(InvalidMapping(index))
  }
  if count > max_work - work.val {
    raise MappingShapeStop(WorkLimit)
  }
  work.val += count
  let names = []
  let seen : Map[String, Bool] = Map([])
  for at in 0..<count {
    let name = match @decode.text(@decode.element_at(array, at).unwrap()) {
      Ok(value) if !value.is_empty() => value
      _ => raise MappingShapeStop(InvalidMapping(index))
    }
    if seen.contains(name) || @row.lookup_reference(schema, name) is None {
      raise MappingShapeStop(InvalidMapping(index))
    }
    seen[name] = true
    names.push(name)
  }
  names
}

///|
fn mapping_shape_identity(
  root : @decode.Cursor,
  limits : Limits,
) -> String raise MappingShapeStop {
  try {
    let writer = @encode.hashing_writer(
      limits.max_bytes,
      limits.max_nodes,
      limits.max_depth,
    )
    emit_except(root, writer, Some("mapping_contract_cid"))
    let (digest, _, _) = @encode.finish_hash_usage(writer)
    "sha256:" + digest
  } catch {
    _ => raise MappingShapeStop(WorkLimit)
  }
}

///|
/// Validates the closed resolved Mapping body, its self-CID, checked target
/// schema, primary key, and field inventories. Permission-rule selection,
/// conversion laws, row mapping values, current authority, and apply admission
/// are deliberately not conferred by this intermediate proof.
pub fn check_mapping_contract_shapes(
  environment : WireEnvironment,
  limits : Limits,
  max_work : Int32,
  carriers~ : CarrierSchemas? = None,
) -> Result[MappingContractShapes, MappingShapeIssue] {
  if limits.max_bytes < 0 ||
    limits.max_nodes < 0 ||
    limits.max_depth < 0 ||
    limits.max_members < 0 ||
    max_work < 0 {
    return Err(InvalidLimits)
  }
  let count = member_count(environment, MappingContracts)
  if count > limits.max_members {
    return Err(MappingLimit)
  }
  let manifest = if count == 0 {
    { entries: [], }
  } else {
    match check_connector_manifest(environment, limits) {
      Ok(value) => value
      Err(issue) => return Err(Manifest(issue))
    }
  }
  let work = Ref(0)
  let entries = []
  let by_ref : Map[String, Int32] = Map([])
  try {
    for index in 0..<count {
      if work.val >= max_work {
        raise MappingShapeStop(WorkLimit)
      }
      work.val += 1
      let item = member_at(environment, MappingContracts, index).unwrap()
      let root = member_body(item)
      let object = match
        @decode.closed_object(root, [
          "schema", "mapping_ref", "version", "target_ref", "connector_manifest_cid",
          "resource_identity_cid", "target_schema_identity", "target_schema_reference",
          "target_schema", "primary_identity", "writable_fields", "required_fields",
          "conversions", "permission_rules", "required_permissions", "minimum_approval",
          "row_mapping", "mapping_contract_cid", "store_command",
        ]) {
        Ok(value) => value
        Err(_) => raise MappingShapeStop(InvalidMapping(index))
      }
      let version = mapping_shape_text(object, "schema", index)
      if version != "actql.mapping_contract/0.1" &&
        version != "actql.mapping_contract/0.2" {
        raise MappingShapeStop(InvalidMapping(index))
      }
      let mapping_ref = mapping_shape_text(object, "mapping_ref", index)
      if !@contract_ref.valid_mapping_ref(mapping_ref) {
        raise MappingShapeStop(InvalidMapping(index))
      }
      let target_ref = mapping_shape_text(object, "target_ref", index)
      if !target_ref.has_prefix("connector://") {
        raise MappingShapeStop(InvalidMapping(index))
      }
      ignore(mapping_shape_text(object, "version", index))
      // The Mapping belongs to exactly one admitted connector entry, and
      // targets a Resource of that entry's connection.
      let manifest_cid = mapping_shape_cid_text(
        object, "connector_manifest_cid", index,
      )
      guard connector_manifest_entry(manifest, manifest_cid) is Some(entry) else {
        raise MappingShapeStop(ManifestUnresolved(index))
      }
      let prefix = "connector://" + entry.connector_id + "/"
      if !target_ref.has_prefix(prefix) ||
        target_ref.length() == prefix.length() {
        raise MappingShapeStop(ForeignTarget(index))
      }
      ignore(mapping_shape_cid_text(object, "resource_identity_cid", index))
      let cid = mapping_shape_cid_text(object, "mapping_contract_cid", index)
      if cid != mapping_shape_identity(root, limits) {
        raise MappingShapeStop(IdentityMismatch(index))
      }
      let target = mapping_shape_required(object, "target_schema", index)
      let target_cid = mapping_shape_cid_text(
        object, "target_schema_identity", index,
      )
      let expected_target = hash(target, limits, false).0 catch {
          _ => raise MappingShapeStop(WorkLimit)
        }
      match @decode.lookup(object, "target_schema_reference") {
        None =>
          if target_cid != expected_target {
            raise MappingShapeStop(TargetSchemaMismatch(index))
          }
        Some(reference) => {
          let external = match
            @decode.closed_object(reference, ["id", "version", "cid"]) {
            Ok(value) => value
            Err(_) => raise MappingShapeStop(InvalidMapping(index))
          }
          ignore(mapping_shape_text(external, "id", index))
          ignore(mapping_shape_text(external, "version", index))
          if target_cid != mapping_shape_cid_text(external, "cid", index) {
            raise MappingShapeStop(TargetSchemaMismatch(index))
          }
        }
      }
      let contract = match
        @value_contract.read_checked(target, {
          max_nodes: limits.max_nodes,
          max_depth: limits.max_depth,
          max_text_bytes: limits.max_bytes,
        }) {
        Ok(value) => value
        Err(_) => raise MappingShapeStop(InvalidTargetSchema(index))
      }
      let schema = match @row.from_object(contract) {
        Ok(value) => value
        Err(_) => raise MappingShapeStop(InvalidTargetSchema(index))
      }
      let (primary_identity, primary_tuple) = match
        @decode.field(object, "primary_identity") {
        Present(value) if version == "actql.mapping_contract/0.2" => {
          let fields = mapping_tuple_fields(
            value, schema, index, work, max_work,
          )
          mapping_tuple_published_key(
            environment, carriers, entry, target_ref, schema, fields, index, limits,
            work, max_work,
          )
          (None, Some(fields))
        }
        ExplicitNull if version == "actql.mapping_contract/0.1" => (None, None)
        Present(value) if version == "actql.mapping_contract/0.1" =>
          match @decode.text(value) {
            Ok(name) if !name.is_empty() => (Some(name), None)
            _ => raise MappingShapeStop(InvalidMapping(index))
          }
        _ => raise MappingShapeStop(InvalidMapping(index))
      }
      if primary_identity is Some(primary_identity) {
        let primary = match @row.lookup_reference(schema, primary_identity) {
          Some(value) => value
          None => raise MappingShapeStop(InvalidTargetSchema(index))
        }
        let primary_contract = @row.field_contract(primary)
        let schema_object = @decode.open_object(target).unwrap()
        let fields = match @decode.lookup(schema_object, "fields") {
          Some(value) =>
            match @decode.open_object(value) {
              Ok(value) => value
              Err(_) => raise MappingShapeStop(InvalidTargetSchema(index))
            }
          None => raise MappingShapeStop(InvalidTargetSchema(index))
        }
        let primary_wire = match @decode.lookup(fields, primary_identity) {
          Some(value) => @decode.open_object(value).unwrap()
          None => raise MappingShapeStop(InvalidTargetSchema(index))
        }
        let primary_type = mapping_shape_text(primary_wire, "type", index)
        if @decode.lookup(primary_wire, "nullable") is None ||
          @decode.boolean(@decode.lookup(primary_wire, "nullable").unwrap()) !=
          Ok(false) ||
          !["string", "number", "boolean", "date", "timestamp", "decimal"].contains(
            primary_type,
          ) ||
          !@value_contract.key_comparable(primary_contract, primary_contract) {
          raise MappingShapeStop(InvalidTargetSchema(index))
        }
      } else {
        // Validate every permission rule for tuple and collection identities,
        // including unused rules, before exposing the checked Mapping.
        let rules = mapping_shape_required(object, "permission_rules", index)
        guard @decode.array_length(rules) is Some(rule_count) && rule_count > 0 else {
          raise MappingShapeStop(InvalidMapping(index))
        }
        for rule_index in 0..<rule_count {
          if work.val >= max_work {
            raise MappingShapeStop(WorkLimit)
          }
          work.val += 1
          guard @decode.element_at(rules, rule_index) is Some(rule) &&
            @decode.open_object(rule) is Ok(entry) &&
            @decode.lookup(entry, "effect_kind") is Some(kind_node) &&
            @decode.text(kind_node) is Ok(kind) &&
            @decode.lookup(entry, "selector_class") is Some(selector_node) &&
            @decode.text(selector_node) is Ok(selector) else {
            raise MappingShapeStop(InvalidMapping(index))
          }
          let valid = if primary_tuple is Some(_) {
            mapping_tuple_rule(kind, selector)
          } else {
            kind == "create" && selector == "none"
          }
          if !valid {
            raise MappingShapeStop(InvalidMapping(index))
          }
        }
      }
      let writable = mapping_shape_names(
        object, "writable_fields", index, schema, max_work, work,
      )
      let required = mapping_shape_names(
        object, "required_fields", index, schema, max_work, work,
      )
      let writable_index : Map[String, Bool] = Map([])
      for name in writable {
        writable_index[name] = true
      }
      if primary_tuple is Some(fields) {
        mapping_tuple_charge(work, max_work, fields.length())
        if fields.any(name => writable_index.contains(name)) {
          raise MappingShapeStop(InvalidMapping(index))
        }
      }
      for name in required {
        if !writable_index.contains(name) {
          raise MappingShapeStop(InvalidMapping(index))
        }
      }
      for key in ["conversions", "permission_rules", "required_permissions"] {
        if @decode.array_length(mapping_shape_required(object, key, index))
          is None {
          raise MappingShapeStop(InvalidMapping(index))
        }
      }
      if @decode.object_length(
          mapping_shape_required(object, "row_mapping", index),
        )
        is None {
        raise MappingShapeStop(InvalidMapping(index))
      }
      let store_command = read_mapping_store_command(object, index)
      if store_command is Some(_) {
        if primary_tuple is Some(_) {
          raise MappingShapeStop(InvalidMapping(index))
        }
        if max_work - work.val < 4 {
          raise MappingShapeStop(WorkLimit)
        }
        work.val += 4
      }
      let minimum = mapping_shape_text(object, "minimum_approval", index)
      if minimum != "none" && minimum != "required" {
        raise MappingShapeStop(InvalidMapping(index))
      }
      if by_ref.contains(mapping_ref) {
        raise MappingShapeStop(DuplicateMapping(mapping_ref))
      }
      by_ref[mapping_ref] = entries.length()
      entries.push({
        connector: entry,
        store_command,
        item,
        mapping_ref,
        target_ref,
        cid,
        target_schema: schema,
        primary_identity,
        primary_tuple,
        writable_fields: writable,
        required_fields: required,
        approval_required: minimum == "required",
      })
    }
    Ok({ environment, entries, by_ref, work: work.val, })
  } catch {
    MappingShapeStop(issue) => Err(issue)
  }
}
