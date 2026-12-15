///|
#external
pub type NodeKeyedRecoveryInventory

///|
#external
pub type NodeKeyedRecoveryBinding

///|
#external
pub type NodeKeyedRecoveryFrame

///|
#external
pub type NodeKeyedRecoveryConfirmation

///|
pub(all) struct NodeKeyedContentRecoveryPorts {
  read_inventory : () -> NodeKeyedRecoveryInventory
  can_verify_source : () -> Bool
  read_binding : () -> NodeKeyedRecoveryBinding
  current_binding : () -> NodeKeyedRecoveryBinding
  encode_binding : (NodeKeyedRecoveryBinding) -> String
  assert_not_aborted : () -> Unit
  verify_source : () -> @js_async.Promise[Unit]
  receive : (
    NodeKeyedRecoveryBinding,
    () -> Bool,
    () -> NodeKeyedRecoveryFrame,
    () -> @js_async.Promise[Unit],
  ) -> NodeKeyedRecoveryFrame
  restore_inventory : (
    NodeKeyedRecoveryFrame,
    NodeKeyedRecoveryInventory,
    () -> @js_async.Promise[NodeKeyedRecoveryConfirmation],
  ) -> @js_async.Promise[Unit]
}

///|
priv suberror NodeKeyedRecoveryFailure {
  NodeKeyedRecoveryHostFailure(@node_journal.HostError)
}

///|
extern "js" fn NodeKeyedRecoveryInventory::is_available(self : Self) -> Bool = "inventory => inventory !== undefined"

///|
extern "js" fn NodeKeyedRecoveryInventory::same(
  self : Self,
  original : Self,
) -> Bool = "(inventory, original) => inventory === original"

///|
extern "js" fn NodeKeyedRecoveryBinding::is_available(self : Self) -> Bool = "binding => binding !== undefined"

///|
extern "js" fn no_node_keyed_recovery_frame() -> NodeKeyedRecoveryFrame = "() => undefined"

///|
extern "js" fn confirmed_node_keyed_recovery() -> NodeKeyedRecoveryConfirmation = "() => undefined"

///|
extern "js" fn node_keyed_recovery_authority_unavailable() -> @node_journal.HostError = "() => new Error('InstalledContentAuthorityUnavailable')"

///|
extern "js" fn reject_node_keyed_recovery_host(
  cause : @node_journal.HostError,
) -> NodeKeyedRecoveryFrame = "cause => Promise.reject(cause)"

///|
fn[T] restore_keyed_recovery_rejection(value : NodeKeyedRecoveryFrame) -> T = "%identity"

///|
fn[T] reject_node_keyed_recovery(cause : @node_journal.HostError) -> T {
  restore_keyed_recovery_rejection(reject_node_keyed_recovery_host(cause))
}

///|
fn keyed_recovery_unavailable() -> NodeKeyedRecoveryFailure {
  NodeKeyedRecoveryHostFailure(
    @node_journal.type_error("InstalledCapturedContentRecoveryUnavailable"),
  )
}

///|
fn[T] call_keyed_recovery_port(
  action : () -> T,
) -> T raise NodeKeyedRecoveryFailure {
  match @node_journal.attempt(action) {
    Ok(value) => value
    Err(cause) => raise NodeKeyedRecoveryHostFailure(cause)
  }
}

///|
async fn await_keyed_recovery_port(
  action : () -> @js_async.Promise[Unit],
) -> Unit raise NodeKeyedRecoveryFailure {
  let result = @node_journal.await_action(
    action,
    cause => NodeKeyedRecoveryHostFailure(cause),
    keyed_recovery_unavailable(),
  ) catch {
    _ => raise keyed_recovery_unavailable()
  }
  match result {
    Ok(_) => ()
    Err(cause) => raise cause
  }
}

///|
fn assert_keyed_recovery_binding(
  ports : NodeKeyedContentRecoveryPorts,
  original : NodeKeyedRecoveryBinding,
) -> Unit raise NodeKeyedRecoveryFailure {
  guard original.is_available() &&
    call_keyed_recovery_port(() => (ports.encode_binding)(original)) ==
    call_keyed_recovery_port(() => {
      (ports.encode_binding)((ports.current_binding)())
    }) else {
    raise NodeKeyedRecoveryHostFailure(
      @node_journal.type_error("InstalledCapturedContentBindingMismatch"),
    )
  }
}

///|
fn assert_keyed_recovery_current(
  ports : NodeKeyedContentRecoveryPorts,
  original : NodeKeyedRecoveryBinding,
  available : () -> Bool,
) -> Unit raise NodeKeyedRecoveryFailure {
  call_keyed_recovery_port(ports.assert_not_aborted)
  assert_keyed_recovery_binding(ports, original)
  guard available() else {
    raise NodeKeyedRecoveryHostFailure(
      node_keyed_recovery_authority_unavailable(),
    )
  }
}

///|
#export_name("clientRecoverNodeKeyedContent")
pub fn client_recover_node_keyed_content(
  ports : NodeKeyedContentRecoveryPorts,
) -> @js_async.Promise[NodeKeyedRecoveryFrame] {
  @js_async.Promise::from_async(() => {
    try {
      let inventory = call_keyed_recovery_port(ports.read_inventory)
      guard inventory.is_available() &&
        call_keyed_recovery_port(ports.can_verify_source) else {
        raise keyed_recovery_unavailable()
      }
      let binding = call_keyed_recovery_port(ports.read_binding)
      assert_keyed_recovery_binding(ports, binding)
      let available = () => {
        match @node_journal.attempt(ports.read_inventory) {
          Ok(current) => current.same(inventory)
          Err(_) => false
        }
      }
      let verify = () => {
        @js_async.Promise::from_async(() => {
          try {
            assert_keyed_recovery_current(ports, binding, available)
            await_keyed_recovery_port(ports.verify_source)
            assert_keyed_recovery_current(ports, binding, available)
            // A JS result type keeps the original rejection promise intact.
            // A MoonBit Unit return would discard that promise.
            confirmed_node_keyed_recovery()
          } catch {
            NodeKeyedRecoveryHostFailure(cause) =>
              reject_node_keyed_recovery(cause)
          }
        })
      }
      // A failed restore can be retried only on the retained receiving frame,
      // with the same saved inventory and Source verification.
      let held : Ref[NodeKeyedRecoveryFrame?] = Ref(None)
      let restore = frame => (ports.restore_inventory)(frame, inventory, verify)
      let retry = () => {
        match held.val {
          Some(frame) => restore(frame)
          None =>
            reject_node_keyed_recovery(
              @node_journal.type_error(
                "InstalledCapturedContentRecoveryUnavailable",
              ),
            )
        }
      }
      let frame = call_keyed_recovery_port(() => {
        (ports.receive)(
          binding,
          available,
          () => held.val.unwrap_or_else(no_node_keyed_recovery_frame),
          retry,
        )
      })
      held.val = Some(frame)
      await_keyed_recovery_port(() => restore(frame))
      frame
    } catch {
      NodeKeyedRecoveryHostFailure(cause) => reject_node_keyed_recovery(cause)
    }
  })
}
