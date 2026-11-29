///|
/// The original material role comes from the selected File lookup or its
/// checked Result/Preview. A role does not establish current physical custody.
priv enum FileEffectProjectionRole {
  DependencyBody(String)
  PageSchema
  PageResource
  PageContent
  CommandRow
  OrderedAttempts
  OrderedLifecycle
}

///|
priv struct FileEffectProjectionOriginal {
  role : FileEffectProjectionRole
  value : @json.CanonicalValue
}

///|
/// Ordered, already authenticated inputs borrowed from one Native File Run.
/// This value contains DATA only. Its producer owns the physical fences.
struct FileEffectProjectionOriginals {
  values : Array[FileEffectProjectionOriginal]
  by_role : Map[String, Map[String, Int]]
}

///|
pub(all) enum FileEffectProjectionIssue {
  InvalidOriginal
  InvalidProjection
  InvalidExtent
  ChangedIdentity
} derive(Eq, Debug)

///|
let file_effect_projection_ref = "$actql_file_effect_original"

///|
fn file_effect_projection_dependency_kind(kind : String) -> Bool {
  match kind {
    "relation_value"
    | "relation_schema"
    | "native_file_lookup_transport"
    | "native_file_lookup_batch_plan"
    | "request_key_set"
    | "native_file_lookup_request"
    | "native_file_lookup_call_slot"
    | "native_file_lookup_activation"
    | "native_file_lookup_raw_response"
    | "native_file_lookup_attempt_event"
    | "native_file_lookup_adoption" => true
    _ => false
  }
}

///|
fn file_effect_projection_role_key(role : FileEffectProjectionRole) -> String {
  match role {
    DependencyBody(kind) => "dependency:" + kind
    PageSchema => "page-schema"
    PageResource => "page-resource"
    PageContent => "page-content"
    CommandRow => "command-row"
    OrderedAttempts => "ordered-attempts"
    OrderedLifecycle => "ordered-lifecycle"
  }
}

///|
/// Admit an ordered copy of the caller's finite original-body inventory.
/// Later reconstruction checks each reference's allowed occurrence and the
/// independently authenticated digest of the entire reconstructed contract.
fn prepare_file_effect_projection_originals(
  originals : Array[(FileEffectProjectionRole, String)],
  max_bytes : Int,
  max_nodes : Int,
  max_depth : Int,
) -> Result[FileEffectProjectionOriginals, FileEffectProjectionIssue] {
  if originals.length() > 4096 ||
    max_bytes <= 0 ||
    max_nodes <= 0 ||
    max_depth <= 0 {
    return Err(InvalidExtent)
  }
  let by_role : Map[String, Map[String, Int]] = Map([])
  let values = Array(capacity=originals.length())
  for (role, wire) in originals {
    if role is DependencyBody(kind) &&
      !file_effect_projection_dependency_kind(kind) {
      return Err(InvalidOriginal)
    }
    let value = match
      parse_contract_wire(wire, max_bytes, max_nodes, max_depth) {
      Ok(value) if canonical_value_wire(value, max_bytes, max_nodes, max_depth) ==
        Some(wire) => value
      _ => return Err(InvalidOriginal)
    }
    let role_key = file_effect_projection_role_key(role)
    let wires = match by_role.get(role_key) {
      Some(wires) => wires
      None => {
        let wires = Map([])
        by_role[role_key] = wires
        wires
      }
    }
    if !wires.contains(wire) {
      wires[wire] = values.length()
    }
    values.push({ role, value, })
  }
  Ok({ values, by_role, })
}

///|
priv enum FileEffectProjectionPlace {
  Capture
  Context
  Dependencies
  Dependency
  DependencyData(String)
  NestedDependencyFields
  RelationRows
  RelationRow
  RelationResource
  DependencySchema
  Attempts
  Lifecycle
  Results
  ResultRows
  ResultRow
  ResultContent
  Preview
  Members
  Member
  Changes
  Change
  Intended
  IntendedValue
  Inline
}

///|
fn FileEffectProjectionPlace::field(
  place : FileEffectProjectionPlace,
  parent : @json.CanonicalValue,
  name : String,
) -> FileEffectProjectionPlace {
  match (place, name) {
    (Capture, "effect_context") => Context
    (Context, "effect_dependency_inventory") => Dependencies
    (Context, "result_values") => Results
    (Dependency, "body") =>
      match evidence_string(parent, "kind") {
        Some(kind) => DependencyData(kind)
        None => Inline
      }
    (DependencyData("relation_value"), "value") => RelationRows
    (RelationRow, "resource") => RelationResource
    (DependencyData("result_artifact"), "fields") => DependencySchema
    (DependencyData("carrier_schema"), "fields") => DependencySchema
    (DependencyData("carrier_schema"), "body") => NestedDependencyFields
    (NestedDependencyFields, "fields") => DependencySchema
    (DependencyData("lookup_evidence"), "attempts")
    | (DependencyData("acquisition_attempt_receipt"), "attempts") => Attempts
    (DependencyData("acquisition_attempt_receipt"), "lifecycle_evidence") =>
      Lifecycle
    (Results, _) => ResultRows
    (ResultRow, "content") => ResultContent
    (Preview, "effects") => Members
    (Member, "changes") => Changes
    (Change, "intended_changes") => Intended
    (Intended, "value") => IntendedValue
    _ => Inline
  }
}

///|
fn FileEffectProjectionPlace::element(
  place : FileEffectProjectionPlace,
) -> FileEffectProjectionPlace {
  match place {
    Dependencies => Dependency
    RelationRows => RelationRow
    ResultRows => ResultRow
    Members => Member
    Changes => Change
    _ => Inline
  }
}

