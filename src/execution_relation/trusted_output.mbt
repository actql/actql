///|
/// Trusted Host wiring, not a Connector registration or Program capability.
/// The verifier must return only exact retained material from successful live
/// execution evidence. Creating this port is part of the Host's trusted base.
/// Provider-facing entry points must install their verifier internally.
/// Verification is synchronous and side-effect-free, including repeated checks.
struct TrustedOutputPort[P] {
  generated : CompletionPreparation
  target : @pipeline.Target
  id : String
  names : Array[String]
  verify : (P) -> AdmittedOutputRows?
  input_bindings : Array[ProducerBindingIdentity]
}

///|
/// One exact trusted input used to establish Relation output provenance.
/// Carrier references retain only their checked use-site binding and current
/// availability; this value does not expose the underlying family storage.
struct TrustedOutputInput {
  value : TrustedOutputInputValue
}

///|
priv enum TrustedOutputInputValue {
  RelationInput(ProducerRead)
  SuppliedRelationInput(SuppliedRelationRead)
  CarrierInput(@managed_carrier.ProducerReadReference)
}

///|
pub fn trusted_output_relation_input(
  input : ProducerRead,
) -> TrustedOutputInput {
  { value: RelationInput(input), }
}

///|
pub fn trusted_output_supplied_relation_input(
  input : SuppliedRelationRead,
) -> TrustedOutputInput {
  { value: SuppliedRelationInput(input), }
}

///|
pub fn trusted_output_carrier_input(
  input : @managed_carrier.ProducerReadReference,
) -> TrustedOutputInput {
  { value: CarrierInput(input), }
}

///|
#derive(Eq, Debug)
pub(all) enum TrustedOutputIssue {
  InvalidLimits
  Limit
  InvalidTarget
  NotRetained
  Unverified
  ForeignOutput
  ForeignInputs
}

