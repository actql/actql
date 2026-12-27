///|
priv struct NativeLocalRuntimeSourceProjection {
  entries : NativeLocalRuntimeSourceEntries
  context : @canonical.CanonicalValue
}

///|
let local_runtime_source_sections : Array[(String, @environment.Section)] = [
  ("schema_snapshots", SchemaSnapshots),
  ("connector_capabilities", ConnectorCapabilities),
  ("source_views", SourceViews),
  ("connector_catalogs", ConnectorCatalogs),
  ("contract_registry", ContractRegistry),
  ("command_contracts", CommandContracts),
  ("mapping_contracts", MappingContracts),
]

///|
// A materialized member uses the original Runtime comparison bounds. The
// whole authored Check Environment has its own input-derived wire limits.
fn local_runtime_source_member_limits() -> @environment.Limits {
  {
    max_bytes: local_runtime_environment_max_bytes,
    max_nodes: local_runtime_environment_max_nodes,
    max_depth: local_runtime_environment_max_depth,
    max_members: local_runtime_environment_max_nodes,
  }
}

///|
fn local_runtime_source_member_value(
  text : String,
) -> @canonical.CanonicalValue raise @encode.EncodeFailure {
  let bytes = @utf8.encode(text)
  let limits = local_runtime_source_member_limits()
  guard @source.parse_json_bytes_preserving(bytes, {
      max_input_bytes: limits.max_bytes,
      max_nodes: limits.max_nodes,
      max_depth: limits.max_depth,
    })
    is Ok(value) else {
    raise @encode.InvalidStructure
  }
  @canonical.from_source(
    value,
    limits.max_nodes,
    limits.max_depth,
    limits.max_bytes,
  ) catch {
    _ => raise @encode.InvalidStructure
  }
}

///|
fn local_runtime_source_cursor_value(
  cursor : @decode.Cursor,
) -> @canonical.CanonicalValue raise @encode.EncodeFailure {
  let limits = local_runtime_source_member_limits()
  guard @canonical.start_cursor_admission(
      cursor,
      limits.max_nodes,
      limits.max_depth,
      limits.max_bytes,
      limits.max_bytes,
    )
    is Some(owner) else {
    raise @encode.InvalidStructure
  }
  defer @canonical.cancel_cursor_admission(owner)
  while true {
    match @canonical.advance_cursor_admission(owner) {
      CursorAdmissionContinue => ()
      CursorAdmissionComplete(value, _, _) => return value
      _ => raise @encode.InvalidStructure
    }
  } nobreak {
    raise @encode.InvalidStructure
  }
}

///|
fn local_runtime_source_wire_members(
  original : @environment.WireEnvironment,
  name : String,
) -> Array[NativeLocalRuntimeSourceEntry]? raise @encode.EncodeFailure {
  guard local_runtime_source_sections
    .iter()
    .find_first(section => section.0 == name)
    is Some((_, section)) else {
    return None
  }
  let selected = []
  for index in 0..<@environment.member_count(original, section) {
    let entry = @environment.member_at(original, section, index).unwrap()
    let (bytes, nodes, depth) = @environment.member_emission_geometry(entry)
    guard bytes <= local_runtime_environment_max_bytes &&
      nodes <= local_runtime_environment_max_nodes &&
      depth <= local_runtime_environment_max_depth else {
      raise @encode.OutputLimit
    }
    selected.push({
      identity: @environment.member_cid(entry),
      body: () => {
        local_runtime_source_cursor_value(@environment.member_body(entry))
      },
    })
  }
  Some(selected)
}