///|
fn FileEffectProjectionPlace::roles(
  place : FileEffectProjectionPlace,
) -> Array[FileEffectProjectionRole] {
  match place {
    DependencyData(kind) if file_effect_projection_dependency_kind(kind) =>
      [DependencyBody(kind)]
    DependencySchema => [PageSchema]
    RelationRow | IntendedValue => [CommandRow]
    RelationResource => [PageResource]
    ResultContent => [PageContent]
    Attempts => [OrderedAttempts]
    Lifecycle => [OrderedLifecycle]
    _ => []
  }
}

///|
fn file_effect_projection_match(
  originals : FileEffectProjectionOriginals,
  place : FileEffectProjectionPlace,
  value : @json.CanonicalValue,
  limits : (Int, Int, Int),
) -> Int? {
  let roles = place.roles()
  if roles.is_empty() {
    return None
  }
  guard canonical_value_wire(value, limits.0, limits.1, limits.2) is Some(wire) else {
    return None
  }
  for role in roles {
    if originals.by_role.get(file_effect_projection_role_key(role))
      is Some(values) &&
      values.get(wire) is Some(index) {
      return Some(index)
    }
  }
  None
}

///|
fn file_effect_projection_emit(
  writer : @encode.Writer,
  originals : FileEffectProjectionOriginals,
  place : FileEffectProjectionPlace,
  value : @json.CanonicalValue,
  limits : (Int, Int, Int),
  restore : Bool,
) -> Unit raise @encode.EncodeFailure {
  if @json.object_field(value, file_effect_projection_ref) is Some(reference) {
    guard restore &&
      @json.object_field_count(value) == Some(1) &&
      reference is @json.Number(number) &&
      number >= 0.0 &&
      number < originals.values.length().to_double() &&
      number == number.to_int().to_double() &&
      originals.values.get(number.to_int()) is Some(original) &&
      place
      .roles()
      .any(role => {
        file_effect_projection_role_key(role) ==
        file_effect_projection_role_key(original.role)
      }) else {
      raise @encode.InvalidStructure
    }
    @json.emit_value(original.value, writer)
    return
  }
  if !restore &&
    file_effect_projection_match(originals, place, value, limits) is Some(index) {
    @encode.begin_ordered_object(writer)
    @encode.ordered_key(writer, file_effect_projection_ref)
    @encode.number_value(writer, index.to_double())
    @encode.end_object(writer)
    return
  }
  match value {
    @json.Array(values) => {
      @encode.begin_array(writer)
      let next = place.element()
      for index in 0..<@json.array_count(values) {
        file_effect_projection_emit(
          writer,
          originals,
          next,
          @json.array_at(values, index).unwrap(),
          limits,
          restore,
        )
      }
      @encode.end_array(writer)
    }
    @json.Object(fields) => {
      @encode.begin_ordered_object(writer)
      for index in 0..<@json.array_count(fields) {
        let (name, child) = @json.array_at(fields, index).unwrap()
        @encode.ordered_key(writer, name)
        file_effect_projection_emit(
          writer,
          originals,
          place.field(value, name),
          child,
          limits,
          restore,
        )
      }
      @encode.end_object(writer)
    }
    _ => @json.emit_value(value, writer)
  }
}

///|
fn file_effect_projection_transform(
  originals : FileEffectProjectionOriginals,
  value : @json.CanonicalValue,
  preview : Bool,
  limits : (Int, Int, Int),
  restore : Bool,
) -> Result[String, FileEffectProjectionIssue] {
  try {
    let writer = @encode.writer(limits.0, limits.1, limits.2)
    defer @encode.cancel_writer(writer)
    let root = if preview {
      FileEffectProjectionPlace::Preview
    } else {
      Capture
    }
    file_effect_projection_emit(writer, originals, root, value, limits, restore)
    Ok(@encode.finish(writer))
  } catch {
    @encode.OutputLimit => Err(InvalidExtent)
    _ => Err(InvalidProjection)
  }
}

///|
/// Issue only the deterministic, role-limited DATA projection. A successful
/// projection must expand back to the original complete canonical wire.
fn issue_file_effect_capture_projection(
  originals : FileEffectProjectionOriginals,
  original : String,
  preview : Bool,
  limits : (Int, Int, Int),
) -> Result[String, FileEffectProjectionIssue] {
  let value = match
    parse_contract_wire(original, limits.0, limits.1, limits.2) {
    Ok(value) => value
    Err(_) => return Err(InvalidOriginal)
  }
  let projected = match
    file_effect_projection_transform(originals, value, preview, limits, false) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let expected = "sha256:" + @sha.hex(@utf8.encode(original))
  match
    restore_file_effect_capture_projection(
      originals, projected, preview, expected, limits,
    ) {
    Ok(restored) if restored == original => Ok(projected)
    Ok(_) => Err(ChangedIdentity)
    Err(issue) => Err(issue)
  }
}

///|
/// Expand only the same role at each selected occurrence. The caller supplies
/// the wire digest authenticated by the original Checkpoint and Store record.
pub fn restore_file_effect_capture_projection(
  originals : FileEffectProjectionOriginals,
  projected : String,
  preview : Bool,
  wire_digest : String,
  limits : (Int, Int, Int),
) -> Result[String, FileEffectProjectionIssue] {
  let value = match
    parse_contract_wire(projected, limits.0, limits.1, limits.2) {
    Ok(value) => value
    Err(_) => return Err(InvalidProjection)
  }
  match
    file_effect_projection_transform(originals, value, preview, limits, true) {
    Err(issue) => Err(issue)
    Ok(wire) =>
      if "sha256:" + @sha.hex(@utf8.encode(wire)) == wire_digest {
        Ok(wire)
      } else {
        Err(ChangedIdentity)
      }
  }
}
