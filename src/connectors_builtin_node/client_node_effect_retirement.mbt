///|
type NodeEffectRetirementRead = (String) -> ClientNodeEffectSourceRetirementPage

///|
type NodeEffectRetirementApply = (
  FixedArray[String],
  @publication_host.ClientLocalExecutionOwnerOriginal?,
) -> @js_async.Promise[Unit]

///|
type NodeEffectRetirementSchedule = (Int32, () -> Unit) -> () -> Unit

///|
pub(all) struct ClientNodeEffectRetirementPorts {
  current : () -> Unit
  retire_source : NodeEffectRetirementApply
  retire_capture : NodeEffectRetirementApply
  timer : NodeEffectRetirementSchedule
}

///|
pub struct ClientNodeEffectRetirement {
  priv enabled : Bool
  priv read_source : NodeEffectRetirementRead
  priv read_capture : NodeEffectRetirementRead
  priv report : (@node_journal.HostError) -> Unit
  priv mut source_after : String?
  priv mut capture_after : String?
  priv mut first_source : ClientNodeEffectSourceRetirementPage?
  priv mut probe_failed : Bool
  priv mut stopped : Bool
  priv mut timer : (() -> Unit)?
  priv mut flight : @js_async.Promise[Unit]?
}

///|
#export_name("clientNewNodeEffectRetirement")
pub fn client_new_node_effect_retirement(
  enabled : Bool,
  read_source : NodeEffectRetirementRead,
  read_capture : NodeEffectRetirementRead,
  report : (@node_journal.HostError) -> Unit,
) -> ClientNodeEffectRetirement {
  {
    enabled,
    read_source,
    read_capture,
    report,
    source_after: Some(""),
    capture_after: Some(""),
    first_source: None,
    probe_failed: false,
    stopped: false,
    timer: None,
    flight: None,
  }
}

///|
fn ClientNodeEffectRetirement::report_failure(
  self : Self,
  cause : @node_journal.HostError,
) -> Unit {
  ignore(@node_journal.attempt(() => (self.report)(cause)))
}

///|
/// A failed probe is eligible for an active sweep even when it could not
/// establish that work exists. Cold Hosts with two empty pages stay lazy.
#export_name("clientProbeNodeEffectRetirement")
pub fn ClientNodeEffectRetirement::client_probe_node_effect_retirement(
  self : ClientNodeEffectRetirement,
) -> Bool {
  guard self.enabled else { return false }
  match @node_journal.attempt(() => (self.read_source)("")) {
    Err(cause) => {
      self.report_failure(cause)
      self.probe_failed = true
      true
    }
    Ok(source) => {
      self.first_source = Some(source)
      match @node_journal.attempt(() => (self.read_capture)("")) {
        Err(cause) => {
          self.report_failure(cause)
          self.probe_failed = true
          true
        }
        Ok(capture) =>
          !source.holdings.is_empty() ||
          source.next is Some(_) ||
          !capture.holdings.is_empty() ||
          capture.next is Some(_)
      }
    }
  }
}

///|
async fn ClientNodeEffectRetirement::retire_page(
  self : Self,
  read : NodeEffectRetirementRead,
  apply : NodeEffectRetirementApply,
  current : () -> Unit,
  after : String,
  owner : @publication_host.ClientLocalExecutionOwnerOriginal?,
  first? : ClientNodeEffectSourceRetirementPage,
) -> Result[String?, Unit] {
  let page = @node_journal.attempt(() => {
    current()
    match first {
      Some(page) => page
      None => read(after)
    }
  })
  match page {
    Err(cause) => {
      self.report_failure(cause)
      Err(())
    }
    Ok(page) => {
      guard !page.holdings.is_empty() else { return Ok(page.next) }
      match
        @node_journal.await_action(
          () => apply(page.holdings, owner),
          cause => cause,
          node_publication_coded_error("EffectCaptureCleanupPending"),
        ) {
        Ok(_) => Ok(page.next)
        Err(cause) => {
          self.report_failure(cause)
          Err(())
        }
      }
    }
  }
}

