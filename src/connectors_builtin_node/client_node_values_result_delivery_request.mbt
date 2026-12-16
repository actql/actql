///|
extern "js" fn snapshot_node_values_result_read_request(
  input : ExplorerHostValue,
) -> ExplorerHostValue = "input => Object.freeze({...input, indexKey: Object.freeze({...input.indexKey})})"

///|
extern "js" fn node_values_result_request_live(
  signal : ExplorerHostValue,
) -> Unit = "signal => { signal?.throwIfAborted(); }"

///|
priv struct ActiveNodePublishedDelivery {
  definition : String
  mut completed : Bool
  mut pending_cleanup : @node_journal.HostError?
}

///|
struct NodePublishedDeliveryOwners {
  active : Array[ActiveNodePublishedDelivery]
}

///|
#export_name("clientNodePublishedDeliveryOwners")
pub fn client_node_published_delivery_owners() -> NodePublishedDeliveryOwners {
  { active: [], }
}

///|
extern "js" fn node_values_result_run_definition(
  request : ExplorerHostValue,
) -> String =
  #|request => typeof request.indexKey?.runDefinitionCid === "string" ? request.indexKey.runDefinitionCid : ""

///|
extern "js" fn node_values_result_close_acknowledged(
  cause : @node_journal.HostError,
) -> Bool =
  #|cause => {
  #|  const owner = Object.getOwnPropertyDescriptor(cause, 'cleanupHandle')?.value;
  #|  const observe = owner && Object.getOwnPropertyDescriptor(owner, 'status')?.value;
  #|  return typeof observe === 'function' && Reflect.apply(observe, owner, [])?.pending === false;
  #|}

///|
fn NodePublishedDeliveryOwners::begin(
  self : Self,
  request : ExplorerHostValue,
) -> ActiveNodePublishedDelivery {
  let definition = node_values_result_run_definition(request)
  let owner = { definition, completed: false, pending_cleanup: None, }
  self.active.push(owner)
  owner
}

///|
fn NodePublishedDeliveryOwners::returned(
  self : Self,
  loan : ActiveNodePublishedDelivery,
) -> Unit {
  loan.completed = true
  self.active.retain(owner => !owner.completed)
}

///|
/// Observe the original request, including START before the file is opened
/// and a close whose original physical reader has not acknowledged return.
#export_name("clientNodePublishedDeliveryIdle")
pub fn NodePublishedDeliveryOwners::client_node_published_delivery_idle(
  self : NodePublishedDeliveryOwners,
  definition : String,
) -> Bool {
  self.active.retain(owner => {
    if owner.pending_cleanup is Some(cause) {
      !(@node_journal.attempt(() => node_values_result_close_acknowledged(cause))
      is Ok(true))
    } else {
      !owner.completed
    }
  })
  !self.active.any(owner => {
    owner.definition == definition || owner.definition.is_empty()
  })
}