///|
fn local_runtime_source_comparison_context(
  policy : @canonical.CanonicalValue,
  models : @canonical.CanonicalValue,
  manifest : @canonical.CanonicalValue?,
  model : NativeLocalRuntimeModelProjection,
  selected_calendar : Bool,
) -> @canonical.CanonicalValue raise @encode.EncodeFailure {
  let limits = local_runtime_source_member_limits()
  guard @canonical.object_field(policy, "capacity") is Some(capacity) &&
    @canonical.object_without_field(policy, "capacity") is Some(policy) else {
    raise @encode.InvalidStructure
  }
  let wire = @canonical.stringify_value(
    capacity,
    limits.max_bytes,
    limits.max_nodes,
    limits.max_depth,
  )
  let cid = "sha256:" + @sha.hex(@utf8.encode(wire))
  guard @capacity_policy.admit(@utf8.encode(wire), cid, {
      max_bytes: limits.max_bytes,
      max_nodes: limits.max_nodes,
      max_depth: limits.max_depth,
    })
    is Ok(_) else {
    raise @encode.InvalidStructure
  }
  let policy = if selected_calendar {
    guard @canonical.object_without_field(policy, "calendar") is Some(policy) else {
      raise @encode.InvalidStructure
    }
    policy
  } else {
    policy
  }
  let skeleton =
    #|{"schema_snapshots":[],"connector_capabilities":[],"source_views":[],"connector_catalogs":[],"contract_registry":[],"command_contracts":[],"mapping_contracts":[],"model_task_contracts":[],"host_policy_profile":{},"version":"actql-check-environment/0.1"}
  let root = local_runtime_source_member_value(skeleton)
  let root = @canonical.object_with_replaced_fields(root, [
    ("host_policy_profile", policy),
    ("model_task_contracts", models),
  ]).unwrap()
  let root = match manifest {
    Some(value) =>
      @canonical.object_set_field(root, "connector_manifest", value).unwrap()
    None => root
  }
  guard local_runtime_model_environment_context(root, model) is Some(context) else {
    raise @encode.InvalidStructure
  }
  context
}

///|
fn local_runtime_source_wire_projection(
  wire : @environment.WireEnvironment,
  model : NativeLocalRuntimeModelProjection,
  selected_calendar : Bool,
) -> NativeLocalRuntimeSourceProjection raise @encode.EncodeFailure {
  let policy = local_runtime_source_cursor_value(@environment.host_policy(wire))
  let manifest = match @environment.connector_manifest(wire) {
    Some(original) => Some(local_runtime_source_cursor_value(original))
    None => None
  }
  let limits = local_runtime_source_member_limits()
  let models = @canonical.start_material(
    limits.max_bytes,
    limits.max_nodes,
    limits.max_depth,
  )
  @canonical.material_begin_array(models)
  for index in 0..<@environment.member_count(wire, ModelTaskContracts) {
    let entry = @environment.member_at(wire, ModelTaskContracts, index).unwrap()
    @canonical.material_value(
      models,
      local_runtime_source_cursor_value(@environment.member_body(entry)),
    )
  }
  @canonical.material_end_array(models)
  let (models, _) = @canonical.finish_material(models)
  {
    entries: name => local_runtime_source_wire_members(wire, name),
    context: local_runtime_source_comparison_context(
      policy, models, manifest, model, selected_calendar,
    ),
  }
}

///|
// This hashes the authenticated complete preimage while holding only the
// current replay token and a per-member interval in the already selected wire.
fn local_runtime_source_emit_token(
  writer : @encode.Writer,
  token : @source.CanonicalObjectToken,
) -> Unit raise @encode.EncodeFailure {
  match token {
    OpenObject => @encode.begin_ordered_object(writer)
    OpenArray => @encode.begin_array(writer)
    CloseObject => @encode.end_object(writer)
    CloseArray => @encode.end_array(writer)
    Name(name) => @encode.ordered_key(writer, name)
    Text(text) => @encode.string_value(writer, text)
    NumberValue(number) => @encode.number_value(writer, number)
    BooleanValue(value) => @encode.bool_value(writer, value)
    NullValue => @encode.null_value(writer)
  }
}

///|
fn local_runtime_replayed_source_entry(
  text : StringView,
  nodes : Int32,
) -> NativeLocalRuntimeSourceEntry raise @encode.EncodeFailure {
  guard text.length() <= local_runtime_environment_max_bytes &&
    nodes <= local_runtime_environment_max_nodes else {
    raise @encode.OutputLimit
  }
  let bytes = @utf8.encode(text.to_owned())
  guard bytes.length() <= local_runtime_environment_max_bytes else {
    raise @encode.OutputLimit
  }
  {
    identity: "sha256:" + @sha.hex(bytes),
    body: () => local_runtime_source_member_value(text.to_owned()),
  }
}

