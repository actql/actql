///|
#derive(Eq, Debug)
pub(all) enum EffectPreviewIdentityIssue {
  PreviewShape(PublicationContractIssue)
  InvalidMember
  RowInventoryMismatch(Int32)
  RowIdentityMismatch(Int32, Int32)
  MemberIdentityMismatch(Int32)
  PreviewIdentityMismatch
  RunBindingMismatch
  AuthoringBindingMismatch
  AuthoringIdentityMismatch
  Encoding
}

///|
#derive(Eq, Debug)
pub(all) enum EffectPreviewResolvedContract {
  Mapping(String, String)
  Command(String, String)
}

///|
/// Distinct authored namespaces. Neither variant grants write authority or
/// implies live custody of the Artifact named by the same Preview member.
#derive(Eq, Debug)
pub(all) enum EffectPreviewRelationSource {
  Result(String)
  TableInput(String)
}

///|
// One scalar per row in the original Preview inventory, never serialized.
let preview_row_not_applicable : Byte = 1

///|
let preview_row_absent_to_present : Byte = 2

///|
let preview_row_present_to_present : Byte = 3

///|
pub struct EffectPreviewIdentity {
  semantic_cid : String
  member_cids : Array[String]
  member_effect_ids : Array[String]
  member_effect_identity_cids : Array[String]
  member_effect_kinds : Array[String]
  member_source_binding_cids : Array[String]
  member_capability_evidence_cids : Array[String]
  member_authority_scope_cids : Array[String]
  member_effect_plan_cids : Array[String?]
  member_relation_sources : Array[EffectPreviewRelationSource?]
  member_result_artifact_cids : Array[String?]
  member_max_items : Array[Int64]
  member_contracts : Array[EffectPreviewResolvedContract]
  member_failure_policies : Array[String]
  member_approvals : Array[String?]
  member_footprints : Array[EffectPreviewFootprintIdentity]
  row_keys : Array[Array[String]]
  row_cids : Array[Array[String]]
  row_indices : Array[Map[String, Int32]]
  row_correlation_wires : Array[Array[String]]
  row_intended_change_states : Array[Array[String]]
  row_intended_value_wires : Array[Array[String]]
  row_guard_version_cids : Array[Array[String]]
  row_transitions : Array[Array[Byte]]
  ordered_row_correlation_wires : Array[Array[String]]
  ordered_row_intended_change_states : Array[Array[String]]
  ordered_row_intended_value_wires : Array[Array[String]]
  row_order : Array[Array[String]]
  run_identity_cid : String
  authoring_context_cid : String
  program_semantics_cid : String
  program_definition_cid : String
  invocation_cid : String
  compiled_plan_cid : String
  check_environment_cid : String
}

///|
/// Retained semantic footprint from the admitted private Preview. This is
/// evidence of what the Preview claims, not proof that a physical request
/// targets these objects or that the complete Effect Set is safe to send.
pub struct EffectPreviewFootprintIdentity {
  kind : String
  provider_namespace : String
  provider_boundary_cid : String
  resource_identity_scheme_cid : String
  resource_kind : String
  provider_object_identity_cids : Array[String]
}

///|
pub fn effect_preview_footprint_kind(
  value : EffectPreviewFootprintIdentity,
) -> String {
  value.kind
}

///|
pub fn effect_preview_footprint_provider_namespace(
  value : EffectPreviewFootprintIdentity,
) -> String {
  value.provider_namespace
}

///|
pub fn effect_preview_footprint_provider_boundary_cid(
  value : EffectPreviewFootprintIdentity,
) -> String {
  value.provider_boundary_cid
}

///|
pub fn effect_preview_footprint_resource_identity_scheme_cid(
  value : EffectPreviewFootprintIdentity,
) -> String {
  value.resource_identity_scheme_cid
}

///|
pub fn effect_preview_footprint_resource_kind(
  value : EffectPreviewFootprintIdentity,
) -> String {
  value.resource_kind
}

///|
pub fn effect_preview_footprint_target_count(
  value : EffectPreviewFootprintIdentity,
) -> Int32 {
  value.provider_object_identity_cids.length()
}

///|
pub fn effect_preview_footprint_target_cid(
  value : EffectPreviewFootprintIdentity,
  index : Int32,
) -> String? {
  value.provider_object_identity_cids.get(index)
}

///|
fn retain_effect_preview_footprint(
  effect : @json.CanonicalValue,
) -> EffectPreviewFootprintIdentity? {
  guard @json.object_field(effect, "write_footprint") is Some(footprint) &&
    @json.object_field(footprint, "kind") is Some(@json.String(kind)) &&
    @json.object_field(footprint, "provider_namespace")
    is Some(@json.String(provider_namespace)) &&
    @json.object_field(footprint, "provider_boundary_cid")
    is Some(@json.String(provider_boundary_cid)) &&
    @json.object_field(footprint, "resource_identity_scheme_cid")
    is Some(@json.String(resource_identity_scheme_cid)) &&
    @json.object_field(footprint, "resource_kind")
    is Some(@json.String(resource_kind)) &&
    @json.object_field(footprint, "provider_object_identity_cids")
    is Some(@json.Array(frozen)) else {
    return None
  }
  let provider_object_identity_cids : Array[String] = []
  for item in @json.array_values(frozen) {
    guard item is @json.String(cid) else { return None }
    provider_object_identity_cids.push(cid)
  }
  Some({
    kind,
    provider_namespace,
    provider_boundary_cid,
    resource_identity_scheme_cid,
    resource_kind,
    provider_object_identity_cids,
  })
}

///|
fn emit_effect_change_semantics(
  value : @json.CanonicalValue,
  writer : @encode.Writer,
) -> Unit raise @encode.EncodeFailure {
  let fields = @json.object_fields(value).unwrap()
  @encode.begin_object(writer)
  for (name, child) in fields {
    if name != "row_idempotency_key" {
      @encode.key(writer, name)
      @json.emit_value(child, writer)
    }
  }
  @encode.end_object(writer)
}

///|
fn emit_effect_member_semantics(
  value : @json.CanonicalValue,
  writer : @encode.Writer,
  identity_override : String?,
) -> Unit raise @encode.EncodeFailure {
  let fields = @json.object_fields(value).unwrap()
  @encode.begin_object(writer)
  for (name, child) in fields {
    if name == "effect_member_preview_cid" && identity_override is None {
      continue
    }
    @encode.key(writer, name)
    if name == "effect_member_preview_cid" {
      @encode.string_value(writer, identity_override.unwrap())
    } else if name == "changes" {
      let changes = match child {
        @json.Array(items) => @json.array_values(items)
        _ => abort("Effect Preview shape admission required")
      }
      @encode.begin_array(writer)
      for change in changes {
        emit_effect_change_semantics(change, writer)
      }
      @encode.end_array(writer)
    } else {
      @json.emit_value(child, writer)
    }
  }
  @encode.end_object(writer)
}

///|
fn effect_member_semantic_cid(
  effect : @json.CanonicalValue,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, EffectPreviewIdentityIssue] {
  let writer = @encode.hashing_writer(max_wire_bytes, max_nodes, max_depth) catch {
    _ => return Err(Encoding)
  }
  let digest = try {
    @encode.begin_object(writer)
    @encode.key(writer, "member")
    emit_effect_member_semantics(effect, writer, None)
    @encode.key(writer, "version")
    @encode.string_value(writer, "actql-effect-member-preview/0.1")
    @encode.end_object(writer)
    @encode.finish_hash(writer)
  } catch {
    _ => return Err(Encoding)
  }
  Ok("sha256:" + digest)
}