///|
#export_name("clientNodeRunValuesResultDelivery")
pub fn client_node_run_values_result_delivery(
  input : ExplorerHostValue,
  signal : ExplorerHostValue,
  owners : NodePublishedDeliveryOwners,
  authorize : (ExplorerHostValue) -> @js_async.Promise[ExplorerHostValue],
  begin : (ExplorerHostValue) -> Unit,
  initial_window : Int32,
  deliver : (
    ExplorerHostValue,
    () -> Int32,
    ((Int32) -> Int32) -> Int32,
    (() -> Int32) -> Bool,
  ) -> @js_async.Promise[ExplorerHostValue],
  close : (ExplorerHostValue, @node_journal.HostError) -> Unit,
) -> @js_async.Promise[ExplorerHostValue] {
  let pending = @js_async.Promise::from_async(() => {
    let request = match
      @node_journal.attempt(() => {
        snapshot_node_values_result_read_request(input)
      }) {
      Ok(value) => value
      Err(cause) => return Err(cause)
    }
    let original_owner = Ref(None)
    let ports : @publication_host.ClientResultReadPorts[
      ExplorerHostValue,
      @node_journal.HostError,
    ] = {
      live: () => {
        @node_journal.attempt(() => node_values_result_request_live(signal))
      },
      authorize: () => {
        explorer_await(() => authorize(request), "ResultAccessDenied").map(
          explorer_result_authorized,
        )
      },
      begin: () => {
        @node_journal.attempt(() => {
          begin(request)
          original_owner.val = Some(owners.begin(request))
        })
      },
      read: () => {
        let window = Ref(initial_window)
        let resize = prepare => {
          window.val = prepare(window.val)
          window.val
        }
        let funded = request_frame => request_frame() == window.val
        explorer_await(
          () => deliver(request, () => window.val, resize, funded),
          "ResultDeliveryFailed",
        )
      },
      close: failure => {
        let closed = @node_journal.attempt(() => {
          close(request, failure.unwrap_or_else(explorer_read_absent_error))
        })
        if original_owner.val is Some(original) {
          match closed {
            Ok(_) => owners.returned(original)
            Err(cause) => original.pending_cleanup = Some(cause)
          }
        }
        closed
      },
      denied: () => @node_journal.coded_error("ResultAccessDenied"),
    }
    @publication_host.client_read_result(ports)
  })
  complete_node_result_read(pending, result => {
    match result {
      Ok(value) => value
      Err(cause) => refuse_node_result_read(cause)
    }
  })
}

///|
extern "js" fn node_values_delivery_chunk_refused(
  response : ExplorerHostValue,
) -> Bool = "response => response !== undefined"

///|
extern "js" fn node_values_delivery_chunk_failure(
  response : ExplorerHostValue,
) -> @node_journal.HostError = "response => response.cause"

///|
extern "js" fn offer_node_values_delivery_chunk(
  offer : (Bytes) -> @js_async.Promise[ExplorerHostValue],
  bytes : Bytes,
  received : (ExplorerHostValue) -> Unit,
) -> @js_async.Promise[Unit] = "async (offer, bytes, received) => received(await offer(bytes))"

///|
#export_name("clientNodeValuesResultDeliveryChunk")
pub fn client_node_values_result_delivery_chunk(
  offer : (Bytes) -> @js_async.Promise[ExplorerHostValue],
) -> (Bytes) -> @js_async.Promise[Unit] {
  bytes => {
    offer_node_values_delivery_chunk(offer, bytes, response => {
      if node_values_delivery_chunk_refused(response) {
        @node_journal.abort_write(node_values_delivery_chunk_failure(response))
      }
    })
  }
}

///|
extern "js" fn node_values_delivery_reader_close(
  reader : ExplorerHostValue,
) -> @js_async.Promise[Bool] = "reader => reader.close()"

///|
extern "js" fn node_values_delivery_reader_status(
  reader : ExplorerHostValue,
) -> ExplorerHostValue = "reader => reader.status()"

///|
extern "js" fn node_values_delivery_reader_pending(
  reader : ExplorerHostValue,
  cause : @node_journal.HostError,
  retry : () -> @js_async.Promise[ExplorerHostValue],
) -> @node_journal.HostError =
  #|(reader, cause, retry) => Object.assign(new Error("PublicationStoreCleanupPending", {cause}), {
  #|  code: "PublicationStoreCleanupPending",
  #|  cleanupPending: true,
  #|  cleanupHandle: Object.freeze({status: reader.status, retry})
  #|})

///|
fn retry_node_values_delivery_reader(
  reader : ExplorerHostValue,
) -> @js_async.Promise[ExplorerHostValue] {
  let pending = @js_async.Promise::from_async(() => {
    match
      explorer_await(
        () => node_values_delivery_reader_close(reader),
        "PublicationStoreCleanupPending",
      ) {
      Ok(_) =>
        @node_journal.attempt(() => node_values_delivery_reader_status(reader))
      Err(cause) => Err(cause)
    }
  })
  complete_node_result_read(pending, result => {
    match result {
      Ok(status) => status
      Err(cause) => refuse_node_result_read(cause)
    }
  })
}

