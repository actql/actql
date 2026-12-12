///|
/// The sealed record and its original allocation from one physical Read.
pub struct LocalSDKObservedPayload[Binding] {
  sealed_row : @host.ClientJournalPhysicalRow
  record : @payload.PublicationPayloadRecord
  generation : @payload.PublicationPayloadGeneration
  allocation_row : @host.ClientJournalPhysicalRow
  allocation : @payload.PublicationPayloadAllocation
  directory : @payload.PublicationPayloadOwnership
  binding : Binding
}

///|
pub fn[Binding] LocalSDKObservedPayload::physical_original(
  self : Self[Binding],
) -> (String, @payload.PublicationPayloadGeneration) {
  (
    @payload.publication_payload_object_name(
      @payload.publication_payload_record_request(self.record),
    ),
    self.generation,
  )
}

///|
pub(all) enum LocalSDKPayloadOriginalIssue[E] {
  PayloadObservation(E)
  ChangedPayloadRow
  InvalidSealedRecord(LocalSDKReadOriginalsIssue)
  InvalidPayloadAllocation
}

///|
/// The caller lends the original physical Read. Common selects and admits the
/// Sealed record before consuming its allocation. FD and generation custody
/// remain with the caller.
pub fn[E] observe_local_sdk_saved_payload_original(
  source : LocalSDKReadSource,
  account : @authorization.AdmittedAccountConfiguration,
  owner : @publication.PublicationCommitPreparation,
  view : @publication.PublicationCommitReadView,
  result_name : String,
  key : String,
  extent : Int32,
  read : (String, String, Int32) -> Result[@host.ClientJournalPhysicalRow?, E],
) -> Result[
  LocalSDKObservedPayload[@publication.PublicationContract],
  LocalSDKPayloadOriginalIssue[E],
] {
  observe_local_sdk_payload_original(key, extent, read, record => {
    validate_local_sdk_saved_payload_record(
      source, account, owner, view, result_name, record,
    )
  })
}

///|
pub fn[E] observe_local_sdk_committed_payload(
  original : @host.ClientCommittedResultRead,
  read : (String, String, Int32) -> Result[@host.ClientJournalPhysicalRow?, E],
) -> Result[LocalSDKObservedPayload[Unit], LocalSDKPayloadOriginalIssue[E]] {
  observe_local_sdk_exact_result_payload(
    original.publication_attempt_cid,
    original.selected.selected().material(),
    read,
  )
}

///|
/// Admit the selected Result's sealed bytes and allocation. The caller owns
/// the admitted publication view and keeps the physical reader.
pub fn[E] observe_local_sdk_exact_result_payload(
  attempt : String,
  material : @publication.CommittedResultRead,
  read : (String, String, Int32) -> Result[@host.ClientJournalPhysicalRow?, E],
) -> Result[LocalSDKObservedPayload[Unit], LocalSDKPayloadOriginalIssue[E]] {
  observe_local_sdk_payload_original(
    material.material_generation_cid,
    @payload.publication_payload_record_transport_bytes,
    read,
    record => check_local_sdk_payload_record_material(attempt, material, record),
  )
}

///|
/// Observe the exact allocation for a payload named by authenticated
/// Effect capture evidence. The caller still verifies the physical bytes.
pub fn[E] observe_local_sdk_effect_capture_payload(
  material : String,
  digest : String,
  bytes : Int64,
  authority : String,
  read : (String, String, Int32) -> Result[@host.ClientJournalPhysicalRow?, E],
  reclaiming~ : Bool = false,
) -> Result[LocalSDKObservedPayload[Unit], LocalSDKPayloadOriginalIssue[E]] {
  observe_local_sdk_payload_original(
    material,
    @payload.publication_payload_record_transport_bytes,
    read,
    record => {
      let request = @payload.publication_payload_record_request(record)
      let state = @payload.publication_payload_record_state(record)
      guard (
          state is Sealed || (reclaiming && state is (Reclaiming | Reclaimed))
        ) &&
        @payload.publication_payload_record_generation(record)
        is Some(generation) &&
        generation.size == bytes &&
        @payload.publication_payload_record_actual_bytes(record) == bytes &&
        @payload.publication_payload_record_digest(record) == digest &&
        @payload.publication_payload_request_store_authority(request) ==
        authority &&
        @payload.publication_payload_material_identity(request) == material else {
        return Err(InvalidOriginal)
      }
      Ok(())
    },
  )
}