///|
async fn ClientNodeEffectRetirement::advance(
  self : Self,
  ports : ClientNodeEffectRetirementPorts,
) -> Bool {
  match (self.source_after, self.capture_after) {
    (Some(after), _) => {
      let first = self.first_source
      self.first_source = None
      match
        self.retire_page(
          self.read_source,
          ports.retire_source,
          ports.current,
          after,
          None,
          first?,
        ) {
        Ok(next) => {
          self.source_after = next
          false
        }
        Err(_) => true
      }
    }
    (None, Some(after)) =>
      match
        self.retire_page(
          self.read_capture,
          ports.retire_capture,
          ports.current,
          after,
          None,
        ) {
        Ok(next) => {
          self.capture_after = next
          false
        }
        Err(_) => true
      }
    (None, None) => false
  }
}

///|
fn ClientNodeEffectRetirement::start_page(
  self : Self,
  ports : ClientNodeEffectRetirementPorts,
) -> @js_async.Promise[Unit] {
  let flight = @js_async.Promise::from_async(() => {
    let failed = self.advance(ports)
    self.flight = None
    self.schedule(ports, failed)
  })
  self.flight = Some(flight)
  flight
}

///|
fn ClientNodeEffectRetirement::schedule(
  self : Self,
  ports : ClientNodeEffectRetirementPorts,
  failed : Bool,
) -> Unit {
  let delay = client_node_effect_retirement_delay_ms(
    self.stopped,
    self.source_after is Some(_),
    self.capture_after is Some(_),
    failed,
  )
  if delay > 0 {
    self.timer = Some(
      (ports.timer)(delay, () => {
        self.timer = None
        ignore(self.start_page(ports))
      }),
    )
  }
}

///|
#export_name("clientStartNodeEffectRetirement")
pub fn ClientNodeEffectRetirement::client_start_node_effect_retirement(
  self : ClientNodeEffectRetirement,
  ports : ClientNodeEffectRetirementPorts,
) -> @js_async.Promise[Unit]? {
  guard self.enabled else { return None }
  if self.probe_failed {
    self.schedule(ports, true)
    None
  } else {
    Some(self.start_page(ports))
  }
}

///|
#export_name("clientStopNodeEffectRetirement")
pub fn ClientNodeEffectRetirement::client_stop_node_effect_retirement(
  self : ClientNodeEffectRetirement,
) -> Unit {
  self.stopped = true
  if self.timer is Some(cancel) {
    self.timer = None
    cancel()
  }
}

///|
async fn ClientNodeEffectRetirement::drain_pages(
  self : Self,
  read : NodeEffectRetirementRead,
  apply : NodeEffectRetirementApply,
  current : () -> Unit,
  after : String?,
  owner : @publication_host.ClientLocalExecutionOwnerOriginal,
) -> Bool {
  match self.retire_page(read, apply, current, "", Some(owner)) {
    Err(_) => false
    Ok(first_next) => {
      let follow = match after {
        Some(cursor) if cursor != "" => Some(cursor)
        _ => first_next
      }
      match follow {
        Some(cursor) =>
          self.retire_page(read, apply, current, cursor, Some(owner)) is Ok(_)
        None => true
      }
    }
  }
}

///|
#export_name("clientDrainNodeEffectRetirement")
pub fn ClientNodeEffectRetirement::client_drain_node_effect_retirement(
  self : ClientNodeEffectRetirement,
  ports : ClientNodeEffectRetirementPorts,
  stopped_owner : () -> @publication_host.ClientLocalExecutionOwnerOriginal,
) -> @js_async.Promise[Unit] {
  @js_async.Promise::from_async(() => {
    guard self.enabled else { return }
    if self.flight is Some(flight) {
      flight.wait()
    }
    let owner = match @node_journal.attempt(stopped_owner) {
      Ok(owner) => owner
      Err(cause) => {
        self.report_failure(cause)
        return
      }
    }
    if self.drain_pages(
        self.read_source,
        ports.retire_source,
        ports.current,
        self.source_after,
        owner,
      ) {
      ignore(
        self.drain_pages(
          self.read_capture,
          ports.retire_capture,
          ports.current,
          self.capture_after,
          owner,
        ),
      )
    }
  })
}
