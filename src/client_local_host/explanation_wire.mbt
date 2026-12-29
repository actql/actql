///|
// Cold records require the complete arbitrary-wire validator, not the fresh
// compiler's restricted item profile. Missing schema coverage is a refusal.
fn explanation_read_codec_cost(
  name : String,
  bytes : Int32,
  nodes : Int32,
  depth : Int32,
) -> Int64? {
  let codec = match explanation_read_codec_layout(name, bytes, nodes, depth) {
    Some(value) => value
    None => return None
  }
  guard @execution.preparation_representation_cost(codec.retained) is Some(r) &&
    @execution.preparation_representation_cost(codec.scratch) is Some(e) else {
    return None
  }
  @execution.checked_preparation_add_product(r, e, 1L)
}

///|
fn explanation_read_codec_layout(
  name : String,
  bytes : Int32,
  nodes : Int32,
  depth : Int32,
) -> ClientStaticPlanCodecLayout? {
  guard @publication.cold_static_plan_validation_construction(
      name,
      true,
      nodes,
      bytes.to_int64(),
      bytes,
      nodes,
      depth,
    )
    is Some(validation) &&
    client_static_plan_codec_layout(
      (bytes, nodes, depth),
      {
        record_headers: validation.owner.record_headers,
        reference_slots: validation.owner.reference_slots,
        scalar_words: validation.owner.scalar_words,
        owned_utf16_units: validation.owned_utf16_units,
        owned_wire_bytes: validation.owned_wire_bytes,
      },
      validation.owned_utf16_units,
      validation.pending_reference_items + validation.unique_reference_items,
      0L,
    )
    is Some(codec) else {
    return None
  }
  Some(codec)
}

///|
fn explanation_logical_map_scanner_bytes() -> Int64? {
  let (controls, _, _) = @publication.interactive_logical_map_binding_scanner_controls()
  @execution.preparation_representation_cost({
    record_headers: controls.record_headers,
    reference_slots: controls.reference_slots,
    scalar_words: controls.scalar_words,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  })
}

///|
// The same immutable logical map/Plan validation constructs the same key
// codecs whether reached from a historical Explanation or a live profile.
fn explanation_logical_map_binding_bytes(
  binding : @publication.InteractiveLogicalMapBindingConstruction,
) -> Int64? {
  guard @execution.preparation_representation_cost({
      record_headers: binding.owner.record_headers,
      reference_slots: binding.owner.reference_slots,
      scalar_words: binding.owner.scalar_words,
      owned_utf16_units: binding.owned_utf16_units,
      owned_wire_bytes: 0L,
    })
    is Some(own) else {
    return None
  }
  let step = if binding.steps == 0 {
    0L
  } else {
    guard explanation_read_codec_cost(
        "logical_step_key",
        binding.step_key.0,
        binding.step_key.1,
        binding.step_key.2,
      )
      is Some(value) else {
      return None
    }
    value
  }
  let port = if binding.ports == 0 {
    0L
  } else {
    guard explanation_read_codec_cost(
        "logical_port_key",
        binding.port_complete.0,
        binding.port_complete.1,
        binding.port_complete.2,
      )
      is Some(value) else {
      return None
    }
    value
  }
  guard @publication.cold_static_plan_validation_construction(
      "logical_port_key", false, 0, 0L, 0, 0, 0,
    )
    is Some(body) &&
    @execution.preparation_representation_cost({
      record_headers: body.owner.record_headers,
      reference_slots: body.owner.reference_slots,
      scalar_words: body.owner.scalar_words,
      owned_utf16_units: body.owned_utf16_units,
      owned_wire_bytes: body.owned_wire_bytes,
    })
    is Some(body) &&
    @execution.checked_preparation_add_product(own, step, 1L) is Some(cost) &&
    @execution.checked_preparation_add_product(cost, port, 1L) is Some(cost) &&
    @execution.checked_preparation_add_product(cost, body, 1L) is Some(cost) else {
    return None
  }
  Some(cost)
}

///|
pub fn retained_explanation_context_wire(
  projected : @publication_host.ClientRetainedExplanationContext?,
  namespace_id : String,
  authority_scope_cid : String,
  definition_cid : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[String, @publication_host.ClientRetainedExplanationIssue] {
  let wire = try {
    let writer = @encode.writer(max_bytes, max_nodes, max_depth)
    @encode.begin_object(writer)
    @encode.key(writer, "explanation")
    @encode.begin_object(writer)
    match projected {
      None => {
        @encode.key(writer, "reason")
        @encode.string_value(writer, "not_retained")
        @encode.key(writer, "state")
        @encode.string_value(writer, "not_projected")
      }
      Some(projected) => {
        @encode.key(writer, "state")
        @encode.string_value(writer, "projected")
        @encode.key(writer, "view")
        @encode.begin_object(writer)
        @encode.key(writer, "context")
        @identity.emit_value(projected.context, writer)
        @encode.key(writer, "facts")
        @identity.emit_value(projected.facts, writer)
        @encode.key(writer, "plan")
        @identity.emit_value(projected.plan, writer)
        @encode.key(writer, "version")
        @encode.string_value(writer, "actql-static-explanation/0.1")
        @encode.end_object(writer)
      }
    }
    @encode.end_object(writer)
    @encode.key(writer, "run_ref")
    @encode.begin_object(writer)
    @encode.key(writer, "authorityScopeCid")
    @encode.string_value(writer, authority_scope_cid)
    @encode.key(writer, "namespaceId")
    @encode.string_value(writer, namespace_id)
    @encode.key(writer, "runDefinitionCid")
    @encode.string_value(writer, definition_cid)
    @encode.end_object(writer)
    @encode.key(writer, "version")
    @encode.string_value(writer, "actql-run-explanation-context-view/0.1")
    @encode.end_object(writer)
    @encode.finish(writer)
  } catch {
    issue => return Err(Encoding(issue))
  }
  @publication.parse_interactive_run_control_shape(
    "run_explanation_context_view", wire, max_bytes, max_nodes, max_depth,
  )
  .map(_ => wire)
  .map_err(issue => Contract(issue))
}

///|
/// Project the saved explanation refusal without confusing it with absent Facts.
pub fn request_explanation_read_issue_code(
  issue : @publication_host.ClientRetainedExplanationIssue,
) -> String {
  match issue {
    InvalidReadLimits | Encoding(@encode.OutputLimit) =>
      "RunExplanationReadLimit"
    _ => "RunExplanationEncodingRejected"
  }
}
