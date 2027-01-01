///|
/// Immutable admitted content and the current authority for one physical copy.
/// No table/file/session representation is visible to the common engine.
struct RetainedOutputMaterial {
  receipt : AdmittedOutputStreamReceipt
  storage_bytes : Int64
  available : () -> Bool
  mut value_measurement : RetainedValueMeasurement?
  mut references : CompletedExportReferences?
}

///|
/// Typed implementation payload, never cast by common execution. Only the exact
/// material installed at completion can recover this handle for a consumer.
struct RetainedOutputHandle[T] {
  material : RetainedOutputMaterial
  payload : T
}

///|
/// Existing cleanup owners may retire the exact installed material after its
/// Store has become unavailable. This accessor grants no receiving/read right;
/// reclamation itself refuses a live physical copy.
pub fn completed_output_retained_material(
  output : CompletedOutput,
) -> RetainedOutputMaterial? {
  output.representation
}

///|
/// Opaque physical-copy lookup for installed Host wiring. A lookup is neither
/// receiving admission nor authority inferred from an equal content identity.
pub fn producer_read_retained_material(
  input : ProducerRead,
) -> RetainedOutputMaterial? {
  if producer_read_available(input) {
    input.bound.output.representation
  } else {
    None
  }
}

///|
/// Trusted Store/Host construction, not a completion constructor. The installed
/// implementation must bind the receipt's exact provisional batches to verified
/// immutable storage and attach its own retention/revocation condition here.
pub fn[T] retain_admitted_output_stream(
  receipt : AdmittedOutputStreamReceipt,
  payload : T,
  available : () -> Bool,
) -> RetainedOutputHandle[T] {
  {
    material: {
      receipt,
      storage_bytes: receipt.bytes.to_int64(),
      available,
      value_measurement: receipt.value_measurement,
      references: None,
    },
    payload,
  }
}

///|
/// Installed Store/Host construction for a verified noncanonical representation.
/// The Store must verify the conversion from the receipt's exact admitted values
/// (including order) and seal immutable storage before constructing this handle.
/// storage_bytes is the physical holding quantity, not the canonical row size.
/// It grants neither completion nor a reservation; the receiving execution must
/// still check it against its previously admitted physical storage allocation.
/// A physical digest must never replace the content receipt's logical CID.
pub fn[T] retain_admitted_output_representation(
  receipt : AdmittedOutputStreamReceipt,
  payload : T,
  storage_bytes : Int64,
  available : () -> Bool,
) -> Result[RetainedOutputHandle[T], TrustedOutputIssue] {
  if storage_bytes < 0L {
    return Err(InvalidLimits)
  }
  if !available() {
    return Err(NotRetained)
  }
  Ok({
    material: {
      receipt,
      storage_bytes,
      available,
      value_measurement: receipt.value_measurement,
      references: None,
    },
    payload,
  })
}

///|
/// Quantity of this exact live physical copy. Content identity/encoding budgets
/// continue to use its logical receipt; equal CIDs cannot select another copy.
pub fn retained_output_storage_bytes(
  material : RetainedOutputMaterial,
) -> Int64? {
  if (material.available)() {
    Some(material.storage_bytes)
  } else {
    None
  }
}

///|
pub fn[T] retained_output_material(
  handle : RetainedOutputHandle[T],
) -> RetainedOutputMaterial {
  handle.material
}

///|
pub fn retained_output_matches_receipt(
  material : RetainedOutputMaterial,
  receipt : AdmittedOutputStreamReceipt,
) -> Bool {
  physical_equal(material.receipt, receipt) && (material.available)()
}

///|
pub fn[T] retained_producer_payload(
  handle : RetainedOutputHandle[T],
  input : ProducerRead,
) -> T? {
  if !producer_read_available(input) {
    return None
  }
  guard input.bound.output.representation is Some(material) &&
    physical_equal(material, handle.material) &&
    (material.available)() else {
    return None
  }
  Some(handle.payload)
}

///|
/// Recover the physical copy installed for this exact completed occurrence.
/// This is for an installed Host converting an already completed Result; it
/// does not grant a new completion or accept an equal CID as another copy.
pub fn[T] retained_completed_payload(
  handle : RetainedOutputHandle[T],
  output : CompletedOutput,
) -> T? {
  if !completed_output_available(output) {
    return None
  }
  guard output.representation is Some(material) &&
    physical_equal(material, handle.material) &&
    (material.available)() else {
    return None
  }
  Some(handle.payload)
}