///|
fn effect_preview_semantic_cid(
  preview : @json.CanonicalValue,
  member_cids : Array[String],
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, EffectPreviewIdentityIssue] {
  let writer = @encode.hashing_writer(max_wire_bytes, max_nodes, max_depth) catch {
    _ => return Err(Encoding)
  }
  let digest = try {
    @encode.begin_object(writer)
    for (name, child) in @json.object_fields(preview).unwrap() {
      if name == "effect_preview_cid" ||
        name == "run_identity_cid" ||
        name == "authoring_context" {
        continue
      }
      @encode.key(writer, name)
      if name == "effects" {
        let members = match child {
          @json.Array(items) => @json.array_values(items)
          _ => abort("Effect Preview shape admission required")
        }
        @encode.begin_array(writer)
        for index in 0..<members.length() {
          emit_effect_member_semantics(
            members[index],
            writer,
            Some(member_cids[index]),
          )
        }
        @encode.end_array(writer)
      } else {
        @json.emit_value(child, writer)
      }
    }
    @encode.end_object(writer)
    @encode.finish_hash(writer)
  } catch {
    _ => return Err(Encoding)
  }
  Ok("sha256:" + digest)
}

///|
fn effect_preview_row_cid(
  preview : @json.CanonicalValue,
  effect : @json.CanonicalValue,
  change : @json.CanonicalValue,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, EffectPreviewIdentityIssue] {
  guard @json.object_field(preview, "program_definition_cid") is Some(program) &&
    @json.object_field(preview, "invocation_cid") is Some(invocation) &&
    @json.object_field(effect, "effect_identity_cid") is Some(effect_identity) &&
    @json.object_field(effect, "effect_kind") is Some(@json.String(operation)) &&
    @json.object_field(effect, "preview_strength")
    is Some(@json.String(strength)) &&
    @json.object_field(change, "target_row_identity") is Some(target) &&
    @json.object_field(change, "target_guard") is Some(guard_value) &&
    @json.object_field(change, "intended_changes") is Some(intended) &&
    @json.object_field(change, "before") is Some(before) &&
    @json.object_field(change, "after") is Some(after) else {
    return Err(InvalidMember)
  }
  let contract = if operation == "command" {
    @json.object_field(effect, "resolved_command_contract_cid")
  } else {
    @json.object_field(effect, "resolved_mapping_contract_cid")
  }
  guard contract is Some(resolved_contract) else { return Err(InvalidMember) }
  guard @json.object_field(guard_value, "state")
    is Some(@json.String(guard_state)) &&
    @json.object_field(intended, "state") is Some(@json.String(intended_state)) else {
    return Err(InvalidMember)
  }
  let guarded_preview = strength == "full_diff" || strength == "targeted"
  let before_present = match @json.object_field(before, "state") {
    Some(@json.String("present")) => true
    _ => false
  }
  let update_side_upsert = operation == "upsert" && before_present
  if (
      guarded_preview &&
      (operation == "update" || operation == "delete" || update_side_upsert) &&
      guard_state != "version"
    ) ||
    (operation == "create" && guard_state != "not_applicable") ||
    (operation == "delete" && intended_state != "not_applicable") ||
    (
      operation != "delete" &&
      operation != "command" &&
      intended_state != "present"
    ) {
    return Err(InvalidMember)
  }
  let writer = @encode.hashing_writer(max_wire_bytes, max_nodes, max_depth) catch {
    _ => return Err(Encoding)
  }
  let digest = try {
    @encode.begin_object(writer)
    @encode.key(writer, "after")
    @json.emit_value(after, writer)
    @encode.key(writer, "before")
    @json.emit_value(before, writer)
    @encode.key(writer, "effect_identity_cid")
    @json.emit_value(effect_identity, writer)
    @encode.key(writer, "intended_changes")
    @json.emit_value(intended, writer)
    @encode.key(writer, "invocation_cid")
    @json.emit_value(invocation, writer)
    @encode.key(writer, "operation")
    @encode.string_value(writer, operation)
    @encode.key(writer, "preview_strength")
    @encode.string_value(writer, strength)
    @encode.key(writer, "program_definition_cid")
    @json.emit_value(program, writer)
    @encode.key(writer, "resolved_contract_cid")
    @json.emit_value(resolved_contract, writer)
    @encode.key(writer, "target_guard")
    @json.emit_value(guard_value, writer)
    @encode.key(writer, "target_row_identity")
    @json.emit_value(target, writer)
    @encode.key(writer, "version")
    @encode.string_value(writer, "actql-effect-preview-row/0.1")
    @encode.end_object(writer)
    @encode.finish_hash(writer)
  } catch {
    _ => return Err(Encoding)
  }
  Ok("sha256:" + digest)
}