///|
#export_name("clientNodeCloseValuesResultDeliveryReader")
pub fn client_node_close_values_result_delivery_reader(
  reader : ExplorerHostValue,
) -> @js_async.Promise[Unit] {
  finish_node_lifecycle(() => {
    let reply = explorer_await(
      () => node_values_delivery_reader_close(reader),
      "PublicationStoreCleanupPending",
    )
    guard reply is Ok(true) else {
      let cause = match reply {
        Err(cause) => cause
        Ok(_) => explorer_read_absent_error()
      }
      return Err(
        node_values_delivery_reader_pending(reader, cause, () => {
          retry_node_values_delivery_reader(reader)
        }),
      )
    }
    Ok(())
  })
}

///|
extern "js" fn node_values_delivery_cleanup_status(
  pending : Bool,
) -> ExplorerHostValue = "pending => Object.freeze({pending})"

///|
extern "js" fn node_values_delivery_cleanup_error(
  failure : ExplorerHostValue,
  status : () -> ExplorerHostValue,
  retry : () -> @js_async.Promise[ExplorerHostValue],
) -> ExplorerHostValue = "(failure, status, retry) => Object.assign(failure, {cleanupPending: true, cleanupHandle: Object.freeze({status, retry})})"

///|
#export_name("clientKeepNodeValuesResultDeliveryCleanup")
pub fn client_keep_node_values_result_delivery_cleanup(
  failure : ExplorerHostValue,
  retry : (() -> @js_async.Promise[Bool])?,
) -> ExplorerHostValue {
  guard retry is Some(retry) else { return failure }
  let pending = Ref(true)
  let status = () => node_values_delivery_cleanup_status(pending.val)
  node_values_delivery_cleanup_error(failure, status, () => {
    let operation = @js_async.Promise::from_async(() => {
      if pending.val {
        match explorer_await(retry, "ResultDeliveryFailed") {
          Ok(retired) => pending.val = !retired
          Err(cause) => return Err(cause)
        }
      }
      Ok(status())
    })
    complete_node_result_read(operation, result => {
      match result {
        Ok(observation) => observation
        Err(cause) => refuse_node_result_read(cause)
      }
    })
  })
}

///|
#export_name("clientNodeDescribeInstalledValuesResult")
pub fn client_node_describe_installed_values_result(
  input : ExplorerHostValue,
  signal : ExplorerHostValue,
  authorize : (ExplorerHostValue) -> @js_async.Promise[ExplorerHostValue],
  begin : (ExplorerHostValue) -> Unit,
  read : (ExplorerHostValue) -> String,
  close : (ExplorerHostValue, @node_journal.HostError) -> Unit,
) -> @js_async.Promise[ExplorerHostValue] {
  let pending = @js_async.Promise::from_async(() => {
    let request = match
      @node_journal.attempt(() => {
        snapshot_node_values_result_read_request(input)
      }) {
      Ok(value) => value
      Err(cause) => return Err(cause)
    }
    let live = () => node_values_result_request_live(signal)
    let ports : @publication_host.ClientResultReadPorts[
      ExplorerHostValue,
      @node_journal.HostError,
    ] = {
      live: () => @node_journal.attempt(live),
      authorize: () => {
        explorer_await(() => authorize(request), "ResultAccessDenied").map(
          explorer_result_authorized,
        )
      },
      begin: () => @node_journal.attempt(() => begin(request)),
      read: () => {
        @node_journal.attempt(() => {
          let wire = read(request)
          live()
          decode_node_result_read(wire)
        })
      },
      close: failure => {
        @node_journal.attempt(() => {
          close(request, failure.unwrap_or_else(explorer_read_absent_error))
        })
      },
      denied: () => @node_journal.coded_error("ResultAccessDenied"),
    }
    @publication_host.client_read_result(ports)
  })
  complete_node_result_read(pending, result => {
    match result {
      Ok(value) => value
      Err(cause) => refuse_node_result_read(cause)
    }
  })
}
