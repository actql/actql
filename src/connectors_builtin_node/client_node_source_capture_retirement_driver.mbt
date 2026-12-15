///|
#external
pub type NodeSourceCaptureFileOriginal

///|
extern "js" fn node_source_capture_file_absent(
  original : NodeSourceCaptureFileOriginal,
) -> Bool = "original => original === undefined"

///|
extern "js" fn node_source_capture_logical(
  original : NodeSourceCaptureFileOriginal,
) -> FixedArray[SourceCaptureLogicalHolding] = "original => original?.logical ?? []"

///|
extern "js" fn node_source_capture_held(
  original : NodeSourceCaptureFileOriginal,
) -> FixedArray[SourceCaptureHolding] = "original => original?.held ?? []"

///|
pub(all) struct NodeSourceCaptureRetirementFilePorts {
  key_id : () -> @js_async.Promise[String]
  read : (String, String, String, () -> Unit) -> @js_async.Promise[
    NodeSourceCaptureFileOriginal,
  ]
  discard : (NodeSourceCaptureFileOriginal, String, () -> Unit) -> @js_async.Promise[
    Unit,
  ]
  retire : (
    NodeSourceCaptureFileOriginal,
    (SourceCaptureHolding, Bool) -> @js_async.Promise[Unit],
    () -> Unit,
  ) -> @js_async.Promise[FixedArray[SourceCaptureLogicalHolding]]
  with_key : ((String, Bytes) -> Unit) -> @js_async.Promise[Unit]
  finish : (String, NodeSourceCaptureFileOriginal, () -> Unit) -> @js_async.Promise[
    Unit,
  ]
  private_store : String
}

///|
extern "js" fn node_source_capture_close_pending(
  cause : @node_journal.HostError,
) -> @node_journal.HostError =
  #|cause => Object.assign(new Error("PublicationStoreCleanupPending", {cause}), {
  #|  code: "PublicationStoreCleanupPending"
  #|})

///|
fn[T] node_source_capture_retirement_step(
  action : () -> Result[T, @node_journal.HostError],
) -> Result[T, @node_journal.HostError] {
  @node_journal.attempt(action).bind(result => result)
}

///|
async fn[T] await_node_source_capture_file(
  action : () -> @js_async.Promise[T],
) -> Result[T, @node_journal.HostError] {
  @node_journal.await_value(
    action,
    cause => cause,
    @node_journal.coded_error("SourceCaptureCustodyUnavailable"),
  )
}

///|
async fn finish_original_node_source_capture_retirement(
  selected : ClientNodeSourceCaptureRetirement,
  capacity_returned : Bool,
  original : NodeSourceCaptureFileOriginal,
  run_id : String,
  key_id : String,
  fund : (Int64) -> Bool,
  current : () -> Unit,
  ports : NodeSourceCaptureRetirementFilePorts,
) -> Result[Unit, @node_journal.HostError] {
  let unavailable = @node_journal.coded_error("SourceCaptureCustodyUnavailable")
  let selected = if capacity_returned {
    selected
  } else {
    if node_source_capture_file_absent(original) {
      return Err(unavailable)
    }
    let removed = await_node_source_capture_file(() => {
      (ports.retire)(
        original,
        (holding, deletion_recorded) => {
          (ports.with_key)((physical_key_id, key) => {
            if physical_key_id != key_id {
              @node_journal.abort_write(unavailable)
            }
            if client_check_node_source_capture_retirement_object(
                selected,
                holding,
                ports.private_store,
                key,
                deletion_recorded,
                fund,
              )
              is Err(cause) {
              @node_journal.abort_write(cause)
            }
          })
        },
        current,
      )
    })
    match
      removed.bind(removed => {
        node_source_capture_retirement_step(() => {
          client_finish_node_source_capture_retirement(selected, removed)
        })
      }) {
      Ok(returned) => returned
      Err(cause) => return Err(cause)
    }
  }
  await_node_source_capture_file(() => (ports.finish)(run_id, original, current)).bind(_ => {
      node_source_capture_retirement_step(() => {
        client_complete_node_source_capture_retirement(selected)
      })
    },
  )
}

///|
#export_name("clientRetireNodeSourceCaptureFiles")
pub fn client_retire_node_source_capture_files(
  journal : @node_journal.Journal,
  saved : @publication_host.ClientLocalSavedRunOriginal,
  fund : (Int64) -> Bool,
  current : () -> Bool,
  namespace_id : String,
  cold : Bool,
  stopped : (String, String) -> Bool,
  drained : @publication_host.ClientLocalExecutionOwnerOriginal?,
  ports : NodeSourceCaptureRetirementFilePorts,
) -> @js_async.Promise[Unit] {
  finish_node_lifecycle(() => {
    let unavailable = @node_journal.coded_error(
      "SourceCaptureCustodyUnavailable",
    )
    let selected = node_source_capture_retirement_step(() => {
      client_select_node_source_capture_cleanup(
        journal, saved, fund, current, stopped, drained,
      )
    })
    let (cleanup, run_id, definition_cid) = match selected {
      Ok(Some(value)) => value
      Ok(None) => return Ok(())
      Err(cause) => return Err(cause)
    }
    let require_current = () => {
      if !current() {
        @node_journal.abort_write(unavailable)
      }
    }
    let key_id = match await_node_source_capture_file(ports.key_id) {
      Ok(value) => value
      Err(cause) => return Err(cause)
    }
    let open = () => {
      (ports.read)(run_id, key_id, definition_cid, require_current)
    }
    let original = match await_node_source_capture_file(open) {
      Ok(value) => value
      Err(cause) => return Err(cause)
    }
    let (suffix, empty) = match
      node_source_capture_retirement_step(() => {
        client_inspect_node_source_capture_cleanup(
          cleanup,
          node_source_capture_logical(original),
          node_source_capture_held(original),
          fund,
        )
      }) {
      Ok(value) => value
      Err(cause) => return Err(cause)
    }
    if suffix is Some(suffix) {
      if node_source_capture_file_absent(original) {
        return Err(unavailable)
      }
      if await_node_source_capture_file(() => {
          (ports.discard)(original, suffix, require_current)
        })
        is Err(cause) {
        return Err(cause)
      }
    }
    if empty {
      return node_source_capture_retirement_step(() => {
        client_release_node_empty_source_capture(cleanup)
      })
    }
    let original = if suffix is Some(_) {
      match await_node_source_capture_file(open) {
        Ok(value) => value
        Err(cause) => return Err(cause)
      }
    } else {
      original
    }
    let (selected, capacity_returned) = match
      node_source_capture_retirement_step(() => {
        client_begin_node_source_capture_retirement(
          cleanup,
          namespace_id,
          cold,
          suffix is Some(_),
          node_source_capture_logical(original),
          node_source_capture_held(original),
          fund,
        )
      }) {
      Ok(Some(value)) => value
      Ok(None) => return Ok(())
      Err(cause) => return Err(cause)
    }
    finish_original_node_source_capture_retirement(
      selected, capacity_returned, original, run_id, key_id, fund, require_current,
      ports,
    ).map_err(node_source_capture_close_pending)
  })
}
