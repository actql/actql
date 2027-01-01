///|
pub(all) enum ClientKeyedRecordEncoding {
  DeclaredFile
  NativeJournal
}

///|
pub fn encode_client_lookup_activation_original(
  original : ClientKeyedNativeActivation,
  request_scope : String,
  definition_cid : String,
  bytes : Int32,
  encoding : ClientKeyedRecordEncoding,
) -> String raise @encode.EncodeFailure {
  let writer = @encode.writer(bytes, 15, 2)
  emit_lookup_activation_original(
    original, request_scope, definition_cid, writer, encoding,
  )
  @encode.finish(writer)
}

///|
fn emit_lookup_activation_original(
  original : ClientKeyedNativeActivation,
  request_scope : String,
  definition_cid : String,
  writer : @encode.Writer,
  encoding : ClientKeyedRecordEncoding,
) -> Unit raise @encode.EncodeFailure {
  let version = match encoding {
    DeclaredFile => "actql-declared-file-lookup-activation-original/0.1"
    NativeJournal => "actql-native-lookup-activation-original/0.1"
  }
  @encode.begin_object(writer)
  for
    (name, contract) in [
      ("activation", original.activation),
      ("batch_plan", original.batch),
      ("call_slot", original.slot),
      ("key_set", original.keys),
      ("request", original.semantic_request),
      ("transport", original.transport),
    ] {
    @encode.key(writer, name)
    @encode.string_value(
      writer,
      @publication.publication_contract_json(contract),
    )
  }
  @encode.key(writer, "request_scope_cid")
  @encode.string_value(writer, request_scope)
  @encode.key(writer, "run_definition_cid")
  @encode.string_value(writer, definition_cid)
  for
    (name, value) in [
      ("batch_index", original.batch_index.to_int64()),
      ("batch_count", original.batch_count.to_int64()),
      ("reserved_wire_bytes", original.reserved_wire_bytes),
      ("reserved_decoded_bytes", original.reserved_decoded_bytes),
      ("reserved_duration_ms", original.reserved_duration_ms),
    ] {
    @encode.key(writer, name)
    @encode.number_value(writer, value.to_double())
  }
  @encode.key(writer, "version")
  @encode.string_value(writer, version)
  @encode.end_object(writer)
}

///|
pub fn encode_client_lookup_page_original(
  page : ClientKeyedNativeCapturedPage,
  scope : String,
  definition_cid : String,
  bytes : Int32,
  encoding : ClientKeyedRecordEncoding,
) -> String raise @encode.EncodeFailure {
  let writer = @encode.writer(bytes, 9, 2)
  emit_lookup_page_original(page, scope, definition_cid, writer, encoding)
  @encode.finish(writer)
}

///|
fn emit_lookup_page_original(
  page : ClientKeyedNativeCapturedPage,
  scope : String,
  definition_cid : String,
  writer : @encode.Writer,
  encoding : ClientKeyedRecordEncoding,
) -> Unit raise @encode.EncodeFailure {
  let version = match encoding {
    DeclaredFile => "actql-declared-file-lookup-page-original/0.1"
    NativeJournal => "actql-native-lookup-page-original/0.1"
  }
  @encode.begin_object(writer)
  for
    (name, text) in [
      ("adoption", @publication.publication_contract_json(page.adoption)),
      ("event", @publication.publication_contract_json(page.event)),
      ("raw", @publication.publication_contract_json(page.raw)),
      ("page_value_wire", page.body),
      ("page_schema_wire", page.schema_wire),
      ("request_scope_cid", scope),
      ("run_definition_cid", definition_cid),
      ("version", version),
    ] {
    @encode.key(writer, name)
    @encode.string_value(writer, text)
  }
  @encode.end_object(writer)
}