///|
fn local_runtime_source_replay_projection(
  original : String,
  model : NativeLocalRuntimeModelProjection,
  selected_calendar : Bool,
  limits : @source.ParseLimits,
) -> NativeLocalRuntimeSourceProjection raise @encode.EncodeFailure {
  let sections : Map[String, Array[NativeLocalRuntimeSourceEntry]] = Map([])
  let controls : Map[String, @canonical.CanonicalValue] = Map([])
  let hash = @encode.hashing_writer(
    limits.max_input_bytes,
    limits.max_nodes,
    limits.max_depth,
  )
  errdefer @encode.cancel_writer(hash)
  let depth = Ref(0)
  let name = Ref("")
  let from = Ref(0)
  let to = Ref(0)
  let member_from = Ref(0)
  let member_start_nodes = Ref(0)
  let control_from = Ref(0)
  let identity : Ref[String?] = Ref(None)
  let version = Ref(false)
  @source.replay_canonical_object(
    original,
    limits,
    token => {
      let current = depth.val
      if current == 1 && token is Name(field) {
        name.val = field
        if field == "evidence_bundle_cid" {
          return
        }
        if local_runtime_source_sections.any(section => section.0 == field) {
          sections[field] = []
        } else if field != "host_policy_profile" &&
          field != "connector_manifest" &&
          field != "model_task_contracts" &&
          field != "version" {
          raise @encode.InvalidStructure
        }
      } else if current == 1 && name.val == "evidence_bundle_cid" {
        guard token is Text(cid) && identity.val is None else {
          raise @encode.InvalidStructure
        }
        identity.val = Some(cid)
        return
      } else if current == 1 {
        if sections.contains(name.val) {
          guard token is OpenArray else { raise @encode.InvalidStructure }
        } else if name.val == "version" &&
          token is Text("actql-check-environment/0.1") {
          version.val = true
        } else if (name.val == "model_task_contracts" && token is OpenArray) ||
          (
            (
              name.val == "host_policy_profile" ||
              name.val == "connector_manifest"
            ) &&
            token is OpenObject
          ) {
          control_from.val = from.val
        } else if !(token is CloseObject) {
          raise @encode.InvalidStructure
        }
      } else if current == 2 && sections.contains(name.val) {
        guard token is OpenObject || token is CloseArray else {
          raise @encode.InvalidStructure
        }
        if token is OpenObject {
          member_from.val = from.val
          let (_, nodes, _) = @encode.observed_writer_usage(hash)
          member_start_nodes.val = nodes
        }
      }
      local_runtime_source_emit_token(hash, token)
      match token {
        OpenObject | OpenArray => depth.val += 1
        CloseObject | CloseArray => {
          depth.val -= 1
          if current == 3 && sections.get(name.val) is Some(entries) {
            let (_, nodes, _) = @encode.observed_writer_usage(hash)
            let entry = local_runtime_replayed_source_entry(
              original.exact_view(start=member_from.val, end=to.val),
              nodes - member_start_nodes.val,
            )
            if entries.last() is Some(previous) &&
              entry.identity < previous.identity {
              raise @encode.InvalidStructure
            }
            entries.push(entry)
          } else if current == 2 && !sections.contains(name.val) {
            controls[name.val] = local_runtime_source_member_value(
              original.exact_view(start=control_from.val, end=to.val).to_owned(),
            )
          }
        }
        _ => ()
      }
    },
    observe_span=(start, end) => {
      from.val = start
      to.val = end
    },
  )
  let calculated = "sha256:" + @encode.finish_hash_metrics(hash).0
  guard identity.val == Some(calculated) &&
    version.val &&
    local_runtime_source_sections.all(section => sections.contains(section.0)) &&
    controls.get("host_policy_profile") is Some(policy) &&
    controls.get("model_task_contracts") is Some(models) else {
    raise @encode.InvalidStructure
  }
  {
    entries: name => sections.get(name),
    context: local_runtime_source_comparison_context(
      policy,
      models,
      controls.get("connector_manifest"),
      model,
      selected_calendar,
    ),
  }
}

///|
fn local_runtime_source_wire_slots(
  wire : @environment.WireEnvironment,
) -> Int32 {
  let (_, _, members) = @environment.usage(wire)
  let mut slots = members
  for index in 0..<@environment.member_count(wire, ConnectorCatalogs) {
    let entry = @environment.member_at(wire, ConnectorCatalogs, index).unwrap()
    let cursor = @environment.member_body(entry)
    for name in ["source_views", "commands", "contracts"] {
      if @decode.lookup_original_field(cursor, name) is Some(values) &&
        @decode.array_length(values) is Some(count) {
        slots += count
      }
    }
  }
  slots
}

