///|
priv struct NodeSourceCaptureRetirement {
  completion : @js_async.Promise[Unit]
  retry : () -> @js_async.Promise[Unit]
  report : (@node_journal.HostError) -> Unit
}

///|
pub struct ClientNodeSourceCaptureRetirements {
  priv pending : Map[String, NodeSourceCaptureRetirement]
  priv mut recovery_after : String?
  priv mut recovering : Bool
}

///|
#export_name("clientNewNodeSourceCaptureRetirements")
pub fn client_new_node_source_capture_retirements(
  enabled : Bool,
) -> ClientNodeSourceCaptureRetirements {
  {
    pending: {},
    recovery_after: if enabled {
      Some("")
    } else {
      None
    },
    recovering: false,
  }
}

///|
pub(all) struct ClientNodeSourceCaptureRecoveryPorts {
  read_page : (String) -> ClientNodeSourceCaptureRecoveryPage
  resolve_run : (String) -> String?
  retire_run : (String) -> @js_async.Promise[Unit]
  report_page : (@node_journal.HostError) -> Unit
  report_run : (String, @node_journal.HostError) -> Unit
  report_retirement : (String, @node_journal.HostError) -> Unit
  retain : (@js_async.Promise[Unit]) -> Unit
}

///|
#export_name("clientRecoverNodeSourceCapturePage")
pub fn ClientNodeSourceCaptureRetirements::client_recover_node_source_capture_page(
  self : Self,
  clock : ClientNodeCheckpointClock,
  ports : ClientNodeSourceCaptureRecoveryPorts,
) -> Unit {
  guard self.recovery_after is Some(after) &&
    !self.recovering &&
    !clock.is_stopped() else {
    return
  }
  self.recovering = true
  let flight = @js_async.Promise::from_async(() => {
    defer {
      self.recovering = false
    }
    let page = match @node_journal.attempt(() => (ports.read_page)(after)) {
      Ok(page) => page
      Err(cause) => {
        (ports.report_page)(cause)
        return
      }
    }
    for run_id in page.run_ids {
      guard !clock.is_stopped() else { return }
      match @node_journal.attempt(() => (ports.resolve_run)(run_id)) {
        Err(cause) => (ports.report_run)(run_id, cause)
        Ok(None) => ()
        Ok(Some(definition)) => {
          let unavailable = node_publication_coded_error(
            "PublicationStoreCleanupPending",
          )
          if @node_journal.await_action(
              () => (ports.retire_run)(definition),
              cause => cause,
              unavailable,
            )
            is Err(cause) {
            match
              @node_journal.attempt(() => {
                (ports.report_retirement)(definition, cause)
              }) {
              Ok(_) => ()
              Err(report_cause) => (ports.report_run)(run_id, report_cause)
            }
          }
        }
      }
    }
    self.recovery_after = page.next
  })
  (ports.retain)(flight)
}

///|
extern "js" fn observe_node_source_retirement(
  completion : @js_async.Promise[Unit],
  done : () -> Unit,
  refused : (@node_journal.HostError) -> Unit,
) -> @js_async.Promise[Unit] =
  #|(completion, done, refused) => completion.then(done, cause => {
  #|  refused(cause);
  #|  throw cause;
  #|})

///|
#export_name("clientRetireNodeSourceCapture")
pub fn ClientNodeSourceCaptureRetirements::client_retire_node_source_capture(
  self : Self,
  key : String,
  release : () -> @js_async.Promise[Unit],
  report : (@node_journal.HostError) -> Unit,
) -> @js_async.Promise[Unit] {
  if self.pending.get(key) is Some(active) {
    return active.completion
  }
  // A refusal without physical cleanup custody cannot be retried by close.
  let completion = observe_node_source_retirement(
    release(),
    () => self.pending.remove(key),
    cause => {
      if node_content_file_error_code(cause) !=
        Some("PublicationStoreCleanupPending") {
        self.pending.remove(key)
      }
    },
  )
  self.pending[key] = { completion, retry: release, report, }
  completion
}

///|
extern "js" fn join_node_source_retirements(
  operations : FixedArray[@js_async.Promise[Unit]],
) -> @js_async.Promise[Unit] = "(operations) => Promise.allSettled(operations)"

///|
async fn ClientNodeSourceCaptureRetirements::drain(
  self : Self,
) -> Result[Unit, @node_journal.HostError] {
  let completions = []
  for _, pending in self.pending {
    completions.push(pending.completion)
  }
  join_node_source_retirements(FixedArray::from_array(completions)).wait()
  let pending = self.pending.iter().to_array()
  for (key, retirement) in pending {
    match
      @node_journal.await_action(
        retirement.retry,
        cause => cause,
        node_publication_coded_error("PublicationStoreCleanupPending"),
      ) {
      Ok(_) => self.pending.remove(key)
      Err(cause) =>
        match @node_journal.attempt(() => (retirement.report)(cause)) {
          Ok(_) => ()
          Err(report_cause) => return Err(report_cause)
        }
    }
  }
  if self.pending.is_empty() {
    Ok(())
  } else {
    Err(node_publication_coded_error("PublicationStoreCleanupPending"))
  }
}