///|
/// Derive row identities before sealing member and set identities. Supplied
/// row CIDs are placeholders here; admission compares them separately.
pub fn derive_effect_preview_row_identities(
  wire : String,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[Array[Array[String]], EffectPreviewIdentityIssue] {
  let preview = match
    parse_effect_preview_shape(wire, max_wire_bytes, max_nodes, max_depth) {
    Ok(value) => value
    Err(issue) => return Err(PreviewShape(issue))
  }
  derive_effect_preview_row_identities_original(
    preview, max_wire_bytes, max_nodes, max_depth,
  )
}

///|
// The caller has admitted this exact immutable Preview shape. Authoring can
// derive row identities beside the template without retaining a second tree.
fn derive_effect_preview_row_identities_original(
  preview : @json.CanonicalValue,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[Array[Array[String]], EffectPreviewIdentityIssue] {
  let members = match @json.object_field(preview, "effects") {
    Some(@json.Array(items)) => @json.array_values(items)
    _ => return Err(InvalidMember)
  }
  let row_cids : Array[Array[String]] = []
  for effect in members {
    let changes = match @json.object_field(effect, "changes") {
      Some(@json.Array(items)) => @json.array_values(items)
      _ => return Err(InvalidMember)
    }
    let rows : Array[String] = []
    for change in changes {
      let cid = match
        effect_preview_row_cid(
          preview, effect, change, max_wire_bytes, max_nodes, max_depth,
        ) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      rows.push(cid)
    }
    row_cids.push(rows)
  }
  Ok(row_cids)
}

///|
fn authored_effect_preview_row_order(
  effect : @json.CanonicalValue,
  changes : @json.FrozenArray[@json.CanonicalValue],
  rows : Array[String],
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[Array[String], EffectPreviewIdentityIssue] {
  let kind = @json.object_field(effect, "effect_kind")
  guard kind is Some(@json.String("update")) ||
    kind is Some(@json.String("upsert")) ||
    kind is Some(@json.String("delete")) else {
    return Ok(rows)
  }
  let targets = []
  for index in 0..<rows.length() {
    let change = @json.array_at(changes, index).unwrap()
    guard @json.object_field(change, "target_row_identity") is Some(target) else {
      return Err(InvalidMember)
    }
    targets.push(target)
  }
  derive_effect_target_canonical_row_inventory(
    targets,
    rows.length(),
    max_wire_bytes,
    max_nodes,
    max_depth,
  ).map(order => order.map(index => rows[index]))
}

///|
// The existing bounded builder owns only the new array. The measured children
// stay immutable and keep the same backing as the admitted template.
fn authored_effect_preview_array(
  values : Array[@json.CanonicalValue],
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> @json.CanonicalValue raise @encode.EncodeFailure {
  let material = @json.start_material(max_wire_bytes, max_nodes, max_depth)
  defer @json.cancel_material(material)
  @json.material_begin_array(material)
  for value in values {
    @json.material_value(material, value)
    while !@json.advance_material(material) {

    }
  }
  @json.material_end_array(material)
  @json.finish_material(material).0
}

///|
// Replace only the fields assigned by the semantic author. Keep the original
// source enumeration in changes and the separately ordered dispatch inventory.
fn patch_authored_effect_preview_rows(
  preview : @json.CanonicalValue,
  row_cids : Array[Array[String]],
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[@json.CanonicalValue, EffectPreviewIdentityIssue] {
  guard @json.object_field(preview, "effects") is Some(@json.Array(effects)) &&
    @json.array_count(effects) == row_cids.length() else {
    return Err(InvalidMember)
  }
  let members = []
  try {
    for index, rows in row_cids {
      let effect = @json.array_at(effects, index).unwrap()
      guard @json.object_field(effect, "changes") is Some(@json.Array(changes)) &&
        @json.array_count(changes) == rows.length() else {
        return Err(InvalidMember)
      }
      let order = match
        authored_effect_preview_row_order(
          effect, changes, rows, max_wire_bytes, max_nodes, max_depth,
        ) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      let patched = []
      for row, cid in rows {
        let change = @json.array_at(changes, row).unwrap()
        let digest = @json.from_json(
          Json::string(cid),
          1,
          0,
          71,
          data_keys=true,
        )
        guard @json.object_with_replaced_fields(change, [
            ("row_idempotency_key", digest),
            ("row_preview_cid", digest),
          ])
          is Some(value) else {
          return Err(InvalidMember)
        }
        patched.push(value)
      }
      let changes = authored_effect_preview_array(
        patched, max_wire_bytes, max_nodes, max_depth,
      )
      let ordered = []
      for cid in order {
        ordered.push(
          @json.from_json(Json::string(cid), 1, 0, 71, data_keys=true),
        )
      }
      let order = authored_effect_preview_array(
        ordered, max_wire_bytes, max_nodes, max_depth,
      )
      guard @json.object_with_replaced_fields(effect, [
          ("changes", changes),
          ("row_order", order),
        ])
        is Some(value) else {
        return Err(InvalidMember)
      }
      members.push(value)
    }
    let effects = authored_effect_preview_array(
      members, max_wire_bytes, max_nodes, max_depth,
    )
    guard @json.object_with_replaced_fields(preview, [("effects", effects)])
      is Some(value) else {
      return Err(InvalidMember)
    }
    // The old intermediate writer imposed the aggregate bounds across the
    // whole root. Reuse the same measurement on this already canonical tree.
    ignore(@json.measure_value(value, max_wire_bytes, max_nodes, max_depth))
    Ok(value)
  } catch {
    _ => Err(Encoding)
  }
}

///|
/// Emit the admitted Preview shape with MoonBit-derived row, member and set
/// identities. A missing key inventory uses distinct row CIDs only as
/// temporary placeholders; completion replaces them with dispatch keys.
fn emit_authored_effect_preview(
  preview : @json.CanonicalValue,
  rows : Array[Array[String]],
  member_cids : Array[String]?,
  preview_cid : String?,
  key_cids : Array[Array[String]]?,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  reuse_row_order~ : Bool = false,
) -> Result[(String, Int32, Int32, Int32), EffectPreviewIdentityIssue] {
  let writer = @encode.writer(max_wire_bytes, max_nodes, max_depth) catch {
    _ => return Err(Encoding)
  }
  defer @encode.cancel_writer(writer)
  try {
    @encode.begin_ordered_object(writer)
    for (name, child) in @json.object_fields(preview).unwrap() {
      @encode.ordered_key(writer, name)
      if name == "effect_preview_cid" && preview_cid is Some(cid) {
        @encode.string_value(writer, cid)
      } else if name == "effects" {
        let members = match child {
          @json.Array(items) => items
          _ => return Err(InvalidMember)
        }
        let member_count = @json.array_count(members)
        if member_count != rows.length() ||
          member_cids
          .map(values => values.length() != member_count)
          .unwrap_or(false) ||
          key_cids
          .map(values => values.length() != member_count)
          .unwrap_or(false) {
          return Err(InvalidMember)
        }
        @encode.begin_array(writer)
        for member_index in 0..<member_count {
          let effect = @json.array_at(members, member_index).unwrap()
          let changes = match @json.object_field(effect, "changes") {
            Some(@json.Array(items)) => items
            _ => return Err(InvalidMember)
          }
          let row_count = @json.array_count(changes)
          if row_count != rows[member_index].length() ||
            key_cids
            .map(values => values[member_index].length() != row_count)
            .unwrap_or(false) {
            return Err(InvalidMember)
          }
          @encode.begin_ordered_object(writer)
          for
            (member_name, member_child) in @json.object_fields(effect).unwrap() {
            @encode.ordered_key(writer, member_name)
            if member_name == "effect_member_preview_cid" &&
              member_cids is Some(cids) {
              @encode.string_value(writer, cids[member_index])
            } else if member_name == "row_order" && !reuse_row_order {
              // Changes retain source/Plan enumeration. Dispatch order is a
              // separate canonical inventory of the same original rows.
              let order = match
                authored_effect_preview_row_order(
                  effect,
                  changes,
                  rows[member_index],
                  max_wire_bytes,
                  max_nodes,
                  max_depth,
                ) {
                Ok(value) => value
                Err(issue) => return Err(issue)
              }
              @encode.begin_array(writer)
              for cid in order {
                @encode.string_value(writer, cid)
              }
              @encode.end_array(writer)
            } else if member_name == "changes" {
              @encode.begin_array(writer)
              for row_index in 0..<row_count {
                @encode.begin_ordered_object(writer)
                for
                  (change_name, change_child) in @json.object_fields(
                    @json.array_at(changes, row_index).unwrap(),
                  ).unwrap() {
                  @encode.ordered_key(writer, change_name)
                  if change_name == "row_preview_cid" {
                    @encode.string_value(writer, rows[member_index][row_index])
                  } else if change_name == "row_idempotency_key" {
                    let key = match key_cids {
                      Some(values) => values[member_index][row_index]
                      None => rows[member_index][row_index]
                    }
                    @encode.string_value(writer, key)
                  } else {
                    @json.emit_value(change_child, writer)
                  }
                }
                @encode.end_object(writer)
              }
              @encode.end_array(writer)
            } else {
              @json.emit_value(member_child, writer)
            }
          }
          @encode.end_object(writer)
        }
        @encode.end_array(writer)
      } else {
        @json.emit_value(child, writer)
      }
    }
    @encode.end_object(writer)
    Ok(@encode.finish_text_usage(writer))
  } catch {
    _ => Err(Encoding)
  }
}

///|
/// Seal the semantic row -> member -> set identity chain. Dispatch keys are
/// excluded from that chain and must be completed before apply admission.
pub fn author_effect_preview_semantic_wire(
  template_wire : String,
  expected_run_identity_cid : String,
  expected_authoring_context_cid : String,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[(String, EffectPreviewIdentity), EffectPreviewIdentityIssue] {
  prepare_authored_effect_preview(
    template_wire, expected_run_identity_cid, expected_authoring_context_cid, max_wire_bytes,
    max_nodes, max_depth,
  ).map(value => (value.wire, value.identity))
}

///|
/// The admitted semantic Preview and the original codec policy used by
/// dispatch completion.
struct AuthoredEffectPreview {
  wire : String
  identity : EffectPreviewIdentity
  max_wire_bytes : Int32
  max_nodes : Int32
  max_depth : Int32
}

///|
pub fn prepare_authored_effect_preview(
  template_wire : String,
  expected_run_identity_cid : String,
  expected_authoring_context_cid : String,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[AuthoredEffectPreview, EffectPreviewIdentityIssue] {
  // Return only the emitted wire across the full final admission boundary.
  let (wire, _, _, _) = {
    let template = match
      parse_effect_preview_shape(
        template_wire, max_wire_bytes, max_nodes, max_depth,
      ) {
      Ok(value) => value
      Err(issue) => return Err(PreviewShape(issue))
    }
    let rows = match
      derive_effect_preview_row_identities_original(
        template, max_wire_bytes, max_nodes, max_depth,
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    let patched = match
      patch_authored_effect_preview_rows(
        template, rows, max_wire_bytes, max_nodes, max_depth,
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    if !validate_generated_protocol_shape(
        "effect_preview", patched, true, max_wire_bytes, max_nodes, max_depth,
      ) {
      return Err(PreviewShape(InvalidField("effect_preview")))
    }
    let (preview_cid, member_cids) = match
      derive_effect_preview_canonical_identities(
        patched, max_wire_bytes, max_nodes, max_depth,
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    match
      emit_authored_effect_preview(
        patched,
        rows,
        Some(member_cids),
        Some(preview_cid),
        None,
        max_wire_bytes,
        max_nodes,
        max_depth,
        reuse_row_order=true,
      ) {
      Ok(emission) => emission
      Err(issue) => return Err(issue)
    }
  }
  match
    admit_effect_preview_identity(
      wire, expected_run_identity_cid, expected_authoring_context_cid, max_wire_bytes,
      max_nodes, max_depth,
    ) {
    Ok(identity) =>
      Ok({ wire, identity, max_wire_bytes, max_nodes, max_depth, })
    Err(issue) => Err(issue)
  }
}

///|
pub fn authored_effect_preview_identity(
  value : AuthoredEffectPreview,
) -> EffectPreviewIdentity {
  value.identity
}

///|
/// Dispatch-completed bytes and usage from the same original text writer.
/// Admission still checks the whole completed Preview under its original codec.
struct PreparedEffectPreviewDispatch {
  wire : String
  bytes : Int32
  nodes : Int32
  depth : Int32
  original : AuthoredEffectPreview
}

///|
/// Only dispatch keys change. Borrow the original row order. The parsed
/// semantic tree and emitter scratch end before returning the completed wire.
pub fn prepare_effect_preview_dispatch_completion(
  original : AuthoredEffectPreview,
  key_cids : Array[Array[String]],
) -> Result[PreparedEffectPreviewDispatch, EffectPreviewIdentityIssue] {
  let semantic = match
    parse_contract_wire(
      original.wire,
      original.max_wire_bytes,
      original.max_nodes,
      original.max_depth,
      data_keys=true,
    ) {
    Ok(value) => value
    Err(issue) => return Err(PreviewShape(issue))
  }
  emit_authored_effect_preview(
    semantic,
    original.identity.row_cids,
    Some(original.identity.member_cids),
    Some(original.identity.semantic_cid),
    Some(key_cids),
    original.max_wire_bytes,
    original.max_nodes,
    original.max_depth,
    reuse_row_order=true,
  ).map(value => {
    let (wire, bytes, nodes, depth) = value
    { wire, bytes, nodes, depth, original, }
  })
}

///|
pub fn prepared_effect_preview_dispatch_usage(
  value : PreparedEffectPreviewDispatch,
) -> (Int32, Int32, Int32) {
  (value.bytes, value.nodes, value.depth)
}

///|
pub fn admit_prepared_effect_preview_dispatch(
  value : PreparedEffectPreviewDispatch,
) -> Result[(String, EffectPreviewIdentity), EffectPreviewIdentityIssue] {
  let original = value.original
  admit_effect_preview_identity(
    value.wire,
    original.identity.run_identity_cid,
    original.identity.authoring_context_cid,
    original.max_wire_bytes,
    original.max_nodes,
    original.max_depth,
  ).map(identity => (value.wire, identity))
}

///|
/// Complete only the non-semantic dispatch-key fields after the Preview CID
/// is fixed. Re-admit the unchanged semantic chain before returning wire.
pub fn complete_effect_preview_dispatch_keys(
  semantic_wire : String,
  key_cids : Array[Array[String]],
  expected_run_identity_cid : String,
  expected_authoring_context_cid : String,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, EffectPreviewIdentityIssue] {
  complete_effect_preview_dispatch_keys_with_identity(
    semantic_wire, key_cids, expected_run_identity_cid, expected_authoring_context_cid,
    max_wire_bytes, max_nodes, max_depth,
  ).map(value => value.0)
}

///|
/// Return the completed wire with its exact admitted identity so the caller
/// can check dispatch bindings without decoding the completed wire again.
pub fn complete_effect_preview_dispatch_keys_with_identity(
  semantic_wire : String,
  key_cids : Array[Array[String]],
  expected_run_identity_cid : String,
  expected_authoring_context_cid : String,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[(String, EffectPreviewIdentity), EffectPreviewIdentityIssue] {
  let semantic = match
    parse_effect_preview_shape(
      semantic_wire, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(PreviewShape(issue))
  }
  let identity = match
    admit_effect_preview_identity_original(
      semantic, expected_run_identity_cid, expected_authoring_context_cid, max_wire_bytes,
      max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let (wire, _, _, _) = match
    emit_authored_effect_preview(
      semantic,
      identity.row_cids,
      Some(identity.member_cids),
      Some(effect_preview_semantic_identity(identity)),
      Some(key_cids),
      max_wire_bytes,
      max_nodes,
      max_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  match
    admit_effect_preview_identity(
      wire,
      identity.run_identity_cid,
      identity.authoring_context_cid,
      max_wire_bytes,
      max_nodes,
      max_depth,
    ) {
    Ok(original) => Ok((wire, original))
    Err(issue) => Err(issue)
  }
}

///|
fn effect_member_row_inventory(
  preview : @json.CanonicalValue,
  effect : @json.CanonicalValue,
  index : Int32,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  insert_unique~ : (Set[String], String) -> Bool = Set::insert_and_check,
  take_row~ : (Set[String], String) -> Bool = Set::remove_and_check,
) -> Result[
  (
    Array[String],
    Array[String],
    Array[String],
    Array[String],
    Array[String],
    Array[String],
    Array[String],
    Array[Byte],
  ),
  EffectPreviewIdentityIssue,
] {
  let changes = match @json.object_field(effect, "changes") {
    Some(@json.Array(items)) => @json.array_values(items)
    _ => return Err(InvalidMember)
  }
  if @json.object_field(effect, "effect_kind") is Some(@json.String("create")) {
    let after_wires : Array[String] = []
    for change in changes {
      guard @json.object_field(change, "after") is Some(after) else {
        return Err(InvalidMember)
      }
      let wire = @json.stringify_value(
        after, max_wire_bytes, max_nodes, max_depth,
      ) catch {
        _ => return Err(Encoding)
      }
      after_wires.push(wire)
    }
    let inventory = match
      derive_effect_create_row_inventory(
        after_wires,
        changes.length(),
        max_wire_bytes,
        max_nodes,
        max_depth,
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    for position in 0..<changes.length() {
      let (source_index, expected) = inventory[position]
      if source_index != position {
        return Err(RowInventoryMismatch(index))
      }
      guard @json.object_field(changes[position], "target_row_identity")
        is Some(actual) else {
        return Err(InvalidMember)
      }
      let actual_wire = @json.stringify_value(
        actual, max_wire_bytes, max_nodes, max_depth,
      ) catch {
        _ => return Err(Encoding)
      }
      if actual_wire != expected {
        return Err(RowIdentityMismatch(index, position))
      }
    }
  }
  guard @json.object_field(effect, "count") is Some(@json.Number(count)) &&
    @json.object_field(effect, "max_items") is Some(@json.Number(max_items)) &&
    count == changes.length().to_double() &&
    count <= max_items &&
    @json.object_field(effect, "row_order") is Some(@json.Array(order_frozen)) else {
    return Err(RowInventoryMismatch(index))
  }
  let keys : Array[String] = []
  let rows : Array[String] = []
  let seen_rows : Set[String] = Set([])
  let seen_keys : Set[String] = Set([])
  let correlations : Array[String] = []
  let intended_states : Array[String] = []
  let intended_values : Array[String] = []
  let guard_versions : Array[String] = []
  let transitions : Array[Byte] = []
  for row_index in 0..<changes.length() {
    let change = changes[row_index]
    match
      (
        @json.object_field(change, "row_preview_cid"),
        @json.object_field(change, "row_idempotency_key"),
      ) {
      (Some(@json.String(row)), Some(@json.String(key))) => {
        let derived = match
          effect_preview_row_cid(
            preview, effect, change, max_wire_bytes, max_nodes, max_depth,
          ) {
          Ok(value) => value
          Err(issue) => return Err(issue)
        }
        if derived != row {
          return Err(RowIdentityMismatch(index, row_index))
        }
        if !insert_unique(seen_rows, row) || !insert_unique(seen_keys, key) {
          return Err(RowInventoryMismatch(index))
        }
        rows.push(row)
        keys.push(key)
        let target = match @json.object_field(change, "target_row_identity") {
          Some(value) => value
          None => return Err(InvalidMember)
        }
        let correlation = @json.stringify_value(
          target, max_wire_bytes, max_nodes, max_depth,
        ) catch {
          _ => return Err(Encoding)
        }
        correlations.push(correlation)
        let intended_value = match
          @json.object_field(change, "intended_changes") {
          Some(intended) => {
            let state = match @json.object_field(intended, "state") {
              Some(@json.String(state)) => state
              _ => return Err(InvalidMember)
            }
            intended_states.push(state)
            match @json.object_field(intended, "value") {
              Some(value) =>
                @json.stringify_value(
                  value, max_wire_bytes, max_nodes, max_depth,
                ) catch {
                  _ => return Err(Encoding)
                }
              None => ""
            }
          }
          None => return Err(InvalidMember)
        }
        intended_values.push(intended_value)
        let guard_version = match @json.object_field(change, "target_guard") {
          Some(guard_value) =>
            match @json.object_field(guard_value, "state") {
              Some(@json.String("version")) =>
                match @json.object_field(guard_value, "version_cid") {
                  Some(@json.String(version_cid)) => version_cid
                  _ => return Err(InvalidMember)
                }
              Some(@json.String("not_applicable")) => ""
              _ => return Err(InvalidMember)
            }
          None => return Err(InvalidMember)
        }
        guard_versions.push(guard_version)
        let before = @json.object_field(change, "before").unwrap()
        let after = @json.object_field(change, "after").unwrap()
        transitions.push(
          match
            (
              @json.object_field(before, "state"),
              @json.object_field(after, "state"),
            ) {
            (
              Some(@json.String("not_applicable")),
              Some(@json.String("not_applicable")),
            ) => preview_row_not_applicable
            (Some(@json.String("absent")), Some(@json.String("present"))) =>
              preview_row_absent_to_present
            (Some(@json.String("present")), Some(@json.String("present"))) =>
              preview_row_present_to_present
            _ => 0
          },
        )
      }
      _ => return Err(InvalidMember)
    }
  }
  let supplied_order = @json.array_values(order_frozen)
  if supplied_order.length() != rows.length() {
    return Err(RowInventoryMismatch(index))
  }
  let order : Array[String] = []
  for value in supplied_order {
    match value {
      @json.String(row) => {
        // A foreign or repeated row cannot remove an unconsumed entry.
        if !take_row(seen_rows, row) {
          return Err(RowInventoryMismatch(index))
        }
        order.push(row)
      }
      _ => return Err(RowInventoryMismatch(index))
    }
  }
  Ok(
    (
      keys, rows, order, correlations, intended_states, intended_values, guard_versions,
      transitions,
    ),
  )
}

///|
/// Return independently derived identities after complete 0.1 shape
/// admission. Derived row keys are excluded from both semantic preimages,
/// but remain required transport fields and must be checked at apply.
pub fn derive_effect_preview_identities(
  wire : String,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[(String, Array[String]), EffectPreviewIdentityIssue] {
  let preview = match
    parse_effect_preview_shape(wire, max_wire_bytes, max_nodes, max_depth) {
    Ok(value) => value
    Err(issue) => return Err(PreviewShape(issue))
  }
  let members = match @json.object_field(preview, "effects") {
    Some(@json.Array(items)) => @json.array_values(items)
    _ => return Err(InvalidMember)
  }
  let cids = []
  let seen_effect_ids : Map[String, Bool] = Map([])
  let seen_effect_identities : Map[String, Bool] = Map([])
  for index in 0..<members.length() {
    let effect = members[index]
    let effect_id = match @json.object_field(effect, "effect_id") {
      Some(@json.String(value)) => value
      _ => return Err(InvalidMember)
    }
    if seen_effect_ids.contains(effect_id) {
      return Err(InvalidMember)
    }
    seen_effect_ids[effect_id] = true
    let effect_identity = match
      @json.object_field(effect, "effect_identity_cid") {
      Some(@json.String(value)) => value
      _ => return Err(InvalidMember)
    }
    if seen_effect_identities.contains(effect_identity) {
      return Err(InvalidMember)
    }
    seen_effect_identities[effect_identity] = true
    match
      effect_member_row_inventory(
        preview, effect, index, max_wire_bytes, max_nodes, max_depth,
      ) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
    let cid = match
      effect_member_semantic_cid(effect, max_wire_bytes, max_nodes, max_depth) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    cids.push(cid)
  }
  let cid = match
    effect_preview_semantic_cid(
      preview, cids, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  Ok((cid, cids))
}

///|
/// Identity admission does not confer apply authority. Exact Run and
/// Authoring Context bindings are checked separately from the semantic CID.
pub fn admit_effect_preview_identity(
  wire : String,
  expected_run_identity_cid : String,
  expected_authoring_context_cid : String,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[EffectPreviewIdentity, EffectPreviewIdentityIssue] {
  let preview = match
    parse_effect_preview_shape(wire, max_wire_bytes, max_nodes, max_depth) {
    Ok(value) => value
    Err(issue) => return Err(PreviewShape(issue))
  }
  admit_effect_preview_identity_original(
    preview, expected_run_identity_cid, expected_authoring_context_cid, max_wire_bytes,
    max_nodes, max_depth,
  )
}

///|
/// Admit once and retain the SAME canonical Preview for a saved application.
/// The body is historical DATA; it grants no execution or target authority.
pub fn admit_effect_preview_identity_with_original(
  wire : String,
  expected_run_identity_cid : String,
  expected_authoring_context_cid : String,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  (EffectPreviewIdentity, @json.CanonicalValue),
  EffectPreviewIdentityIssue,
] {
  let preview = match
    parse_effect_preview_shape(wire, max_wire_bytes, max_nodes, max_depth) {
    Ok(value) => value
    Err(issue) => return Err(PreviewShape(issue))
  }
  admit_effect_preview_identity_original(
    preview, expected_run_identity_cid, expected_authoring_context_cid, max_wire_bytes,
    max_nodes, max_depth,
  ).map(identity => (identity, preview))
}

///|
/// Admit the original funded cursor without parsing its wire again. Exact
/// canonical wire, complete shape and all Run/member/row identities use the
/// existing owners. The returned same root is DATA, never apply authority.
pub fn admit_effect_preview_identity_cursor_with_original(
  wire : String,
  cursor : @decode.Cursor,
  expected_run_identity_cid : String,
  expected_authoring_context_cid : String,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  (EffectPreviewIdentity, @json.CanonicalValue),
  EffectPreviewIdentityIssue,
] {
  if max_wire_bytes < 1 || max_nodes < 1 || max_depth < 1 {
    return Err(PreviewShape(InvalidLimits))
  }
  let admission = @json.start_cursor_admission(
    cursor,
    max_nodes,
    max_depth,
    max_wire_bytes,
    max_wire_bytes,
    data_keys=true,
  ).unwrap_or_else(() => abort("Checked cursor admission limits"))
  defer @json.cancel_cursor_admission(admission)
  let root = while true {
    match @json.advance_cursor_admission(admission) {
      @json.CursorAdmissionContinue => continue
      @json.CursorAdmissionComplete(value, _, _) => break value
      _ => return Err(PreviewShape(InvalidWire))
    }
  } nobreak {
    return Err(PreviewShape(InvalidWire))
  }
  let preview = match
    check_effect_preview_shape_original(
      wire, root, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(PreviewShape(issue))
  }
  admit_effect_preview_identity_original(
    preview, expected_run_identity_cid, expected_authoring_context_cid, max_wire_bytes,
    max_nodes, max_depth,
  ).map(identity => (identity, preview))
}

///|
// Both wire entrances use this SAME shape-admitted original. Retaining the
// canonical tree is an explicit caller choice, not another semantic check.
fn admit_effect_preview_identity_original(
  preview : @json.CanonicalValue,
  expected_run_identity_cid : String,
  expected_authoring_context_cid : String,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  insert_unique~ : (Set[String], String) -> Bool = Set::insert_and_check,
  take_row~ : (Set[String], String) -> Bool = Set::remove_and_check,
  lookup_row~ : (Map[String, Int32], String) -> Int32? = Map::get,
) -> Result[EffectPreviewIdentity, EffectPreviewIdentityIssue] {
  let members = match @json.object_field(preview, "effects") {
    Some(@json.Array(items)) => @json.array_values(items)
    _ => return Err(InvalidMember)
  }
  let cids = []
  let row_keys : Array[Array[String]] = []
  let member_effect_ids : Array[String] = []
  let member_effect_identity_cids : Array[String] = []
  let member_effect_kinds : Array[String] = []
  let member_source_binding_cids : Array[String] = []
  let member_capability_evidence_cids : Array[String] = []
  let member_authority_scope_cids : Array[String] = []
  let member_effect_plan_cids : Array[String?] = []
  let member_relation_sources : Array[EffectPreviewRelationSource?] = []
  let member_result_artifact_cids : Array[String?] = []
  let member_max_items : Array[Int64] = []
  let member_contracts : Array[EffectPreviewResolvedContract] = []
  let member_failure_policies : Array[String] = []
  let member_approvals : Array[String?] = []
  let member_footprints : Array[EffectPreviewFootprintIdentity] = []
  let seen_effect_ids : Map[String, Bool] = Map([])
  let seen_effect_identities : Map[String, Bool] = Map([])
  let row_cids : Array[Array[String]] = []
  let row_indices : Array[Map[String, Int32]] = []
  let row_correlation_wires : Array[Array[String]] = []
  let row_intended_change_states : Array[Array[String]] = []
  let row_intended_value_wires : Array[Array[String]] = []
  let row_guard_version_cids : Array[Array[String]] = []
  let row_transitions : Array[Array[Byte]] = []
  let ordered_row_correlation_wires : Array[Array[String]] = []
  let ordered_row_intended_change_states : Array[Array[String]] = []
  let ordered_row_intended_value_wires : Array[Array[String]] = []
  let row_order : Array[Array[String]] = []
  for index in 0..<members.length() {
    let effect = members[index]
    let effect_id = match @json.object_field(effect, "effect_id") {
      Some(@json.String(value)) => value
      _ => return Err(InvalidMember)
    }
    if seen_effect_ids.contains(effect_id) {
      return Err(InvalidMember)
    }
    seen_effect_ids[effect_id] = true
    let effect_identity = match
      @json.object_field(effect, "effect_identity_cid") {
      Some(@json.String(value)) => value
      _ => return Err(InvalidMember)
    }
    if seen_effect_identities.contains(effect_identity) {
      return Err(InvalidMember)
    }
    seen_effect_identities[effect_identity] = true
    member_effect_ids.push(effect_id)
    member_effect_identity_cids.push(effect_identity)
    let effect_kind = match @json.object_field(effect, "effect_kind") {
      Some(@json.String(value)) => value
      _ => return Err(InvalidMember)
    }
    member_effect_kinds.push(effect_kind)
    guard @json.object_field(effect, "source_binding_cid")
      is Some(@json.String(source_binding_cid)) &&
      @json.object_field(effect, "capability_evidence_cid")
      is Some(@json.String(capability_evidence_cid)) &&
      @json.object_field(effect, "authority_scope_cid")
      is Some(@json.String(authority_scope_cid)) else {
      return Err(InvalidMember)
    }
    member_source_binding_cids.push(source_binding_cid)
    member_capability_evidence_cids.push(capability_evidence_cid)
    member_authority_scope_cids.push(authority_scope_cid)
    member_effect_plan_cids.push(
      optional_string(@json.object_field(effect, "effect_plan_logical_cid")),
    )
    let source_result = optional_string(
      @json.object_field(effect, "source_result"),
    )
    let table_input = optional_string(
      @json.object_field(effect, "source_table_input"),
    )
    let artifact_cid = optional_string(
      @json.object_field(effect, "result_artifact_cid"),
    )
    if (source_result is Some(_) && table_input is Some(_)) ||
      (table_input is Some(_) && effect_kind != "store") ||
      (source_result is Some(_) || table_input is Some(_)) !=
      (artifact_cid is Some(_)) {
      return Err(InvalidMember)
    }
    member_relation_sources.push(
      match (source_result, table_input) {
        (Some(name), None) => Some(Result(name))
        (None, Some(name)) => Some(TableInput(name))
        _ => None
      },
    )
    member_result_artifact_cids.push(artifact_cid)
    match @json.object_field(effect, "max_items") {
      Some(@json.Number(limit)) if limit > 0.0 &&
        limit <= 9007199254740991.0 &&
        limit == limit.to_int64().to_double() =>
        member_max_items.push(limit.to_int64())
      _ => return Err(InvalidMember)
    }
    let contract = if effect_kind == "command" {
      match
        (
          @json.object_field(effect, "contract"),
          @json.object_field(effect, "resolved_command_contract_cid"),
        ) {
        (Some(@json.String(reference)), Some(@json.String(cid))) =>
          Command(reference, cid)
        _ => return Err(InvalidMember)
      }
    } else {
      match
        (
          @json.object_field(effect, "mapping"),
          @json.object_field(effect, "resolved_mapping_contract_cid"),
        ) {
        (Some(@json.String(reference)), Some(@json.String(cid))) =>
          Mapping(reference, cid)
        _ => return Err(InvalidMember)
      }
    }
    member_contracts.push(contract)
    let failure_policy = match @json.object_field(effect, "on_item_failure") {
      Some(@json.String(value)) => value
      _ => return Err(InvalidMember)
    }
    member_failure_policies.push(failure_policy)
    let approval = match (effect_kind, @json.object_field(effect, "approval")) {
      ("command", None) => None
      ("command", _) => return Err(InvalidMember)
      (_, Some(@json.String(value))) => Some(value)
      _ => return Err(InvalidMember)
    }
    member_approvals.push(approval)
    let footprint = match retain_effect_preview_footprint(effect) {
      Some(value) => value
      None => return Err(InvalidMember)
    }
    member_footprints.push(footprint)
    let (
      member_keys,
      member_rows,
      member_order,
      member_correlations,
      member_intended_states,
      member_intended_values,
      member_guard_versions,
      member_transitions,
    ) = match
      effect_member_row_inventory(
        preview,
        effect,
        index,
        max_wire_bytes,
        max_nodes,
        max_depth,
        insert_unique~,
        take_row~,
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    row_keys.push(member_keys)
    let indices : Map[String, Int32] = Map([])
    for row_index in 0..<member_rows.length() {
      indices[member_rows[row_index]] = row_index
    }
    let ordered_correlations : Array[String] = []
    let ordered_intended_states : Array[String] = []
    let ordered_intended_values : Array[String] = []
    for row_cid in member_order {
      guard lookup_row(indices, row_cid) is Some(row_index) else {
        return Err(RowInventoryMismatch(index))
      }
      ordered_correlations.push(member_correlations[row_index])
      ordered_intended_states.push(member_intended_states[row_index])
      ordered_intended_values.push(member_intended_values[row_index])
    }
    row_indices.push(indices)
    row_cids.push(member_rows)
    row_correlation_wires.push(member_correlations)
    row_intended_change_states.push(member_intended_states)
    row_intended_value_wires.push(member_intended_values)
    row_guard_version_cids.push(member_guard_versions)
    row_transitions.push(member_transitions)
    ordered_row_correlation_wires.push(ordered_correlations)
    ordered_row_intended_change_states.push(ordered_intended_states)
    ordered_row_intended_value_wires.push(ordered_intended_values)
    row_order.push(member_order)
    let cid = match
      effect_member_semantic_cid(effect, max_wire_bytes, max_nodes, max_depth) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    let supplied = match
      @json.object_field(effect, "effect_member_preview_cid") {
      Some(@json.String(value)) => value
      _ => return Err(MemberIdentityMismatch(index))
    }
    if supplied != cid {
      return Err(MemberIdentityMismatch(index))
    }
    cids.push(cid)
  }
  let cid = match
    effect_preview_semantic_cid(
      preview, cids, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let supplied = match @json.object_field(preview, "effect_preview_cid") {
    Some(@json.String(value)) => value
    _ => return Err(PreviewIdentityMismatch)
  }
  if supplied != cid {
    return Err(PreviewIdentityMismatch)
  }
  let run = match @json.object_field(preview, "run_identity_cid") {
    Some(@json.String(value)) => value
    _ => return Err(RunBindingMismatch)
  }
  if run != expected_run_identity_cid {
    return Err(RunBindingMismatch)
  }
  let (authoring, authoring_value) = match
    @json.object_field(preview, "authoring_context") {
    Some(value) =>
      match @json.object_field(value, "authoring_context_cid") {
        Some(@json.String(cid)) => (cid, value)
        _ => return Err(AuthoringBindingMismatch)
      }
    _ => return Err(AuthoringBindingMismatch)
  }
  if authoring != expected_authoring_context_cid {
    return Err(AuthoringBindingMismatch)
  }
  if !evidence_identity_valid(
      authoring_value, "authoring_context_cid", max_wire_bytes, max_nodes, max_depth,
    ) ||
    optional_string(
      @json.object_field(authoring_value, "program_definition_cid"),
    ) !=
    optional_string(@json.object_field(preview, "program_definition_cid")) {
    return Err(AuthoringIdentityMismatch)
  }
  guard @json.object_field(preview, "program_semantics_cid")
    is Some(@json.String(program_semantics_cid)) &&
    @json.object_field(preview, "program_definition_cid")
    is Some(@json.String(program_definition_cid)) &&
    @json.object_field(preview, "invocation_cid")
    is Some(@json.String(invocation_cid)) &&
    @json.object_field(preview, "compiled_plan_cid")
    is Some(@json.String(compiled_plan_cid)) &&
    @json.object_field(preview, "check_environment_cid")
    is Some(@json.String(check_environment_cid)) else {
    return Err(PreviewShape(InvalidField("run_binding")))
  }
  Ok({
    semantic_cid: cid,
    member_cids: cids,
    member_effect_ids,
    member_effect_identity_cids,
    member_effect_kinds,
    member_source_binding_cids,
    member_capability_evidence_cids,
    member_authority_scope_cids,
    member_effect_plan_cids,
    member_relation_sources,
    member_result_artifact_cids,
    member_max_items,
    member_contracts,
    member_failure_policies,
    member_approvals,
    member_footprints,
    row_keys,
    row_cids,
    row_indices,
    row_correlation_wires,
    row_intended_change_states,
    row_intended_value_wires,
    row_guard_version_cids,
    row_transitions,
    ordered_row_correlation_wires,
    ordered_row_intended_change_states,
    ordered_row_intended_value_wires,
    row_order,
    run_identity_cid: run,
    authoring_context_cid: authoring,
    program_semantics_cid,
    program_definition_cid,
    invocation_cid,
    compiled_plan_cid,
    check_environment_cid,
  })
}

///|
pub fn effect_preview_semantic_identity(
  value : EffectPreviewIdentity,
) -> String {
  value.semantic_cid
}

///|
pub fn effect_preview_program_semantics_cid(
  value : EffectPreviewIdentity,
) -> String {
  value.program_semantics_cid
}

///|
/// Borrow the authoring original already admitted with this Preview. No
/// authoring context is issued, parsed again or reconstructed from DATA.
pub fn effect_preview_authoring_context_cid(
  value : EffectPreviewIdentity,
) -> String {
  value.authoring_context_cid
}

///|
pub fn effect_preview_program_definition_cid(
  value : EffectPreviewIdentity,
) -> String {
  value.program_definition_cid
}

///|
pub fn effect_preview_check_environment_cid(
  value : EffectPreviewIdentity,
) -> String {
  value.check_environment_cid
}

///|
pub fn effect_preview_member_identity(
  value : EffectPreviewIdentity,
  index : Int32,
) -> String? {
  value.member_cids.get(index)
}

///|
pub fn effect_preview_member_effect_id(
  value : EffectPreviewIdentity,
  index : Int32,
) -> String? {
  value.member_effect_ids.get(index)
}

///|
/// The admitted semantic identity claimed by this Preview member. A caller
/// must still bind it to an issued, checked local Effect occurrence.
pub fn effect_preview_member_effect_identity_cid(
  value : EffectPreviewIdentity,
  index : Int32,
) -> String? {
  value.member_effect_identity_cids.get(index)
}

///|
pub fn effect_preview_member_kind(
  value : EffectPreviewIdentity,
  index : Int32,
) -> String? {
  value.member_effect_kinds.get(index)
}

///|
/// Retained Preview binding only. Apply still requires current registered
/// capability evidence and authority for the exact member.
pub fn effect_preview_member_capability_evidence_cid(
  value : EffectPreviewIdentity,
  index : Int32,
) -> String? {
  value.member_capability_evidence_cids.get(index)
}

///|
pub fn effect_preview_member_source_binding_cid(
  value : EffectPreviewIdentity,
  index : Int32,
) -> String? {
  value.member_source_binding_cids.get(index)
}

///|
pub fn effect_preview_member_authority_scope_cid(
  value : EffectPreviewIdentity,
  index : Int32,
) -> String? {
  value.member_authority_scope_cids.get(index)
}

///|
pub fn effect_preview_member_plan_cid(
  value : EffectPreviewIdentity,
  index : Int32,
) -> String? {
  match value.member_effect_plan_cids.get(index) {
    Some(cid) => cid
    None => None
  }
}

///|
/// A source Result and its captured Artifact are an inseparable member
/// binding. Their presence does not by itself prove checked membership.
pub fn effect_preview_member_source_result(
  value : EffectPreviewIdentity,
  index : Int32,
) -> String? {
  match effect_preview_member_relation_source(value, index) {
    Some(Result(name)) => Some(name)
    _ => None
  }
}

///|
pub fn effect_preview_member_source_table_input(
  value : EffectPreviewIdentity,
  index : Int32,
) -> String? {
  match effect_preview_member_relation_source(value, index) {
    Some(TableInput(name)) => Some(name)
    _ => None
  }
}

///|
/// All source-consuming boundaries must use this typed inventory rather
/// than interpreting a non-Result source as a source-free Effect.
pub fn effect_preview_member_relation_source(
  value : EffectPreviewIdentity,
  index : Int32,
) -> EffectPreviewRelationSource? {
  value.member_relation_sources.get(index).bind(value => value)
}

///|
pub fn effect_preview_member_result_artifact_cid(
  value : EffectPreviewIdentity,
  index : Int32,
) -> String? {
  match value.member_result_artifact_cids.get(index) {
    Some(cid) => cid
    None => None
  }
}

///|
/// The resolved, positive-safe-integer scope bound retained by the private
/// Preview. It is not an apply permit or proof of an authored guard.
pub fn effect_preview_member_max_items(
  value : EffectPreviewIdentity,
  index : Int32,
) -> Int64? {
  value.member_max_items.get(index)
}

///|
pub fn effect_preview_member_resolved_contract(
  value : EffectPreviewIdentity,
  index : Int32,
) -> EffectPreviewResolvedContract? {
  value.member_contracts.get(index)
}

///|
pub fn effect_preview_member_resolved_contract_cid(
  value : EffectPreviewIdentity,
  index : Int32,
) -> String? {
  match value.member_contracts.get(index) {
    Some(Mapping(_, cid) | Command(_, cid)) => Some(cid)
    None => None
  }
}

///|
pub fn effect_preview_member_failure_policy(
  value : EffectPreviewIdentity,
  index : Int32,
) -> String? {
  value.member_failure_policies.get(index)
}

///|
/// Legacy Mapping requirement DATA, not approval evidence. A Command has no
/// contract minimum and returns None, distinct from Some("none").
pub fn effect_preview_member_approval(
  value : EffectPreviewIdentity,
  index : Int32,
) -> String? {
  match value.member_approvals.get(index) {
    Some(value) => value
    None => None
  }
}

///|
pub fn effect_preview_member_footprint(
  value : EffectPreviewIdentity,
  index : Int32,
) -> EffectPreviewFootprintIdentity? {
  value.member_footprints.get(index)
}

///|
pub fn effect_preview_member_count(value : EffectPreviewIdentity) -> Int32 {
  value.member_cids.length()
}

///|
pub fn effect_preview_row_count(
  value : EffectPreviewIdentity,
  member_index : Int32,
) -> Int32? {
  match value.row_keys.get(member_index) {
    Some(keys) => Some(keys.length())
    None => None
  }
}

///|
pub fn effect_preview_row_key(
  value : EffectPreviewIdentity,
  member_index : Int32,
  row_index : Int32,
) -> String? {
  match value.row_keys.get(member_index) {
    Some(keys) => keys.get(row_index)
    None => None
  }
}

///|
pub fn effect_preview_row_identity(
  value : EffectPreviewIdentity,
  member_index : Int32,
  row_index : Int32,
) -> String? {
  match value.row_cids.get(member_index) {
    Some(rows) => rows.get(row_index)
    None => None
  }
}

///|
/// The approved value is retained from the private Preview, not recomputed
/// from a later target observation. None denotes an invalid row index or a
/// row with an explicit not-applicable payload.
pub fn effect_preview_row_intended_value_wire(
  value : EffectPreviewIdentity,
  member_index : Int32,
  row_index : Int32,
) -> String? {
  match value.row_intended_value_wires.get(member_index) {
    Some(rows) =>
      match rows.get(row_index) {
        Some("") => None
        other => other
      }
    None => None
  }
}

///|
/// The complete approved intended-changes wrapper, including its explicit
/// state. It comes from the admitted private Preview, not a fresh target read.
pub fn effect_preview_row_intended_changes_wire(
  value : EffectPreviewIdentity,
  member_index : Int32,
  row_index : Int32,
) -> String? {
  let state = value.row_intended_change_states
    .get(member_index)
    .bind(rows => rows.get(row_index))
  match state {
    Some("present") =>
      effect_preview_row_intended_value_wire(value, member_index, row_index).map(wire => {
          "{\"state\":\"present\",\"value\":" + wire + "}"
        },
      )
    Some("not_applicable") => Some("{\"state\":\"not_applicable\"}")
    _ => None
  }
}

///|
/// The approved version/content guard is retained from the private Preview.
/// None means the row has a not-applicable guard or the index is invalid;
/// callers checking all rows must use the admitted row count for traversal.
pub fn effect_preview_row_guard_version_cid(
  value : EffectPreviewIdentity,
  member_index : Int32,
  row_index : Int32,
) -> String? {
  match value.row_guard_version_cids.get(member_index) {
    Some(rows) =>
      match rows.get(row_index) {
        Some("") => None
        other => other
      }
    None => None
  }
}

///|
/// Whether the admitted private item creates a missing target.
pub fn effect_preview_row_states_absent_to_present(
  value : EffectPreviewIdentity,
  member_index : Int32,
  row_index : Int32,
) -> Bool {
  value.row_transitions.get(member_index).bind(rows => rows.get(row_index)) ==
  Some(preview_row_absent_to_present)
}

///|
/// Whether both row states are explicitly not applicable in the private item.
pub fn effect_preview_row_states_not_applicable(
  value : EffectPreviewIdentity,
  member_index : Int32,
  row_index : Int32,
) -> Bool {
  value.row_transitions.get(member_index).bind(rows => rows.get(row_index)) ==
  Some(preview_row_not_applicable)
}

///|
pub fn effect_preview_row_index(
  value : EffectPreviewIdentity,
  member_index : Int32,
  row_cid : String,
) -> Int32? {
  match value.row_indices.get(member_index) {
    Some(indices) => indices.get(row_cid)
    None => None
  }
}

///|
pub fn effect_preview_row_correlation_wire(
  value : EffectPreviewIdentity,
  member_index : Int32,
  row_index : Int32,
) -> String? {
  match value.row_correlation_wires.get(member_index) {
    Some(rows) => rows.get(row_index)
    None => None
  }
}

///|
pub fn effect_preview_ordered_row_identity(
  value : EffectPreviewIdentity,
  member_index : Int32,
  row_index : Int32,
) -> String? {
  match value.row_order.get(member_index) {
    Some(rows) => rows.get(row_index)
    None => None
  }
}

///|
pub fn effect_preview_run_identity(value : EffectPreviewIdentity) -> String {
  value.run_identity_cid
}

///|
pub fn effect_preview_ordered_row_intended_value_wire(
  value : EffectPreviewIdentity,
  member_index : Int32,
  ordered_index : Int32,
) -> String? {
  match value.ordered_row_intended_value_wires.get(member_index) {
    Some(rows) =>
      match rows.get(ordered_index) {
        Some("") => None
        other => other
      }
    None => None
  }
}

///|
/// Dispatch-order access retains the same admitted change body even when the
/// transport's changes array uses a different enumeration order.
pub fn effect_preview_ordered_row_intended_changes_wire(
  value : EffectPreviewIdentity,
  member_index : Int32,
  ordered_index : Int32,
) -> String? {
  let state = value.ordered_row_intended_change_states
    .get(member_index)
    .bind(rows => rows.get(ordered_index))
  match state {
    Some("present") =>
      effect_preview_ordered_row_intended_value_wire(
        value, member_index, ordered_index,
      ).map(wire => "{\"state\":\"present\",\"value\":" + wire + "}")
    Some("not_applicable") => Some("{\"state\":\"not_applicable\"}")
    _ => None
  }
}

///|
pub fn effect_preview_ordered_row_correlation_wire(
  value : EffectPreviewIdentity,
  member_index : Int32,
  ordered_index : Int32,
) -> String? {
  match value.ordered_row_correlation_wires.get(member_index) {
    Some(rows) => rows.get(ordered_index)
    None => None
  }
}

///|
fn derive_effect_preview_canonical_identities(
  preview : @json.CanonicalValue,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[(String, Array[String]), EffectPreviewIdentityIssue] {
  let members = match @json.object_field(preview, "effects") {
    Some(@json.Array(items)) => @json.array_values(items)
    _ => return Err(InvalidMember)
  }
  let cids = []
  let seen_effect_ids : Map[String, Bool] = Map([])
  let seen_effect_identities : Map[String, Bool] = Map([])
  for index in 0..<members.length() {
    let effect = members[index]
    let effect_id = match @json.object_field(effect, "effect_id") {
      Some(@json.String(value)) => value
      _ => return Err(InvalidMember)
    }
    if seen_effect_ids.contains(effect_id) {
      return Err(InvalidMember)
    }
    seen_effect_ids[effect_id] = true
    let effect_identity = match
      @json.object_field(effect, "effect_identity_cid") {
      Some(@json.String(value)) => value
      _ => return Err(InvalidMember)
    }
    if seen_effect_identities.contains(effect_identity) {
      return Err(InvalidMember)
    }
    seen_effect_identities[effect_identity] = true
    match
      effect_member_row_inventory(
        preview, effect, index, max_wire_bytes, max_nodes, max_depth,
      ) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
    let cid = match
      effect_member_semantic_cid(effect, max_wire_bytes, max_nodes, max_depth) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    cids.push(cid)
  }
  let cid = match
    effect_preview_semantic_cid(
      preview, cids, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  Ok((cid, cids))
}
