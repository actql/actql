///|
/// Type-erased evidence for one exact managed producer use site. This keeps
/// Relation and non-Relation Carrier inputs in one authored order without
/// exposing either representation payload.
struct ManagedInputBinding {
  identity : Ref[Unit]
  receiver : @lower.BoundPrepared
  consumer_step : Int32?
  input_index : Int32
  kind : @carrier.Kind
  profile_cid : String
  available : () -> Bool
  backing : ManagedInputBacking
}

///|
/// The admitted producer of one physical input slot. A managed Relation
/// keeps its original occurrence even after its producer's public port closes.
pub(all) enum ManagedInputBacking {
  OrdinaryProducer(ProducerRead)
  SuppliedProducer(SuppliedRelationRead)
  ManagedRelationProducer(ManagedCompletionReference, CompletedOutputOccurrence)
  ManagedCarrierProducer(CarrierManagedCompletionReference)
}

///|
pub fn managed_input_binding_backing(
  value : ManagedInputBinding,
) -> ManagedInputBacking {
  value.backing
}

///|
/// Admit an exact ordinary Relation producer at a managed consumer boundary.
/// This preserves the original completion and receiving-port evidence; it does
/// not manufacture a managed producer occurrence or infer identity from rows.
pub fn ordinary_relation_input_binding(
  value : ProducerRead,
) -> ManagedInputBinding {
  {
    identity: Ref(()),
    receiver: producer_read_receiver(value),
    consumer_step: value.bound.consumer_step,
    input_index: producer_read_input_index(value),
    kind: @carrier.RelationKind,
    profile_cid: managed_execution_profile_cid(
      selected_managed_execution_profile(),
    ),
    available: fn() { producer_read_available(value) },
    backing: OrdinaryProducer(value),
  }
}

///|
pub fn[T] managed_relation_input_binding(
  value : ManagedProducerRead[T],
) -> ManagedInputBinding {
  {
    identity: value.identity,
    receiver: value.receiver,
    consumer_step: value.consumer_step,
    input_index: value.input_index,
    kind: @carrier.RelationKind,
    profile_cid: managed_execution_profile_cid(value.output.profile),
    available: fn() { managed_producer_read_available(value) },
    backing: ManagedRelationProducer(
      managed_completed_reference(value.output),
      managed_completed_output_relation_occurrence(value.output),
    ),
  }
}

///|
pub fn managed_carrier_input_binding(
  value : CarrierManagedProducerRead,
) -> ManagedInputBinding {
  {
    identity: value.identity,
    receiver: value.receiver,
    consumer_step: value.consumer_step,
    input_index: value.input_index,
    kind: carrier_managed_completed_output_kind(value.output),
    profile_cid: managed_execution_profile_cid(value.output.profile),
    available: fn() { carrier_managed_producer_read_available(value) },
    backing: ManagedCarrierProducer(
      carrier_managed_completed_reference(value.output),
    ),
  }
}

///|
pub fn supplied_relation_input_binding(
  value : SuppliedRelationRead,
) -> ManagedInputBinding {
  {
    identity: Ref(()),
    receiver: supplied_relation_read_receiver(value),
    consumer_step: None,
    input_index: supplied_relation_read_input_index(value),
    kind: @carrier.RelationKind,
    profile_cid: managed_execution_profile_cid(
      selected_managed_execution_profile(),
    ),
    available: fn() { supplied_relation_read_available(value) },
    backing: SuppliedProducer(value),
  }
}

///|
pub fn managed_input_binding_profile_cid(value : ManagedInputBinding) -> String {
  value.profile_cid
}

///|
pub fn managed_input_binding_available(value : ManagedInputBinding) -> Bool {
  (value.available)()
}

///|
pub fn managed_input_binding_matches_input(
  value : ManagedInputBinding,
  receiver : @lower.BoundPrepared,
  input_index : Int32,
) -> Bool {
  value.consumer_step is None &&
  physical_equal(value.receiver, receiver) &&
  value.input_index == input_index &&
  managed_input_binding_available(value)
}

///|
pub fn managed_input_binding_matches_operation_input(
  value : ManagedInputBinding,
  receiver : @lower.BoundPrepared,
  consumer_step : Int32,
  input_index : Int32,
) -> Bool {
  value.consumer_step == Some(consumer_step) &&
  physical_equal(value.receiver, receiver) &&
  value.input_index == input_index &&
  managed_input_binding_available(value)
}

///|
/// The receiving Task supplies the authored position for this slot.
pub fn managed_input_binding_matches_task_input(
  value : ManagedInputBinding,
  receiver : @lower.BoundPrepared,
  origin : TaskInputOrigin,
) -> Bool {
  match origin {
    DeclaredInput(input) =>
      managed_input_binding_matches_input(value, receiver, input)
    OperationOperand(step, input) =>
      managed_input_binding_matches_operation_input(
        value, receiver, step, input,
      )
  }
}