///|
/// A low-level trusted-runtime API, deliberately not a raw-data completion
/// constructor. Do not expose verifier installation through untrusted exports.
/// Fixed-input Compute supplies its exact receiving ports; Acquisition omits
/// them and does not claim fixed-input provenance. The saved identities retain
/// neither input rows nor a liveness callback to an upstream result. The installed
/// verifier must still validate live inputs before sealing successful output.
pub fn[P] prepare_trusted_output_port(
  generated : CompletionPreparation,
  target : @pipeline.Target,
  max_entries : Int32,
  max_name_bytes : Int32,
  verify : (P) -> AdmittedOutputRows?,
  inputs? : Array[ProducerRead],
) -> Result[TrustedOutputPort[P], TrustedOutputIssue] {
  let (id, names, input_bindings) = match
    validate_trusted_output_contract(
      generated, target, max_entries, max_name_bytes, inputs,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  Ok({ generated, target, id, names, verify, input_bindings, })
}

///|
/// Carrier-aware trusted output construction. Every supplied use site must
/// match its exact external input position and remain available at admission.
pub fn[P] prepare_trusted_output_port_with_inputs(
  generated : CompletionPreparation,
  target : @pipeline.Target,
  max_entries : Int32,
  max_name_bytes : Int32,
  verify : (P) -> AdmittedOutputRows?,
  inputs? : Array[TrustedOutputInput],
) -> Result[TrustedOutputPort[P], TrustedOutputIssue] {
  let (id, names, input_bindings) = match
    validate_trusted_output_contract_with_inputs(
      generated, target, max_entries, max_name_bytes, inputs,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  Ok({ generated, target, id, names, verify, input_bindings, })
}

///|
fn validate_trusted_output_contract(
  generated : CompletionPreparation,
  target : @pipeline.Target,
  max_entries : Int32,
  max_name_bytes : Int32,
  inputs : Array[ProducerRead]?,
  verified_managed_inputs~ : Bool = false,
) -> Result[
  (String, Array[String], Array[ProducerBindingIdentity]),
  TrustedOutputIssue,
] {
  validate_trusted_output_contract_with_inputs(
    generated,
    target,
    max_entries,
    max_name_bytes,
    inputs.map(values => values.map(trusted_output_relation_input)),
    verified_managed_inputs~,
  )
}

///|
fn validate_trusted_output_contract_with_inputs(
  generated : CompletionPreparation,
  target : @pipeline.Target,
  max_entries : Int32,
  max_name_bytes : Int32,
  inputs : Array[TrustedOutputInput]?,
  verified_managed_inputs~ : Bool = false,
) -> Result[
  (String, Array[String], Array[ProducerBindingIdentity]),
  TrustedOutputIssue,
] {
  let cursor = match
    start_trusted_output_preparation(
      generated,
      target,
      max_entries,
      max_name_bytes,
      inputs,
      verified_managed_inputs~,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  while true {
    match advance_trusted_output_preparation(cursor) {
      Ok(false) => ()
      Ok(true) => return Ok((cursor.id, cursor.names, cursor.input_bindings))
      Err(issue) => {
        cancel_trusted_output_preparation(cursor)
        return Err(issue)
      }
    }
  }
  Err(Unverified)
}

///|
/// Exact binding admission precedes row execution. Name validation is a
/// separate cursor over borrowed immutable schema spellings, not authority.
priv struct TrustedOutputPreparation {
  generated : CompletionPreparation
  target : @pipeline.Target
  schema : @schema.Schema
  id : String
  input_bindings : Array[ProducerBindingIdentity]
  names : Array[String]
  max_entries : Int32
  mut bytes : Int32
  mut phase : Int32
  mut column : Int32
  mut offset : Int32
  mut closed : Bool
}

///|
/// A bounded operation uses its checked Task ports or its own authored
/// receiving edges when started as an individual kernel.
fn start_generated_operation_output_preparation(
  generated : GeneratedSequence,
  target : @pipeline.Target,
  inputs : Array[TrustedOutputInput],
  max_entries : Int32,
  max_name_bytes : Int32,
) -> Result[TrustedOutputPreparation, TrustedOutputIssue] {
  let completion = match (generated.completion_scope, target) {
    (AuthoredSequence, Step(step)) =>
      completion_preparation_with_origins(
        generated,
        completion_interval_input_origins(
          generated_sequence_owner(generated),
          step,
          step + 1,
        ),
      )
    _ => generated_completion_preparation(generated)
  }
  start_trusted_output_preparation(
    completion,
    target,
    max_entries,
    max_name_bytes,
    Some(inputs),
  )
}

///|
fn start_trusted_output_preparation(
  generated : CompletionPreparation,
  target : @pipeline.Target,
  max_entries : Int32,
  max_name_bytes : Int32,
  inputs : Array[TrustedOutputInput]?,
  verified_managed_inputs~ : Bool = false,
) -> Result[TrustedOutputPreparation, TrustedOutputIssue] {
  if max_entries < 0 || max_name_bytes < 0 {
    return Err(InvalidLimits)
  }
  let owner = completion_preparation_owner(generated)
  let input_bindings = []
  if target is Input(_) && inputs is None && !verified_managed_inputs {
    // An input-only completion must retain the exact receiving authority;
    // material validation alone is not proof that this input was acquired.
    return Err(ForeignInputs)
  }
  if inputs is Some(inputs) {
    if inputs.length() > max_entries {
      return Err(Limit)
    }
    if inputs.length() != completion_preparation_input_count(generated) {
      return Err(ForeignInputs)
    }
    for index, input in inputs {
      let origin = generated.input_origins[index]
      match input.value {
        RelationInput(input) => {
          if !fixed_relation_read_has_task_input(
              CompletedRelation(input),
              owner,
              origin,
            ) ||
            !producer_read_available(input) {
            return Err(ForeignInputs)
          }
          input_bindings.push(input.bound.identity)
        }
        SuppliedRelationInput(input) => {
          if !fixed_relation_read_has_task_input(
              SuppliedRelation(input),
              owner,
              origin,
            ) ||
            !supplied_relation_read_available(input) {
            return Err(ForeignInputs)
          }
          input_bindings.push(supplied_relation_read_identity(input))
        }
        CarrierInput(input) => {
          let exact = match origin {
            OperationOperand(step, port) =>
              @managed_carrier.producer_read_reference_matches_operation_input(
                input, owner, step, port,
              )
            DeclaredInput(port) =>
              @managed_carrier.producer_read_reference_matches_input(
                input, owner, port,
              )
          }
          if !exact {
            return Err(ForeignInputs)
          }
          input_bindings.push({
            input_index: index,
            carrier: Some(input),
            origin: Relation,
          })
        }
      }
    }
  }
  guard trusted_output_target_id(generated, target) is Some(id) &&
    completion_preparation_schema(generated, target) is Some(schema) else {
    return Err(InvalidTarget)
  }
  // This bridge publishes only the completed final target, never intermediate
  // operations for which a backend's success evidence may provide no material.
  if generated.retained_ids.length() != 1 {
    return Err(NotRetained)
  }
  Ok({
    generated,
    target,
    schema,
    id,
    input_bindings,
    names: [],
    max_entries,
    bytes: max_name_bytes,
    phase: 0,
    column: 0,
    offset: 0,
    closed: false,
  })
}

///|
fn trusted_output_target_id(
  preparation : CompletionPreparation,
  target : @pipeline.Target,
) -> String? {
  let prepared = @lower.bound_preparation(
    completion_preparation_owner(preparation),
  )
  match target {
    Step(index) if index == completion_preparation_terminal_step(preparation) =>
      @lower.node_at(prepared, index).map(@lower.node_id)
    Input(index) if @lower.node_count(prepared) == 0 &&
      preparation.selected_step is None &&
      @lower.preparation_output_target(prepared) == Some(target) =>
      @lower.input_id(prepared, index)
    _ => None
  }
}

///|
/// The bounded completion charges the generated identifier twice and the
/// admitted schema names once. Use this inventory to reserve one output
/// without charging the full configured metadata ceiling.
pub fn trusted_output_metadata_demand(
  preparation : CompletionPreparation,
  target : @pipeline.Target,
) -> (Int32, Int32)? {
  guard trusted_output_target_id(preparation, target) is Some(id) &&
    completion_preparation_schema(preparation, target) is Some(schema) else {
    return None
  }
  let inputs = preparation.input_origins.length()
  let mut bytes = @schema.field_reference_name_bytes(schema).to_int64()
  let mut offset = 0
  while offset < id.length() {
    guard text_function_scalar(id, offset) is Some((_, next, width, _)) else {
      return None
    }
    bytes += 2L * width.to_int64()
    offset = next
  }
  guard bytes <= 2147483647L else { return None }
  Some((Int32::max(@schema.field_count(schema), inputs), bytes.to_int()))
}

///|
fn cancel_trusted_output_preparation(cursor : TrustedOutputPreparation) -> Unit {
  if !cursor.closed {
    cursor.closed = true
    cursor.names.clear()
  }
}

///|
/// A singleton generated selection already retains this exact node identity.
/// Its generated ID is ASCII, and the immutable schema retains the original
/// admitted UTF-8 name measurement. Reuse that evidence for the chain
/// kernel families which already construct canonical names during their charged work.
/// Dynamic input authority is still admitted by start and checked by the kernel.
/// A successful constant-time check joins the kernel's original transition;
/// it neither repeats name scanning nor discounts any reported work.
fn reuse_selected_trusted_output_metadata(
  cursor : TrustedOutputPreparation,
) -> Result[Bool, TrustedOutputIssue] {
  guard cursor.generated.selected_step is Some(step) else { return Ok(false) }
  let supported = match @lower.sequence_step(cursor.generated.sequence, step) {
    Some(@lower.AppendStep(_)) => true
    Some(@lower.RowStep(kernel)) =>
      @lower.kernel_is_filter(kernel) || @lower.kernel_is_projection(kernel)
    _ => false
  }
  if !supported {
    return Ok(false)
  }
  if cursor.closed || cursor.phase != 0 || cursor.offset != 0 {
    return Err(Unverified)
  }
  if cursor.generated.retained_ids.length() != 1 ||
    cursor.target != @pipeline.Step(step) ||
    completion_preparation_terminal_step(cursor.generated) != step {
    return Err(NotRetained)
  }
  if @schema.field_count(cursor.schema) > cursor.max_entries {
    return Err(Limit)
  }
  // Subtraction keeps the exact two-occurrence policy without Int overflow.
  let id_bytes = cursor.id.length()
  let name_bytes = @schema.field_reference_name_bytes(cursor.schema)
  if id_bytes > cursor.bytes ||
    id_bytes > cursor.bytes - id_bytes ||
    name_bytes > cursor.bytes - id_bytes - id_bytes {
    return Err(Limit)
  }
  cursor.bytes -= id_bytes + id_bytes + name_bytes
  // Policy admission is not a names transfer. Ordinary finish rejects phase 4.
  cursor.phase = 4
  Ok(true)
}

///|
/// Only the selected kernels call this after constructing the exact schema's
/// canonical names. Transfer that existing array; never allocate a second copy
/// or clear it from the execution's later cleanup.
fn[P] finish_selected_trusted_output_preparation(
  cursor : TrustedOutputPreparation,
  names : Array[String],
  verify : (P) -> AdmittedOutputRows?,
) -> Result[TrustedOutputPort[P], TrustedOutputIssue] {
  if cursor.closed ||
    cursor.phase != 4 ||
    names.length() != @schema.field_count(cursor.schema) {
    return Err(Unverified)
  }
  cursor.closed = true
  Ok({
    generated: cursor.generated,
    target: cursor.target,
    id: cursor.id,
    names,
    verify,
    input_bindings: cursor.input_bindings,
  })
}

///|
/// At most one Unicode scalar or one equality unit per transition. The same
/// byte/entry limits and exact identities apply to synchronous and resumed use.
fn advance_trusted_output_preparation(
  cursor : TrustedOutputPreparation,
) -> Result[Bool, TrustedOutputIssue] {
  if cursor.closed {
    return Err(Unverified)
  }
  if cursor.phase == 2 {
    let retained = cursor.generated.retained_ids[0]
    if cursor.id.length() != retained.length() {
      return Err(NotRetained)
    }
    if cursor.offset < cursor.id.length() {
      if cursor.id[cursor.offset] != retained[cursor.offset] {
        return Err(NotRetained)
      }
      cursor.offset += 1
      return Ok(false)
    }
    cursor.phase = 3
    cursor.offset = 0
    return Ok(false)
  }
  let name = match cursor.phase {
    0 => cursor.id
    1 => cursor.generated.retained_ids[0]
    3 => {
      if @schema.field_count(cursor.schema) > cursor.max_entries {
        return Err(Limit)
      }
      if cursor.column == @schema.field_count(cursor.schema) {
        return Ok(true)
      }
      guard @schema.field_reference_name_at(cursor.schema, cursor.column)
        is Some(name) else {
        return Err(InvalidTarget)
      }
      name
    }
    _ => return Err(Unverified)
  }
  if cursor.offset < name.length() {
    guard text_function_scalar(name, cursor.offset) is Some((_, next, width, _)) else {
      return Err(Limit)
    }
    if width > cursor.bytes {
      return Err(Limit)
    }
    cursor.bytes -= width
    cursor.offset = next
    return Ok(false)
  }
  cursor.offset = 0
  if cursor.phase < 2 {
    cursor.phase += 1
  } else {
    cursor.names.push(name)
    cursor.column += 1
  }
  Ok(false)
}

///|
fn[P] finish_trusted_output_preparation(
  cursor : TrustedOutputPreparation,
  verify : (P) -> AdmittedOutputRows?,
) -> Result[TrustedOutputPort[P], TrustedOutputIssue] {
  if cursor.closed ||
    cursor.phase != 3 ||
    cursor.column != @schema.field_count(cursor.schema) {
    return Err(Unverified)
  }
  cursor.closed = true
  Ok({
    generated: cursor.generated,
    target: cursor.target,
    id: cursor.id,
    names: cursor.names,
    input_bindings: cursor.input_bindings,
    verify,
  })
}

///|
/// Evidence selects the retained data through the installed verifier. Neither
/// caller-supplied rows nor a boolean can substitute for that relationship.
pub fn[P] complete_trusted_output(
  port : TrustedOutputPort[P],
  proof : P,
) -> Result[CompletedOutput, TrustedOutputIssue] {
  complete_checked_trusted_output(port, proof, readmitted=false)
}

///|
fn[P] complete_checked_trusted_output(
  port : TrustedOutputPort[P],
  proof : P,
  readmitted~ : Bool,
  reference_free~ : Bool = false,
) -> Result[CompletedOutput, TrustedOutputIssue] {
  guard (port.verify)(proof) is Some(rows) else { return Err(Unverified) }
  let owner = completion_preparation_owner(port.generated)
  if !physical_equal(rows.owner, owner) || rows.target != port.target {
    return Err(ForeignOutput)
  }
  let prepared = @lower.bound_preparation(owner)
  guard completion_preparation_schema(port.generated, port.target)
    is Some(schema) &&
    physical_equal(schema, rows.schema) else {
    return Err(ForeignOutput)
  }
  let table = if @schema.all_fields_required(rows.schema) {
    CompletedTable::AdmittedTable({
      owner,
      id: port.id,
      names: port.names,
      rows: rows.rows,
      projection_measure: rows.projection_measure,
    })
  } else {
    CompletedTable::PresenceTable({
      owner,
      id: port.id,
      names: port.names,
      rows: rows.presence_rows,
    })
  }
  let live = fn() {
    match (port.verify)(proof) {
      Some(current) => physical_equal(current, rows)
      None => false
    }
  }
  let completion : CompletedSequence = {
    result_identity: Ref(()),
    readmitted,
    serialization_output: port.generated.serialization_output,
    contracts: port.generated.contracts,
    sequence: port.generated.sequence,
    store: ImportedStore(
      @lower.preparation_input_count(prepared),
      port.target,
      table,
    ),
    _producer_inputs: [],
    input_bindings: port.input_bindings,
    live: Some(live),
  }
  Ok({
    completion,
    target: port.target,
    table: Some(table),
    representation: None,
    reference_free,
  })
}

///|
fn completion_is_live(completion : CompletedSequence) -> Bool {
  match completion.live {
    None => true
    Some(check) => check()
  }
}