///|
/// The existing lookup retains this original pre-dispatch record through its
/// Journal write. This is neither durable admission nor permission to send.
/// Native's existing private record format and reader remain unchanged.
pub fn prepare_client_keyed_declared_file_activation_record(
  original : ClientKeyedNativeActivation,
  request : ClientRequestIdentity,
  compiled : ClientCompiledRun,
  definition : @publication.PublicationContract,
  graph : ClientInferPlanGraph,
  max_bytes : Int32,
) -> Result[String, ClientKeyedRequestIssue] {
  guard client_keyed_native_activation_matches(
    original, request, compiled, definition, graph,
  ) else {
    return Err(Assembly("foreign_declared_file_activation_record"))
  }
  prepare_client_keyed_declared_file_activation_record_original(
    original, request, compiled, definition, max_bytes,
  )
}

///|
fn prepare_client_keyed_declared_file_activation_record_original(
  original : ClientKeyedNativeActivation,
  request : ClientRequestIdentity,
  compiled : ClientCompiledRun,
  definition : @publication.PublicationContract,
  max_bytes : Int32,
) -> Result[String, ClientKeyedRequestIssue] {
  let state = original.original
  guard !state.growing &&
    !state.identifying &&
    client_keyed_native_activation_matches_original(
      original, request, compiled, definition,
    ) &&
    state.native_read_profile is Some(profile) &&
    @publication.read_profile_uses_installed_rows(profile) else {
    return Err(Assembly("foreign_declared_file_activation_record"))
  }
  let request_scope = client_request_scope_cid(request)
  let definition_cid = @publication.publication_contract_identity(definition)
  // These are the original retained closed wires, not a second Request walk.
  let units = request_scope.length().to_int64() +
    definition_cid.length().to_int64() +
    @publication.publication_contract_json(original.activation)
    .length()
    .to_int64() +
    @publication.publication_contract_json(original.batch).length().to_int64() +
    @publication.publication_contract_json(original.slot).length().to_int64() +
    @publication.publication_contract_json(original.keys).length().to_int64() +
    @publication.publication_contract_json(original.semantic_request)
    .length()
    .to_int64() +
    @publication.publication_contract_json(original.transport)
    .length()
    .to_int64()
  guard max_bytes > 0 &&
    @execution.checked_preparation_add_product(4096L, units, 6L) is Some(bound) else {
    return Err(Assembly("capacity_overflow"))
  }
  let bytes = Int64::min(bound, max_bytes.to_int64()).to_int()
  let constructed = with_keyed_protocol_construction(
    state,
    bytes,
    15L,
    15,
    2,
    fn(_) {
      // Growth observes the same current owner. A reentered retirement cannot
      // turn an old activation into a new dispatch or Journal constructor.
      guard !state.identifying &&
        client_keyed_native_activation_matches_original(
          original, request, compiled, definition,
        ) else {
        return Err(Assembly("retired_declared_file_activation_record"))
      }
      state.identifying = true
      defer {
        state.identifying = false
      }
      let wire = encode_client_lookup_activation_original(
        original,
        request_scope,
        definition_cid,
        bytes,
        DeclaredFile,
      ) catch {
        _ => return Err(Assembly("declared_file_activation_record_encoding"))
      }
      Ok(keyed_protocol_built(wire, texts=[wire]))
    },
    _ => Ok(()),
    copies=2,
  )
  let settled = match constructed {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard client_keyed_native_activation_matches_original(
    original, request, compiled, definition,
  ) else {
    return Err(Assembly("retired_declared_file_activation_record"))
  }
  Ok(settled.value)
}

///|
/// The admitted component and retained LEFT Relation, not a copied profile or
/// labels, select this existing request-plan purpose before even an empty batch.
pub fn start_client_keyed_declared_file_request_plan(
  lookup : ClientKeyedLookupInput,
  recorded_at : String,
  now_ms : Int64,
  issuer : String,
) -> Result[Unit, ClientKeyedRequestIssue] {
  guard lookup.left.composed is Some(original) &&
    client_composed_keyed_original_component(original) is Some(component) &&
    @publication.read_profile_uses_installed_rows(component.profile) &&
    lookup.native_sources is Some(sources) &&
    sources.relation is Some(_) else {
    return Err(Assembly("missing_declared_file_plan_originals"))
  }
  start_client_keyed_lookup_request_plan(
    lookup,
    native_read_profile=Some(component.profile),
    native_start=Some((recorded_at, now_ms, issuer)),
  )
}

///|
/// Retain the SAME completed page preimages for the existing Journal's ordered
/// activation CAS. This issuer neither acknowledges Store bytes nor commits a
/// page; the physical caller still owes both observations before assembly.
pub fn prepare_client_keyed_declared_file_page_record(
  page : ClientKeyedNativeCapturedPage,
  keyed_request : ClientKeyedRequest,
  request : ClientRequestIdentity,
  compiled : ClientCompiledRun,
  definition : @publication.PublicationContract,
  graph : ClientInferPlanGraph,
  max_bytes : Int32,
) -> Result[String, ClientKeyedRequestIssue] {
  guard client_keyed_native_captured_page_matches(
      page, keyed_request, request, compiled, definition, graph,
    ) &&
    keyed_request.assembly_accounting is Some(state) &&
    state.left.composed is Some(original) else {
    return Err(Assembly("foreign_declared_file_page_record"))
  }
  prepare_client_keyed_declared_file_page_record_original(
    page, keyed_request, request, compiled, definition, original, max_bytes,
  )
}

///|
fn prepare_client_keyed_declared_file_page_record_original(
  page : ClientKeyedNativeCapturedPage,
  keyed_request : ClientKeyedRequest,
  request : ClientRequestIdentity,
  compiled : ClientCompiledRun,
  definition : @publication.PublicationContract,
  original : ClientComposedKeyedOriginal,
  max_bytes : Int32,
) -> Result[String, ClientKeyedRequestIssue] {
  guard client_keyed_native_captured_page_matches_original(
      page, keyed_request, request, compiled, definition, original,
    ) &&
    keyed_request.assembly_accounting is Some(state) &&
    !state.identifying &&
    !state.growing &&
    state.native_read_profile is Some(profile) &&
    @publication.read_profile_uses_installed_rows(profile) else {
    return Err(Assembly("foreign_declared_file_page_record"))
  }
  let scope = client_request_scope_cid(request)
  let definition_cid = @publication.publication_contract_identity(definition)
  let units = @publication.publication_contract_json(page.adoption)
    .length()
    .to_int64() +
    @publication.publication_contract_json(page.event).length().to_int64() +
    @publication.publication_contract_json(page.raw).length().to_int64() +
    page.body.length().to_int64() +
    page.schema_wire.length().to_int64() +
    scope.length().to_int64() +
    definition_cid.length().to_int64()
  guard max_bytes > 0 &&
    @execution.checked_preparation_add_product(2048L, units, 6L) is Some(bound) else {
    return Err(Assembly("capacity_overflow"))
  }
  let bytes = Int64::min(bound, max_bytes.to_int64()).to_int()
  let constructed = with_keyed_protocol_construction(
    state,
    bytes,
    9L,
    9,
    2,
    fn(_) {
      guard client_keyed_native_captured_page_matches_original(
          page, keyed_request, request, compiled, definition, original,
        ) &&
        !state.identifying else {
        return Err(Assembly("retired_declared_file_page_record"))
      }
      state.identifying = true
      defer {
        state.identifying = false
      }
      let wire = encode_client_lookup_page_original(
        page,
        scope,
        definition_cid,
        bytes,
        DeclaredFile,
      ) catch {
        _ => return Err(Assembly("declared_file_page_record_encoding"))
      }
      // The managed returning frame retains the exact wire through settlement.
      Ok(keyed_protocol_built(wire, texts=[wire]))
    },
    _ => Ok(()),
    copies=2,
  )
  let settled = match constructed {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard client_keyed_native_captured_page_matches_original(
    page, keyed_request, request, compiled, definition, original,
  ) else {
    return Err(Assembly("retired_declared_file_page_record"))
  }
  Ok(settled.value)
}

///|
/// Fund the existing private Store's two encrypted objects BEFORE its callback.
/// The raw input already belongs to the Source; this same lookup retains the
/// extra encryption/read/failed-writer overlap until its actual retirement.
/// These are established executor units and actual closed envelope geometry,
/// not a Store quota, physical ACK, byte policy or another resource owner.
pub fn prepare_client_keyed_declared_file_raw_store(
  request : ClientKeyedRequest,
  raw : ClientKeyedNativeRawResponse,
) -> Result[Unit, ClientKeyedRequestIssue] {
  guard !raw.store_preparing &&
    !raw.store_prepared &&
    request.assembly_accounting is Some(state) &&
    !state.closed &&
    !state.growing &&
    !state.identifying &&
    state.left.lookup_issue is None &&
    request.attempts == 1L &&
    !request.io_complete &&
    state.selected_request is Some(same) &&
    physical_equal(same, request) &&
    state.native_read_profile is Some(profile) &&
    @publication.read_profile_uses_installed_rows(profile) &&
    state.planned_requests is Some(requests) &&
    requests.get(request.row) is Some((same, slot)) &&
    physical_equal(same, request) &&
    state.known.get(slot) is Some((_, None, Some(history))) &&
    history._retained_activation is Some(activation) &&
    @publication.lookup_raw_response_attempt(raw.metadata)
    is Some((raw_slot, 1L, _)) &&
    raw_slot == @publication.publication_contract_identity(activation.slot) &&
    @publication.lookup_raw_response_content(raw.metadata) is Some((_, size)) &&
    size >= 0L else {
    return Err(Assembly("foreign_declared_file_raw_store"))
  }
  let units = @publication.publication_contract_json(raw.metadata)
    .length()
    .to_int64()
  // Descriptor UTF-8 is at most three bytes per original UTF-16 code unit.
  // The SAME Store format uses exactly128 fixed ASCII bytes plus padded Base64.
  guard @execution.checked_preparation_add_product(0L, units, 3L)
    is Some(descriptor) &&
    @execution.checked_preparation_add_product(128L, (size + 2L) / 3L, 4L)
    is Some(content_envelope) &&
    @execution.checked_preparation_add_product(128L, (descriptor + 2L) / 3L, 4L)
    is Some(descriptor_envelope) &&
    @execution.checked_preparation_add_product(
      content_envelope, descriptor_envelope, 1L,
    )
    is Some(envelopes) &&
    @execution.execution_capacity_inventory(
      [
        // Original Store read/failed-close pieces and its existing fixed Host
        // control allowance; these are the same units as capture recovery.
        { unit: QuotedBytes, count: 65536L, copies: 2, },
        { unit: QuotedBytes, count: 4096L, copies: 1, },
        { unit: QuotedBytes, count: 32L + 12L + 16L, copies: 2, },
        // Both four-field AEAD envelopes, their parsed Strings and descriptor
        // comparison coexist with the original holding and failed writer.
        { unit: ValueNodeSlots, count: 24L, copies: 1, },
        { unit: DecodedTextBytes, count: envelopes, copies: 3, },
        { unit: CanonicalWireBytes, count: envelopes, copies: 4, },
        { unit: CanonicalWireBytes, count: size + descriptor, copies: 4, },
      ],
      [],
      RetainedAlongsideExecution,
    )
    is Some(capacity) else {
    return Err(Assembly("capacity_overflow"))
  }
  raw.store_preparing = true
  defer {
    raw.store_preparing = false
  }
  match
    keyed_lookup_body_grow(
      state,
      state.retained_bytes,
      state.execution_bytes,
      0L,
      Some(capacity),
    ) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  guard !state.closed &&
    state.left.lookup_issue is None &&
    state.selected_request is Some(same) &&
    physical_equal(same, request) &&
    request.attempts == 1L &&
    !request.io_complete &&
    history._retained_activation is Some(same) &&
    physical_equal(same, activation) else {
    return Err(Assembly("retired_declared_file_raw_store"))
  }
  raw.store_prepared = true
  Ok(())
}

///|
/// Construct the original private storage-binding DATA under the SAME lookup
/// before any Store callback. Source policy/classification and Request lifetime
/// come from its checked original, never from an arbitrary Host JSON record.
pub fn prepare_client_keyed_declared_file_raw_capture(
  compiled : ClientCompiledRun,
  definition : @publication.PublicationContract,
  request : ClientKeyedRequest,
  retention : @publication.PublicationContract,
  store_id : String,
  store_cid : String,
  availability_cid : String,
  issuer_cid : String,
  content_cid : String,
  size_bytes : Int32,
  captured_at : String,
  now_ms : Int64,
  limits : @values.ReferenceLimits,
) -> Result[ClientKeyedNativeRawResponse, ClientKeyedRequestIssue] {
  guard limits.max_bytes > 0 &&
    request.assembly_accounting is Some(state) &&
    !state.closed &&
    !state.growing &&
    !state.identifying &&
    state.left.lookup_issue is None &&
    request.attempts == 1L &&
    !request.io_complete &&
    state.selected_request is Some(same) &&
    physical_equal(same, request) &&
    state.left.composed is Some(original) &&
    physical_equal(original.compiled, compiled) &&
    physical_equal(original.definition, definition) &&
    client_composed_keyed_original_component(original) is Some(component) &&
    @publication.read_profile_uses_installed_rows(component.profile) &&
    client_keyed_acquisition_source_evidence_facts(original.keyed)
    is Some(facts) &&
    state.planned_requests is Some(requests) &&
    requests.get(request.row) is Some((same, slot)) &&
    physical_equal(same, request) &&
    state.known.get(slot) is Some((_, None, Some(history))) &&
    history._retained_activation is Some(activation) &&
    @publication.run_definition_lifetime(definition) is Some((_, until)) else {
    return Err(Assembly("foreign_declared_file_raw_capture"))
  }
  let scope = client_request_authority_scope_cid(activation.client_request)
  let units = store_id.length().to_int64() +
    store_cid.length().to_int64() +
    availability_cid.length().to_int64() +
    issuer_cid.length().to_int64() +
    facts.source_data_policy_cid.length().to_int64() +
    facts.data_classification.length().to_int64() +
    2L * scope.length().to_int64() +
    until.length().to_int64()
  guard @execution.checked_preparation_add_product(2048L, units, 6L)
    is Some(bound) else {
    return Err(Assembly("capacity_overflow"))
  }
  let bytes = Int64::min(bound, limits.max_bytes.to_int64()).to_int()
  let constructed = with_keyed_protocol_construction(
    state,
    bytes,
    12L,
    12,
    2,
    fn(_) {
      guard !state.closed &&
        state.left.lookup_issue is None &&
        state.selected_request is Some(same) &&
        physical_equal(same, request) &&
        request.attempts == 1L &&
        !request.io_complete &&
        history._retained_activation is Some(same) &&
        physical_equal(same, activation) else {
        return Err(Assembly("retired_declared_file_raw_capture"))
      }
      let binding = try {
        let writer = @encode.writer(bytes, 12, 2)
        @encode.begin_object(writer)
        for
          (name, text) in [
            ("content_store_id", store_id),
            ("content_store_cid", store_cid),
            ("workspace_scope_cid", scope),
            ("storage_scope", "workspace"),
            ("retention_class", "local-content"),
            ("expires_at", until),
            ("availability_evidence_cid", availability_cid),
            ("effective_data_policy_cid", facts.source_data_policy_cid),
            ("data_classification", facts.data_classification),
            ("issuer_contract_cid", issuer_cid),
            ("capture_authority_cid", scope),
          ] {
          @encode.key(writer, name)
          @encode.string_value(writer, text)
        }
        @encode.end_object(writer)
        @encode.finish(writer)
      } catch {
        _ => return Err(Assembly("declared_file_raw_binding_encoding"))
      }
      Ok(keyed_protocol_built(binding, texts=[binding]))
    },
    _ => Ok(()),
    copies=2,
  )
  let binding = match constructed {
    Ok(settled) => settled.value
    Err(issue) => return Err(issue)
  }
  let raw = match
    prepare_client_keyed_native_raw_response(
      compiled, definition, request, retention, binding, content_cid, size_bytes,
      captured_at, now_ms, limits,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  match prepare_client_keyed_declared_file_raw_store(request, raw) {
    Ok(_) => Ok(raw)
    Err(issue) => Err(issue)
  }
}

///|
// Capture the existing full dependency closure while the SAME lookup can
// still grow its reservation, before it becomes the Model's immutable Read.
// Each real writer/parser is funded from its original dimensions before call;
// no configured wire ceiling is substituted for a constructed body.
fn prepare_declared_file_lookup_dependencies(
  lookup : ClientKeyedLookupInput,
  completed : ClientKeyedNativeCompletion,
  physical_source : (String, String),
  max_nodes : Int32,
  max_depth : Int32,
  defer_catalog~ : Bool = false,
) -> Result[Unit, ClientKeyedRequestIssue] {
  guard lookup.identifying &&
    !lookup.closed &&
    lookup.holding is None &&
    lookup.left.lookup_issue is None &&
    lookup.native_sources is Some(state) &&
    state.dependency_bodies is None &&
    state.relation is Some(left) &&
    lookup.native_completion is Some(same) &&
    physical_equal(same, completed) else {
    return Err(Assembly("foreign_declared_file_dependency_entry"))
  }
  // Callback/Result/Map/Array controls and bounded measuring-writer frames.
  // Per-member controls, spare slots, text and parser/workspace follow below.
  with_keyed_dependency_collection(
    lookup,
    NativeDependencyCollection,
    max_nodes,
    max_depth,
    fn(phase) {
      let cursor = match begin_keyed_dependency_serial_cursor(lookup, phase) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      defer cursor.retire()
      let primary : Ref[ClientKeyedRequestIssue?] = Ref(None)

      let before = (
        bytes : Int32,
        nodes : Int32,
        depth : Int32,
        serial : KeyedDependencySerialCursor?,
      ) => {
        if primary.val is Some(_) ||
          bytes < 0 ||
          nodes < 0 ||
          depth < 0 ||
          lookup.closed ||
          lookup.left.lookup_issue is Some(_) {
          return false
        }
        match grow_keyed_dependency_body(lookup, bytes, nodes, depth, serial) {
          Ok(_) => true
          Err(issue) => {
            primary.val = Some(issue)
            false
          }
        }
      }
      let serial_cursor = Some(cursor)
      let serial = Some({
        before: Some((bytes, nodes, depth) => {
          before(bytes, nodes, depth, serial_cursor)
        }),
        begin_batch: first => {
          match cursor.begin_batch(lookup, first) {
            Ok(_) => true
            Err(issue) => {
              primary.val = Some(issue)
              false
            }
          }
        },
        record: bodies => {
          match cursor.record_body(lookup, bodies, max_nodes) {
            Ok(_) => true
            Err(issue) => {
              primary.val = Some(issue)
              false
            }
          }
        },
      })
      let bodies = match
        keyed_lookup_native_dependency_bodies_from_original(
          lookup,
          completed,
          left.response_retention,
          {
            max_entries: 4096,
            max_total_bytes: @publication.CAPTURED_EFFECT_DEPENDENCY_MAX_BYTES,
            max_references: 65536,
            max_depth,
          },
          max_nodes,
          max_depth,
          Some(physical_source),
          Some((bytes, nodes, depth, _) => before(bytes, nodes, depth, None)),
          serial~,
          retain_catalog=!defer_catalog,
        ) {
        Ok(value) => value
        Err(issue) => return Err(primary.val.unwrap_or(Dependency(issue)))
      }
      cursor.seal(lookup, bodies)
    },
  )
}