///|
fn fund_local_runtime_source_members(
  operations : NativeClientJournalOperationAccess,
  retained_members : Int32,
) -> Bool {
  let entries = retained_members.to_int64()
  // A retained member owns one identity and one cursor or slice callback.
  // Selection maps, the added arrays, and all scratch share this Read.
  let member_controls : @execution.PreparationRepresentationUnits = {
    record_headers: 64L + 10L * entries,
    reference_slots: 96L + 24L * entries,
    scalar_words: 64L + 12L * entries,
    owned_utf16_units: 71L * entries,
    owned_wire_bytes: 0L,
  }
  fund_local_runtime_environment_comparison(
    local_runtime_environment_max_bytes,
    local_runtime_environment_max_bytes,
    local_runtime_environment_max_nodes,
    local_runtime_environment_max_depth,
    local_runtime_environment_max_bytes,
    operations,
    source=true,
    retained_members=member_controls,
  )
}

///|
fn local_runtime_configured_site_projection(
  authored : String,
  bytes : Int32,
  original : @environment.WireEnvironment?,
  installed : String,
  operations : NativeClientJournalOperationAccess,
  providers : Array[String]?,
  selected_calendar : Bool,
  sources : Array[(String, String)],
  site_connectors : Array[String],
) -> Result[Bool, NativeClientRunJournalIssue] {
  let authored_model = providers
    .map(value => SelectConfiguredModels(value))
    .unwrap_or(PreserveModels)
  let packaged_model = if providers is Some(_) {
    RequireEmptyPackagedModels
  } else {
    PreserveModels
  }
  try {
    let authored_projection = match original {
      Some(wire) => {
        let slots = local_runtime_source_wire_slots(wire)
        guard fund_local_runtime_source_members(operations, slots) else {
          return Err(CapacityExceeded)
        }
        local_runtime_source_wire_projection(
          wire, authored_model, selected_calendar,
        )
      }
      None => {
        let input_limits = local_runtime_source_wire_limits(bytes)
        guard @execution.json_source_preflight_capacity(
            bytes,
            object_width_depth=input_limits.max_depth,
          )
          is Some(quote) &&
          operations.reads.before_metadata_construction is Some(prepare) &&
          prepare(0L, @execution.execution_capacity_execution_bytes(quote), 0L)
          is Ok(_) else {
          return Err(CapacityExceeded)
        }
        guard @source.preflight_json_source_with_width(authored, input_limits)
          is Some((shape, _)) else {
          return Ok(false)
        }
        // A declaration is an object. The same original's object count also
        // bounds rejected replays that stop before their final member.
        guard fund_local_runtime_source_members(operations, shape.objects) else {
          return Err(CapacityExceeded)
        }
        local_runtime_source_replay_projection(
          authored, authored_model, selected_calendar, input_limits,
        )
      }
    }
    guard local_runtime_capacity_environment_original(
        installed,
        model=packaged_model,
      )
      is Some(packaged) else {
      return Ok(false)
    }
    Ok(
      local_runtime_source_entry_comparison(
        authored_projection.entries,
        name => local_runtime_canonical_source_entries(packaged, name),
        authored_projection.context,
        packaged,
        sources,
        site_connectors~,
      ),
    )
  } catch {
    _ => Ok(false)
  }
}

///|
fn local_runtime_source_wire_limits(
  input_extent : Int32,
) -> @source.ParseLimits {
  let limits = @host.client_check_environment_wire_limits(input_extent)
  {
    max_input_bytes: limits.max_bytes,
    max_nodes: limits.max_nodes,
    max_depth: limits.max_depth,
  }
}

///|
// Use the already funded bytes to count the maximum object width and keys
// before the existing full Check Environment reader. Every retained member,
// snapshot, catalog and manifest entry must have its own object in this wire.
fn local_runtime_source_wire_read_geometry(
  body : Bytes,
  text : String,
) -> @environment.WireAdmissionConstructionGeometry? {
  let limits = local_runtime_source_wire_limits(body.length())
  guard @source.preflight_json_source_with_width(text, limits)
    is Some((shape, Some(width))) else {
    return None
  }
  let keys = @source.observe_json_wire_structure(body, limits.max_depth)
  Some({
    bytes: shape.input_bytes,
    nodes: shape.node_upper,
    depth: shape.depth_upper,
    fields: shape.fields,
    objects: shape.objects,
    arrays: shape.arrays,
    root_fields: shape.fields.min(12),
    max_fields: width,
    key_utf16_units: keys.key_bytes,
    max_key_utf16_units: keys.largest_key_bytes,
    members: shape.objects,
    snapshots: shape.objects,
    catalogs: shape.objects,
    manifest_entries: shape.objects,
  })
}