///|
/// A Host may retain an opaque file beside the Local export material. Recover
/// it only for the exact completed occurrence that installed that material.
pub fn retained_completed_material_matches(
  material : RetainedOutputMaterial,
  output : CompletedOutput,
) -> Bool {
  completed_output_available(output) &&
  output.representation is Some(installed) &&
  physical_equal(installed, material) &&
  (material.available)()
}

///|
/// Exact owned consumer projection into the source representation. Positional
/// metadata only: no cell materialization or permission to substitute a copy.
pub fn[T] retained_producer_columns(
  handle : RetainedOutputHandle[T],
  input : ProducerRead,
  max_entries : Int32,
) -> Array[Int32]? {
  if max_entries < 0 ||
    input.columns.length() > max_entries ||
    retained_producer_payload(handle, input) is None {
    return None
  }
  Some(input.columns.copy())
}

///|
struct TrustedRetainedOutputPort[P] {
  generated : CompletionPreparation
  target : @pipeline.Target
  inputs : Array[FixedRelationRead]
  input_bindings : Array[ProducerBindingIdentity]
  verify : (P) -> RetainedOutputMaterial?
}

///|
/// Installed, proof-typed execution/retention verifier. Value admission alone
/// is insufficient. The implementation must verify exact attempt, obligations,
/// transport, settlement and immutable storage binding before returning material.
/// The public consumer/Program cannot supply or replace this verifier.
pub fn[P] prepare_trusted_retained_output_port(
  generated : CompletionPreparation,
  target : @pipeline.Target,
  max_entries : Int32,
  max_name_bytes : Int32,
  verify : (P) -> RetainedOutputMaterial?,
  inputs? : Array[ProducerRead],
) -> Result[TrustedRetainedOutputPort[P], TrustedOutputIssue] {
  prepare_trusted_retained_output_port_for_fixed_inputs(
    generated,
    target,
    max_entries,
    max_name_bytes,
    verify,
    inputs?=inputs.map(reads => reads.map(fixed_completed_relation_read)),
  )
}

///|
pub fn[P] prepare_trusted_retained_output_port_for_fixed_inputs(
  generated : CompletionPreparation,
  target : @pipeline.Target,
  max_entries : Int32,
  max_name_bytes : Int32,
  verify : (P) -> RetainedOutputMaterial?,
  inputs? : Array[FixedRelationRead],
) -> Result[TrustedRetainedOutputPort[P], TrustedOutputIssue] {
  let (_, _, input_bindings) = match
    validate_trusted_output_contract_with_inputs(
      generated,
      target,
      max_entries,
      max_name_bytes,
      inputs.map(reads => reads.map(trusted_output_fixed_relation_input)),
    ) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  Ok({
    generated,
    target,
    inputs: inputs.map(values => values.copy()).unwrap_or([]),
    input_bindings,
    verify,
  })
}

///|
/// Seal execution evidence once. Afterwards only this result's representation
/// lifetime is consulted, never the upstream inputs' present availability.
pub fn[P] complete_trusted_retained_output(
  port : TrustedRetainedOutputPort[P],
  proof : P,
) -> Result[CompletedOutput, TrustedOutputIssue] {
  for input in port.inputs {
    if !fixed_relation_read_available(input) {
      return Err(ForeignInputs)
    }
  }
  guard (port.verify)(proof) is Some(material) && (material.available)() else {
    return Err(Unverified)
  }
  let receipt = material.receipt
  let owner = completion_preparation_owner(port.generated)
  let prepared = @lower.bound_preparation(owner)
  if !physical_equal(receipt.owner, owner) || receipt.target != port.target {
    return Err(ForeignOutput)
  }
  guard @lower.preparation_schema_at(prepared, port.target) is Some(schema) &&
    physical_equal(schema, receipt.schema) else {
    return Err(ForeignOutput)
  }
  // A verifier must not revoke an input while reporting completion.
  for input in port.inputs {
    if !fixed_relation_read_available(input) {
      return Err(ForeignInputs)
    }
  }
  let completion : CompletedSequence = {
    result_identity: Ref(()),
    readmitted: false,
    serialization_output: port.generated.serialization_output,
    contracts: port.generated.contracts,
    sequence: port.generated.sequence,
    store: RetainedStore(
      @lower.preparation_input_count(prepared),
      port.target,
      material,
    ),
    _producer_inputs: [],
    input_bindings: port.input_bindings,
    live: None,
  }
  Ok({
    completion,
    target: port.target,
    table: None,
    representation: Some(material),
    reference_free: false,
  })
}
