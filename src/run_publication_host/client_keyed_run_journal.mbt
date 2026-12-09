///|
/// These are the existing Native Run Journal coordinates and immutable row.
/// Holding a plan cannot authorize the physical Source request.
pub struct ClientKeyedRunJournalWrite {
  priv request : ClientRequestIdentity
  priv definition : @publication.PublicationContract
  run : ClientJournalPhysicalKey
  mutation : ClientJournalPhysicalMutation
  usage : ClientJournalPhysicalKey
  other_usage : ClientJournalPhysicalKey
  activation : ClientJournalPhysicalExactRow?
  activation_cid : String
  wire : String
  batch_index : Int64
  batch_count : Int64
}

///|
pub fn prepare_client_keyed_run_journal_activation(
  original : ClientKeyedNativeActivation,
  compiled : ClientCompiledRun,
  max_bytes : Int32,
) -> Result[ClientKeyedRunJournalWrite, ClientKeyedRequestIssue] {
  let run = @publication.publication_contract_identity(original.definition)
  let scope = client_request_scope_cid(original.client_request)
  let slot = run +
    ":" +
    @publication.publication_contract_identity(original.slot)
  let batch = run +
    ":" +
    @publication.publication_contract_identity(original.batch)
  let wire = match
    prepare_client_keyed_declared_file_activation_record_original(
      original,
      original.client_request,
      compiled,
      original.definition,
      max_bytes,
      encoding=NativeJournal,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let target = {
    namespace_name: "client_lookup_activation_originals",
    key: slot,
  }
  Ok({
    request: original.client_request,
    definition: original.definition,
    run: { namespace_name: "client_runs", key: scope, },
    mutation: { target, expected_revision: None, body: @utf8.encode(wire), },
    usage: { namespace_name: target.namespace_name, key: batch, },
    other_usage: { namespace_name: "client_lookup_page_originals", key: batch, },
    activation: None,
    wire,
    activation_cid: @publication.publication_contract_identity(
      original.activation,
    ),
    batch_index: original.batch_index.to_int64(),
    batch_count: original.batch_count.to_int64(),
  })
}

///|
pub fn prepare_client_keyed_run_journal_page(
  original : ClientKeyedNativeCapturedPage,
  keyed_request : ClientKeyedRequest,
  activation : ClientKeyedRunJournalWrite,
  request : ClientRequestIdentity,
  compiled : ClientCompiledRun,
  definition : @publication.PublicationContract,
  max_bytes : Int32,
) -> Result[ClientKeyedRunJournalWrite, ClientKeyedRequestIssue] {
  let run = @publication.publication_contract_identity(definition)
  guard activation.activation is None &&
    original.activation_cid == activation.activation_cid &&
    original.batch_index.to_int64() == activation.batch_index &&
    run + ":" + original.call_slot_cid == activation.mutation.target.key &&
    run + ":" + original.batch_plan_cid == activation.usage.key &&
    keyed_request.assembly_accounting is Some(state) &&
    state.left.composed is Some(capture) else {
    return Err(Assembly("foreign_declared_file_page_record"))
  }
  let wire = match
    prepare_client_keyed_declared_file_page_record_original(
      original,
      keyed_request,
      request,
      compiled,
      definition,
      capture,
      max_bytes,
      encoding=NativeJournal,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  Ok({
    ..activation,
    wire,
    mutation: {
      target: {
        namespace_name: activation.other_usage.namespace_name,
        key: activation.mutation.target.key,
      },
      expected_revision: None,
      body: @utf8.encode(wire),
    },
    usage: activation.other_usage,
    other_usage: activation.usage,
    activation: Some({
      namespace_name: activation.mutation.target.namespace_name,
      row: {
        key: activation.mutation.target.key,
        body: activation.mutation.body,
        revision: 0L,
      },
    }),
  })
}

///|
/// Use the same accepted Run and installation originals before recording an
/// activation or adopting its page in that Run's current transaction.
pub fn client_keyed_run_journal_current(
  plan : ClientKeyedRunJournalWrite,
  run_body : Bytes,
) -> Bool {
  guard decode_client_run_journal_row_with_retained_identity(
      run_body,
      plan.request,
      plan.definition,
      require_retained_identity=true,
    )
    is Ok((run, _, _)) else {
    return false
  }
  run.dispatch_reserved &&
  run.physical_start_claimed &&
  run.effect_material_originals is Some(_) &&
  run.checkpoint is None &&
  !run.cancellation_requested()
}

///|
/// The activation counter must be settled by the page before another slot
/// can enter physical dispatch. Both exact reservations share the Write.
pub fn client_keyed_run_journal_usage(
  plan : ClientKeyedRunJournalWrite,
  previous : ClientJournalPhysicalCapacity,
  other_objects : Int64,
  max_bytes : Int64,
) -> ClientJournalPhysicalCapacity? {
  let extent = plan.mutation.body.length().to_int64()
  let other_index = if plan.activation is Some(_) {
    plan.batch_index + 1L
  } else {
    plan.batch_index
  }
  guard plan.batch_index >= 0L &&
    plan.batch_index < plan.batch_count &&
    previous.reserved_objects == plan.batch_index &&
    other_objects == other_index &&
    previous.reserved_bytes >= 0L &&
    extent <= max_bytes &&
    previous.reserved_bytes <= max_bytes - extent else {
    return None
  }
  Some({
    reserved_bytes: previous.reserved_bytes + extent,
    reserved_objects: plan.batch_index + 1L,
  })
}