///|
/// Rebind a verified pipeline input to its exact operation-local position.
/// Existing internal-operation bindings are checked rather than relabeled.
pub fn managed_input_binding_for_operation(
  value : ManagedInputBinding,
  receiver : @lower.BoundPrepared,
  consumer_step : Int32,
  input_index : Int32,
) -> ManagedInputBinding? {
  if !managed_input_binding_available(value) ||
    !physical_equal(value.receiver, receiver) {
    return None
  }
  let prepared = @lower.bound_preparation(receiver)
  guard @lower.node_at(prepared, consumer_step) is Some(node) &&
    @lower.node_input_target(node, input_index) is Some(target) &&
    @lower.preparation_carrier_at(prepared, target) is Some(carrier) &&
    @carrier.kind(carrier) == value.kind else {
    return None
  }
  let exact = match target {
    @pipeline.Input(pipeline_input) =>
      value.consumer_step is None && value.input_index == pipeline_input
    @pipeline.Step(_) =>
      value.consumer_step == Some(consumer_step) &&
      value.input_index == input_index
  }
  if !exact {
    return None
  }
  Some({ ..value, consumer_step: Some(consumer_step), input_index, })
}

///|
pub fn managed_input_binding_same(
  left : ManagedInputBinding,
  right : ManagedInputBinding,
) -> Bool {
  physical_equal(left.identity, right.identity)
}

///|
pub fn managed_input_binding_matches_relation_reference(
  value : ManagedInputBinding,
  reference : ManagedCompletionReference,
) -> Bool {
  value.backing is ManagedRelationProducer(actual, _) &&
  managed_completed_reference_same(actual, reference) &&
  managed_input_binding_available(value)
}

///|
/// The observed row count of the original completed Relation at a checked
/// operation edge. The binding is evidence for this position and this owner
/// only. Currentness at dispatch and the original use contract still apply.
pub fn managed_input_binding_captured_rows(
  value : ManagedInputBinding,
  receiver : @lower.BoundPrepared,
  step : Int32,
  port : Int32,
) -> Int32? {
  guard value.kind is @carrier.RelationKind &&
    @lower.node_at(@lower.bound_preparation(receiver), step) is Some(node) &&
    @lower.node_input_target(node, port) is Some(target) else {
    return None
  }
  let matches = if value.consumer_step is None {
    target is @pipeline.Input(index) &&
    managed_input_binding_matches_input(value, receiver, index)
  } else {
    managed_input_binding_matches_operation_input(value, receiver, step, port)
  }
  guard matches else { return None }
  match value.backing {
    OrdinaryProducer(read) =>
      if producer_read_binding_matches_operation_input(
          read, receiver, step, port,
        ) {
        Some(producer_read_row_count(read))
      } else {
        None
      }
    SuppliedProducer(read) =>
      if target is @pipeline.Input(index) &&
        supplied_relation_read_input_index(read) == index {
        Some(supplied_relation_read_row_count(read))
      } else {
        None
      }
    ManagedRelationProducer(reference, _) => Some(reference.rows)
    ManagedCarrierProducer(_) => None
  }
}

///|
/// Immutable use-site identity. The underlying marker never leaves this
/// module and retains no callbacks, storage, or managed completion.
struct ManagedInputBindingIdentity(Ref[Unit])

///|
pub fn managed_input_binding_identity(
  value : ManagedInputBinding,
) -> ManagedInputBindingIdentity {
  ManagedInputBindingIdentity(value.identity)
}

///|
pub fn managed_input_binding_has_identity(
  value : ManagedInputBinding,
  identity : ManagedInputBindingIdentity,
) -> Bool {
  let ManagedInputBindingIdentity(original) = identity
  physical_equal(value.identity, original)
}

///|
/// Observe the ordinary binding admitted by this attempt without polling it.
pub fn managed_input_binding_has_original_reader(
  value : ManagedInputBinding,
  original : ProducerRead,
) -> Bool {
  value.backing is OrdinaryProducer(read) && physical_equal(read, original)
}

///|
/// Match only the exact ordinary receiving binding retained by the graph.
pub fn managed_input_binding_matches_ordinary_read(
  value : ManagedInputBinding,
  read : ProducerRead,
) -> Bool {
  value.backing is OrdinaryProducer(actual) &&
  producer_read_same_binding(actual, read) &&
  managed_input_binding_available(value)
}

///|
pub fn managed_input_binding_matches_supplied_read(
  value : ManagedInputBinding,
  read : SuppliedRelationRead,
) -> Bool {
  value.backing is SuppliedProducer(actual) &&
  supplied_relation_read_same_binding(actual, read) &&
  managed_input_binding_available(value)
}

///|
pub fn managed_input_binding_matches_carrier_reference(
  value : ManagedInputBinding,
  reference : CarrierManagedCompletionReference,
) -> Bool {
  value.backing is ManagedCarrierProducer(actual) &&
  carrier_managed_completed_reference_same(actual, reference) &&
  managed_input_binding_available(value)
}

///|
/// A capacity observation must come from the Carrier read that the same
/// prepared attempt uses at this operand, even if another view is live.
pub fn managed_input_binding_has_original_carrier_read(
  binding : ManagedInputBinding,
  read : CarrierManagedProducerRead,
) -> Bool {
  physical_equal(binding.identity, read.identity) &&
  managed_input_binding_available(binding) &&
  carrier_managed_producer_read_available(read)
}
