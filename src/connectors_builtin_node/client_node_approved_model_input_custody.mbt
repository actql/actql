///|
#external
pub type ClientNodeApprovedModelFixedHostInput

///|
#external
pub type ClientNodeApprovedModelMaterial

///|
extern "js" fn node_approved_model_fixed_host_input(
  body : Bytes,
  receipt : ClientNodeDirectModelInputReceipt,
  checkpoint : String,
  review : String,
  inventory : String,
) -> ClientNodeApprovedModelFixedHostInput = "(body, receipt, checkpointWire, reviewWire, inventoryWire) => ({body, receipt, checkpointWire, reviewWire, inventoryWire})"

///|
pub(all) struct ClientNodeRestoredApprovedModelInputs {
  fixed : ClientNodeDirectModelInputHandle
  scopes : () -> FixedArray[ClientNodeDirectModelInputHandle]
}

///|
pub(all) struct ClientNodeApprovedModelInputRecovery {
  restore : (ClientNodeModelResumeInputs) -> ClientNodeRestoredApprovedModelInputs
}

///|
pub(all) struct ClientNodeApprovedModelInputPorts {
  retain_active : (ClientNodeApprovedModelFixedHostInput) -> ClientNodeApprovedModelMaterial
  restore_active : (ClientNodeApprovedModelMaterial, FixedArray[Bool]) -> ClientNodeDirectModelInputHandle
  retain_scope : (
    String,
    ClientNodeDirectModelInputReceipt,
    Bytes,
    FixedArray[Bool],
  ) -> ClientNodeDirectModelInputHandle
  run : (ClientNodeApprovedModelMaterial, ClientNodeApprovedModelInputRecovery) -> @js_async.Promise[
    NodeRestoredInferValue,
  ]
  stop_renewal : () -> Unit
  release_active : (ClientNodeApprovedModelMaterial) -> Unit
  release_scope : (ClientNodeDirectModelInputHandle) -> Unit
}

///|
fn node_approved_model_host_receipt(
  receipt : @publication_host.ClientModelCapturedInputReceipt,
) -> ClientNodeDirectModelInputReceipt {
  node_direct_model_input_receipt(
    receipt.owner_id,
    receipt.cid,
    receipt.run_id,
    receipt.run_definition_cid,
  )
}

///|
fn restore_node_approved_model_inputs(
  ports : ClientNodeApprovedModelInputPorts,
  active : ClientNodeApprovedModelMaterial,
  held : Array[ClientNodeDirectModelInputHandle],
  inputs : ClientNodeModelResumeInputs,
) -> ClientNodeRestoredApprovedModelInputs {
  let fixed = (ports.restore_active)(active, inputs.active_send_mask)
  // Retain each original before processing the next. A failure to admit a
  // sibling cannot leave its already retained predecessors behind.
  for input in inputs.others {
    held.push(
      (ports.retain_scope)(
        input.scope_cid,
        node_approved_model_host_receipt(input.receipt),
        input.body,
        input.send_mask,
      ),
    )
  }
  {
    fixed,
    scopes: () => {
      FixedArray::makei(held.length() + 1, index => {
        if index == 0 {
          fixed
        } else {
          held[index - 1]
        }
      })
    },
  }
}

///|
fn run_node_approved_model_input_custody(
  input : ClientNodeApprovedModelFixedHostInput,
  ports : ClientNodeApprovedModelInputPorts,
) -> @js_async.Promise[NodeRestoredInferValue] {
  let retained = @node_journal.attempt(() => (ports.retain_active)(input))
  let active = match retained {
    Ok(active) => active
    Err(cause) =>
      return @js_async.Promise::from_async(() => reject_restored_input(cause))
  }
  let siblings = []
  let work = @node_journal.attempt(() => {
    (ports.run)(active, {
      restore: inputs => {
        restore_node_approved_model_inputs(ports, active, siblings, inputs)
      },
    })
  })
  @js_async.Promise::from_async(() => {
    let result = match work {
      Err(cause) => Err(cause)
      Ok(pending) =>
        @node_journal.await_value(
          () => pending,
          cause => cause,
          node_publication_coded_error("ClientModelRecoveryOriginalUnavailable"),
        )
    }
    let closed = @node_journal.attempt(() => {
      (ports.stop_renewal)()
      (ports.release_active)(active)
      for sibling in siblings {
        (ports.release_scope)(sibling)
      }
    })
    match closed.bind(_ => result) {
      Ok(value) => value
      Err(cause) => reject_restored_input(cause)
    }
  })
}

///|
#export_name("clientRunNodeApprovedModelInputCustody")
pub fn client_run_node_approved_model_input_custody(
  approved : ClientNodeApprovedModelInput,
  preparation : ClientNodeApprovedModelPreparation,
  ports : ClientNodeApprovedModelInputPorts,
) -> @js_async.Promise[NodeRestoredInferValue] {
  run_node_approved_model_input_custody(
    node_approved_model_fixed_host_input(
      approved.body,
      node_approved_model_host_receipt(approved.receipt),
      preparation.checkpoint_wire,
      preparation.review_wire,
      preparation.inventory_wire,
    ),
    ports,
  )
}