///|
/// Open the sealed payload of an admitted Effect Source. Its custody row
/// binds the exact payload request and bytes to the original Run and Source.
pub fn[E] observe_local_sdk_effect_source_payload(
  run : @publication.PublicationContract,
  source : @publication.CapturedEffectSourceArtifact,
  authority : String,
  max_record_bytes : Int32,
  read : (String, String, Int32) -> Result[@host.ClientJournalPhysicalRow?, E],
) -> Result[LocalSDKObservedPayload[String], LocalSDKPayloadOriginalIssue[E]] {
  let key = @publication.captured_effect_source_holding_cid(source)
  let payload = match
    observe_local_sdk_payload_original(
      key,
      @payload.publication_payload_record_transport_bytes,
      read,
      record => {
        let request = @payload.publication_payload_record_request(record)
        guard @publication.captured_effect_source_payload_facts(source, run)
          is Some((logical, schema, rows, _)) &&
          @publication.captured_effect_source_store_authority_cid(source) ==
          authority &&
          @payload.publication_payload_request_store_authority(request) ==
          authority &&
          @payload.publication_payload_request_logical_relation(request) ==
          logical &&
          @payload.publication_payload_request_schema(request) == schema &&
          @payload.publication_payload_request_row_count(request) == rows &&
          @payload.publication_payload_record_state(record) is Sealed &&
          @payload.publication_payload_record_generation(record)
          is Some(generation) &&
          @payload.publication_payload_record_actual_bytes(record) ==
          generation.size &&
          @payload.publication_payload_request_json(request) is Ok(request_wire) else {
          return Err(InvalidOriginal)
        }
        @publication.native_effect_source_custody_record_json(
          run,
          source,
          request_wire,
          authority,
          @payload.publication_payload_record_digest(record),
          generation.size,
          false,
          max_record_bytes,
        ).map_err(_ => InvalidOriginal)
      },
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  match read("effect_source_custody", key, max_record_bytes) {
    Err(issue) => Err(PayloadObservation(issue))
    Ok(Some(row)) if row.key == key && row.body == @utf8.encode(payload.binding) =>
      Ok({
        ..payload,
        binding: @payload.publication_payload_record_digest(payload.record),
      })
    _ => Err(ChangedPayloadRow)
  }
}

///|
/// The member has its own custody row and names the original physical
/// request. The same verified allocation and sealed generation serve both.
pub fn local_sdk_effect_source_share_body(
  run : @publication.PublicationContract,
  original : @publication.CapturedEffectSourceArtifact,
  member_source : @publication.CapturedEffectSourceArtifact,
  payload : LocalSDKObservedPayload[String],
  authority : String,
  max_record_bytes : Int32,
) -> Bytes? {
  let original_key = @publication.captured_effect_source_holding_cid(original)
  let member_key = @publication.captured_effect_source_holding_cid(
    member_source,
  )
  guard original_key != member_key &&
    payload.sealed_row.key == original_key &&
    @publication.captured_effect_source_artifact_cid(original) ==
    @publication.captured_effect_source_artifact_cid(member_source) &&
    @publication.captured_effect_source_store_authority_cid(original) ==
    authority &&
    @publication.captured_effect_source_store_authority_cid(member_source) ==
    authority &&
    @publication.captured_effect_source_payload_facts(original, run)
    is Some(original_facts) &&
    @publication.captured_effect_source_payload_facts(member_source, run) ==
    Some(original_facts) else {
    return None
  }
  let request = @payload.publication_payload_record_request(payload.record)
  guard @payload.publication_payload_material_identity(request) == original_key &&
    @payload.publication_payload_request_json(request) is Ok(wire) else {
    return None
  }
  match
    @publication.native_effect_source_custody_record_json(
      run,
      member_source,
      wire,
      authority,
      payload.binding,
      payload.generation.size,
      false,
      max_record_bytes,
    ) {
    Ok(body) => Some(@utf8.encode(body))
    Err(_) => None
  }
}

///|
fn[E, Binding] observe_local_sdk_payload_original(
  key : String,
  extent : Int32,
  read : (String, String, Int32) -> Result[@host.ClientJournalPhysicalRow?, E],
  admit_record : (@payload.PublicationPayloadRecord) -> Result[
    Binding,
    LocalSDKReadOriginalsIssue,
  ],
) -> Result[LocalSDKObservedPayload[Binding], LocalSDKPayloadOriginalIssue[E]] {
  fn read_original(
    namespace_name : String,
  ) -> Result[@host.ClientJournalPhysicalRow, LocalSDKPayloadOriginalIssue[E]] {
    match read(namespace_name, key, extent) {
      Err(issue) => Err(PayloadObservation(issue))
      Ok(Some(row)) if row.key == key &&
        row.revision >= 0L &&
        row.body.length() <= extent => Ok(row)
      _ => Err(ChangedPayloadRow)
    }
  }
  let sealed_row = match read_original(@payload.PUBLICATION_PAYLOAD_NAMESPACE) {
    Ok(row) => row
    Err(issue) => return Err(issue)
  }
  let durable = match
    @payload.admit_observed_publication_payload_record(
      key,
      sealed_row.revision,
      sealed_row.body,
    ) {
    Ok(value) => value
    Err(@payload.StateCollision) => return Err(ChangedPayloadRow)
    Err(_) => return Err(InvalidSealedRecord(InvalidOriginal))
  }
  let record = match
    @payload.restore_durable_publication_payload_record(durable) {
    Ok(record) => record
    Err(_) => return Err(InvalidSealedRecord(InvalidOriginal))
  }
  let binding = match admit_record(record) {
    Ok(binding) => binding
    Err(issue) => return Err(InvalidSealedRecord(issue))
  }
  let request = @payload.publication_payload_record_request(record)
  guard @payload.publication_payload_record_generation(record)
    is Some(generation) else {
    return Err(ChangedPayloadRow)
  }
  let allocation_row = match
    read_original(@payload.publication_payload_allocation_namespace()) {
    Ok(row) => row
    Err(issue) => return Err(issue)
  }
  guard @payload.admit_publication_payload_allocation(
      request,
      allocation_row.body,
    )
    is Ok(allocation) &&
    @payload.publication_payload_allocation_ownership(allocation)
    is Some(directory) else {
    return Err(InvalidPayloadAllocation)
  }
  Ok({
    sealed_row,
    record,
    generation,
    allocation_row,
    allocation,
    directory,
    binding,
  })
}

///|
pub fn[E] match_local_sdk_payload_row(
  row : @host.ClientJournalPhysicalRow,
  namespace_name : String,
  read : (String, String, Int32) -> Result[@host.ClientJournalPhysicalRow?, E],
) -> Result[Unit, LocalSDKPayloadOriginalIssue[E]] {
  match read(namespace_name, row.key, row.body.length()) {
    Err(issue) => Err(PayloadObservation(issue))
    Ok(Some(current)) if current.key == row.key &&
      current.revision == row.revision &&
      current.body == row.body => Ok(())
    _ => Err(ChangedPayloadRow)
  }
}

///|
/// The returned binding is the original committed body, never a newly issued
/// binding. A copied ordinal, current policy or equal-looking physical digest
/// cannot substitute a foreign view/request or a non-Sealed/opaque record.
pub fn validate_local_sdk_saved_payload_record(
  source : LocalSDKReadSource,
  account : @authorization.AdmittedAccountConfiguration,
  owner : @publication.PublicationCommitPreparation,
  view : @publication.PublicationCommitReadView,
  result_name : String,
  record : @payload.PublicationPayloadRecord,
) -> Result[@publication.PublicationContract, LocalSDKReadOriginalsIssue] {
  guard source.origin is Saved(_) else { return Err(InvalidOriginal) }
  match source.validate_view(owner, view) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  match source.validate_current(account, result_name) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let material = match
    owner.observed_result_read_materials(view, result_name, 16) {
    Ok(value) => value
    Err(issue) => return Err(StoredChain(issue))
  }
  select_local_sdk_payload_binding(owner, view, material.read).bind(source => {
    validate_local_sdk_payload_record_material(source, material.read, record)
  })
}

///|
fn select_local_sdk_payload_binding(
  owner : @publication.PublicationCommitPreparation,
  view : @publication.PublicationCommitReadView,
  read : @publication.CommittedResultRead,
) -> Result[
  (String, @publication.PublicationContract),
  LocalSDKReadOriginalsIssue,
] {
  let attempt = match owner.view_contract(view, 6) {
    Ok(value) => value
    Err(issue) => return Err(StoredChain(Commit(issue)))
  }
  for i = 0; i < 16; i = i + 1 {
    match owner.view_binding(view, i) {
      Ok(binding) if @publication.publication_contract_identity(binding) ==
        read.durable_result_binding_cid =>
        return Ok(
          (@publication.publication_contract_identity(attempt), binding),
        )
      Ok(_) => ()
      Err(_) => break
    }
  }
  Err(InvalidOriginal)
}

///|
fn validate_local_sdk_payload_record_material(
  source : (String, @publication.PublicationContract),
  read : @publication.CommittedResultRead,
  record : @payload.PublicationPayloadRecord,
) -> Result[@publication.PublicationContract, LocalSDKReadOriginalsIssue] {
  let (attempt, binding) = source
  check_local_sdk_payload_record_material(attempt, read, record).map(_ =>
    binding)
}

///|
fn check_local_sdk_payload_record_material(
  attempt : String,
  read : @publication.CommittedResultRead,
  record : @payload.PublicationPayloadRecord,
) -> Result[Unit, LocalSDKReadOriginalsIssue] {
  let request = @payload.publication_payload_record_request(record)
  guard @payload.publication_payload_record_state(record) is Sealed &&
    @payload.publication_payload_record_generation(record) is Some(generation) &&
    @payload.publication_payload_record_ownership(record) is Some(_) &&
    @payload.publication_payload_record_opaque_generation(record) is None &&
    @payload.publication_payload_record_opaque_ownership(record) is None &&
    generation.size == read.byte_count &&
    @payload.publication_payload_record_actual_bytes(record) == read.byte_count &&
    @payload.publication_payload_record_digest(record) ==
    "sha256:" + read.physical_sha256 &&
    @payload.publication_payload_request_attempt(request) == attempt &&
    @payload.publication_payload_request_result_definition(request) ==
    read.result_definition_cid &&
    @payload.publication_payload_request_logical_relation(request) ==
    read.logical_result_cid &&
    @payload.publication_payload_request_schema(request) ==
    read.result_schema_cid &&
    @payload.publication_payload_request_ordering_evidence(request) ==
    read.ordering_evidence_cid &&
    @payload.publication_payload_request_codec(request) ==
    read.codec_contract_cid &&
    @payload.publication_payload_request_row_count(request) == read.row_count &&
    @payload.publication_payload_request_max_bytes(request) == read.byte_count &&
    @payload.publication_payload_request_store_authority(request) ==
    read.store_authority_cid &&
    @payload.publication_payload_material_identity(request) ==
    read.material_generation_cid else {
    return Err(InvalidOriginal)
  }
  Ok(())
}
