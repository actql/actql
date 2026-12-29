///|
fn saved_result_chunk_inputs(
  capture : NativeLocalJournalCapture,
  store : @publication_store.Store,
  authority : String,
  field~ : String = "n",
  field_type~ : String = "integer",
  max_body_bytes~ : Int32 = 256,
  rows~ : Array[String] = ["{\"n\":1}", "{\"n\":2}", "{\"n\":3}"],
) -> (NativeSavedResultEvidence, @host.ClientSavedResultReadRequest) raise {
  let cid = (label : String) => "sha256:" + @sha.hex(@utf8.encode(label))
  let generation = cid("generation")
  let definition = cid("definition")
  let logical = cid("logical")
  let schema = cid("schema")
  let ordering = cid("ordering")
  let codec = cid("codec")
  let row_count = rows.length().to_int64()
  let input = @utf8.encode("[" + rows.join(",") + "]")
  let payload = @payload.prepare_publication_payload_request(
    authority,
    cid("attempt"),
    generation,
    definition,
    logical,
    schema,
    ordering,
    codec,
    max_body_bytes.to_int64(),
    row_count,
  ).unwrap()
  let staged = capture
    .with_original_read(_ => {
      store
      .begin_payload(payload)
      .bind(writer => writer.append(input).bind(_ => writer.seal()))
    })
    .unwrap()
  let payload_info = match staged {
    Ok(value) => value
    Err(@publication_store.Database(@sqlite.Physical(reason))) =>
      fail("Saved Result fixture could not seed the paired Store: " + reason)
    Err(_) => fail("Saved Result fixture could not seed the paired Store")
  }
  let evidence : NativeSavedResultEvidence = {
    capture,
    selected: {
      result_name: "answer",
      result_artifact_cid: cid("artifact"),
      result_definition_cid: definition,
      logical_result_cid: logical,
      result_schema_cid: schema,
      ordering_evidence_cid: ordering,
      effective_data_policy_cid: cid("data-policy"),
      effective_retention_policy_cid: cid("retention-policy"),
      durable_result_binding_cid: cid("binding"),
      material_generation_cid: generation,
      store_authority_cid: authority,
      codec_contract_cid: codec,
      result_fields: [field],
      row_count,
      byte_count: payload_info.generation.size,
      physical_sha256: payload_info.physical_digest[7:].to_owned(),
    },
    schema: "{\"" +
    field +
    "\":{\"nullable\":false,\"type\":\"" +
    field_type +
    "\"}}",
    max_bytes: max_body_bytes.to_int64(),
    request_scope: cid("scope"),
    evidence_capacity: { reserved_objects: 2L, reserved_bytes: 131072L, },
    clock: None,
    deletion: @host.local_sdk_delivery_deletion_fence_coordinates(
      "fixture",
      cid("scope"),
      cid("run-definition"),
    ).unwrap(),
  }
  let request : @host.ClientSavedResultReadRequest = {
    principal_id: "operator",
    purpose: "read",
    result_name: "answer",
    attempt_id: cid("delivery-attempt"),
    format: "jsonl",
    chunk_bytes: 16,
    max_output_bytes: Some(max_body_bytes.to_int64()),
    limits: { wire_bytes: 4096, nodes: 32, depth: 8, },
  }
  (evidence, request)
}

///|
fn saved_result_chunk_ports(
  store : @publication_store.Store,
  evidence : NativeSavedResultEvidence,
  request : @host.ClientSavedResultReadRequest,
  max_row_bytes~ : Int32 = 64,
) -> (
  @host.ClientSavedResultJournal[
    @host.ClientJournalOriginalDataStamp,
    NativeSavedResultEvidence,
    NativeSavedResultWriteAttempt,
    NativeSavedResultCause,
  ],
  @host.ClientSavedResultMaterialPort[
    NativeSavedResultEvidence,
    NativeSavedResultCause,
  ],
) {
  let capture = evidence.capture
  let refusal = issue => {
    @host.SavedResultStorageFailure(SavedResultNativeBinding(Adoption(issue)))
  }
  bind_native_saved_result_ports(
    store,
    request,
    {
      row: @publication.durable_result_row_limits(
        max_row_bytes,
        request.limits.depth,
      ),
      chunk_bytes: request.chunk_bytes,
      limits: request.limits,
    },
    _ => Err(@host.SavedResultOriginalMismatch),
    write => {
      capture
      .with_original_read(_ => write(capture))
      .map_err(refusal)
      .bind(result => result.map_err(refusal))
    },
    () => Ok(()),
    cause => cause,
  )
}
