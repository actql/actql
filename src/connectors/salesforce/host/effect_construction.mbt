///|
/// The installing salesforceWriteDriver closure, its returned original method
/// view and the initializer's one result holder. Installed Mapping/Catalog,
/// Site, namespace functions and limits are borrowed from this SAME parent.
/// This does not fund later per-Run callbacks or infer a managed recipe.
pub fn effect_driver_construction_capacity() -> @execution.ExecutionCapacity? {
  // Six helpers, twelve public callbacks and eight installation views.
  @installed_effect.installed_binding_capacity(
    OperationFamilies(kinds=3),
    methods=26,
  )
}

///|
/// Recovery keeps this connector bundle's original Preview identity through
/// request reconstruction, then returns only the requests and Catalogs. The
/// complete identity constructor is therefore private capture workspace, not
/// another permanently retained Preview or an allowance inferred from rows.
pub fn effect_recovery_preview_construction_capacity(
  bytes : Int32,
  nodes : Int32,
  depth : Int32,
) -> @execution.ExecutionCapacity? {
  guard @publication.effect_preview_identity_construction_inventory(
      bytes, nodes, depth,
    )
    is Some(peak) else {
    return None
  }
  @execution.preparation_storage_capacity({
    retained: @execution.empty_preparation_units(),
    workspace: {
      record_headers: peak.record_headers,
      reference_slots: peak.reference_slots,
      scalar_words: peak.scalar_words,
      owned_utf16_units: peak.owned_utf16_units,
      owned_wire_bytes: peak.owned_wire_bytes,
    },
  })
}

///|
/// prepare_write_projection -> prepare_execution_write_body -> original
/// SingleWriteRequest/CID and target JSON export. Body DATA stays preserving;
/// only the existing external-ID URI owner performs its original NFC step.
/// Input String/Bytes, Host JSON output, HTTP and recovery are composed by the
/// same checked implementation recipe, never inferred from these quantities.
pub fn effect_request_construction_capacity(
  body : @catalog.WriteBodyLimits,
  request : @catalog.WriteRequestLimits,
  fields : Int32,
  field_name_units : Int32,
  api_units : Int32,
  resource_units : Int32,
) -> @execution.ExecutionCapacity? {
  if body.max_bytes < 1 ||
    body.max_nodes < 1 ||
    body.max_depth < 1 ||
    request.max_path_bytes < 1 ||
    request.max_target_bytes < 1 ||
    request.max_body_bytes < 1 ||
    fields < 1 ||
    field_name_units < 1 ||
    api_units < 1 ||
    resource_units < 1 {
    return None
  }
  @installed_effect.path_record_request_capacity(
    {
      max_input_bytes: body.max_bytes,
      max_nodes: body.max_nodes,
      max_depth: body.max_depth,
    },
    request.max_target_bytes,
    fields,
    field_name_units,
    "/services/data//sobjects//".length(),
    api_units,
    resource_units,
  )
}

///|
/// ONE target response followed by its original Preview-row projection.
/// The physical response Bytes and original request/Catalog are borrowed.
/// This inventory keeps their returned observation/row, original before wire
/// and all target identity digests; HTTP/credential/Host parsing is composed
/// by the existing Plan recipe, not granted by this constructor quantity.
pub fn effect_target_construction_capacity(
  limits : @catalog.TargetObservationLimits,
  fields : Int32,
) -> @execution.ExecutionCapacity? {
  @installed_effect.identified_target_capacity(
    {
      max_input_bytes: limits.max_bytes,
      max_nodes: limits.max_nodes,
      max_depth: limits.max_depth,
    },
    limits.max_identity_bytes,
    fields,
  )
}

///|
/// Original single-record success/rejection classification, typed outcome
/// writer, and the subsequent data-key Preview-row/outcome correspondence.
/// Unknown/unclassified replies retain the physical observation in its old
/// owner; this quantity neither classifies one nor acknowledges its cleanup.
pub fn effect_response_construction_capacity(
  limits : @catalog.WriteCollectionResponseLimits,
  identity_bytes : Int32,
  fields : Int32,
) -> @execution.ExecutionCapacity? {
  @installed_effect.correlated_row_reply_capacity(
    limits.max_bytes,
    limits.max_nodes,
    limits.max_depth,
    identity_bytes,
    fields,
  )
}
