///|
/// A Work may supply the original report reader instead of asking the
/// gateway to decode a standard output. Its envelope identifies that exact
/// obligation, including the particular challenge for a current read.
pub(all) enum GatewayOffer {
  DispatchOffer(String, String?)
  QueryOffer
  CancelOffer
  ReleaseOffer
  OutputPlanOffer(String, String, Double, Double, Int64)
  OutputOffer(String, String, String, Bool)
  OriginalPlan(String)
  OriginalTransfer(String)
  OriginalCurrent(String, String)
  AdmissionOffer(String, String)
}

///|
/// Ports are opaque physical objects. Identity, not a reconstruction of a
/// closure or the dispatch CID alone, binds a repeated offer to its owner.
pub(all) struct GatewayPorts[T] {
  peer : T
  work : T
  receive : T
  direct : T
  read : T
  admit : T
}

///|
priv struct GatewayPending[T] {
  request : DispatchRequest?
  offer : GatewayOffer
  ports : GatewayPorts[T]
  envelope : String
  mut offered : Bool
  mut observation_only : Bool
  mut accepted : Bool
}

///|
priv struct GatewayLoan[T] {
  peer : T
  read : T
}

///|
pub struct GatewayQueue[T] {
  priv coordinator : T
  priv limit : Double
  priv absent : T
  priv pending : Map[(String, String, String), GatewayPending[T]]
  priv materials : Map[String, String]
  priv current : Map[String, GatewayLoan[T]]
  priv mut closed : Bool
}

///|
pub fn[T] GatewayQueue::new(
  limit : Double,
  absent : T,
  coordinator : T,
) -> GatewayQueue[T] {
  {
    limit,
    absent,
    coordinator,
    pending: Map([]),
    materials: Map([]),
    current: Map([]),
    closed: false,
  }
}

///|
fn GatewayOffer::key(
  self : GatewayOffer,
  identity : String,
) -> (String, String, String) {
  match self {
    DispatchOffer(_, _) => ("dispatch", identity, "")
    QueryOffer => ("query", identity, "")
    CancelOffer => ("cancel", identity, "")
    ReleaseOffer => ("release", identity, "")
    OutputPlanOffer(_, _, _, _, _) => ("plan", identity, "")
    OutputOffer(_, _, _, _) => ("output", identity, "")
    OriginalPlan(wire) => ("plan", identity, wire)
    OriginalTransfer(wire) => ("transfer", identity, wire)
    OriginalCurrent(wire, _) => ("current", identity, wire)
    AdmissionOffer(cid, _) => ("admission", cid, "")
  }
}

///|
fn[T] GatewayPending::operation(self : GatewayPending[T]) -> GatewayOperation? {
  match self.offer {
    DispatchOffer(_, _) => Some(SendDispatch(self.accepted))
    QueryOffer => Some(QueryDispatch)
    ReleaseOffer => Some(ReleaseDispatch)
    CancelOffer => Some(CancelDispatch)
    _ => None
  }
}

///|
fn[T] GatewayQueue::owned(
  self : GatewayQueue[T],
  entry : GatewayPending[T],
) -> Bool {
  !physical_equal(entry.ports.receive, self.absent)
}

///|
fn[T] GatewayPending::reoffer(
  self : GatewayPending[T],
  offer : GatewayOffer,
  ports : GatewayPorts[T],
) -> String {
  let prior = self.ports
  if !physical_equal(prior.read, ports.read) ||
    !physical_equal(prior.direct, ports.direct) ||
    !physical_equal(prior.receive, ports.receive) ||
    !physical_equal(prior.admit, ports.admit) {
    return match offer {
      OriginalPlan(_) | OriginalTransfer(_) | OriginalCurrent(_, _) =>
        "OutboundRetainedInputBindingCollision"
      _ => "OutboundObservationReceiverCollision"
    }
  }
  match (self.offer, offer) {
    (DispatchOffer(original, _), DispatchOffer(input, _)) if original != input =>
      return "OutboundDispatchBindingCollision"
    (OutputOffer(a, b, c, _), OutputOffer(wire, payload, transfer, observe)) => {
      if a != wire || b != payload || c != transfer {
        return "OutboundOutputBindingCollision"
      }
      if observe {
        self.observation_only = true
      }
    }
    (
      OutputPlanOffer(a, b, c, d, e),
      OutputPlanOffer(wire, subject, chunks, manifest, referenced),
    ) =>
      if a != wire ||
        b != subject ||
        c != chunks ||
        d != manifest ||
        e != referenced {
        return "OutboundOutputPlanBindingCollision"
      }
    _ => ()
  }
  ""
}

///|
/// An abort detaches a physical Promise. A cleanup or a Transfer survives the
/// last waiter, and the eventual return can only remove that same generation.
pub fn[T] GatewayQueue::detach(
  self : GatewayQueue[T],
  work : T,
  last_waiter : Bool,
) -> Unit {
  for key, entry in self.pending {
    if !physical_equal(entry.ports.work, work) {
      continue
    }
    if last_waiter {
      match entry.offer {
        DispatchOffer(_, _) | OriginalCurrent(_, _) | OriginalPlan(_) => ()
        QueryOffer | OutputOffer(_, _, _, _) | OutputPlanOffer(_, _, _, _, _) if self.owned(
            entry,
          ) => ()
        _ => return
      }
    }
    self.pending.remove(key)
    return
  }
}

///|
pub fn[T] GatewayQueue::withdraw(
  self : GatewayQueue[T],
  identity : String,
  reject : (T) -> Unit,
) -> Bool {
  self.materials.remove(identity)
  self.current.remove(identity)
  let withdrawn = []
  for key, entry in self.pending {
    if key.1 == identity && entry.request is Some(_) {
      withdrawn.push((key, entry.ports.work))
    }
  }
  for pair in withdrawn {
    self.pending.remove(pair.0)
    reject(pair.1)
  }
  !withdrawn.is_empty()
}

///|
pub fn[T] GatewayQueue::add(
  self : GatewayQueue[T],
  request : DispatchRequest?,
  offer : GatewayOffer,
  ports : GatewayPorts[T],
  encode : () -> String,
  accept : (T) -> Unit,
  cancel : (T) -> Unit,
) -> String {
  let identity = match (request, offer) {
    (None, AdmissionOffer(cid, _)) => cid
    (Some(_), AdmissionOffer(_, _)) | (None, _) =>
      return "InvalidOutboundDispatch"
    (Some(original), _) => original.dispatch_request_cid
  }
  let key = offer.key(identity)
  let previous = self.pending.get(key)
  if offer is DispatchOffer(_, Some(supplied)) &&
    (
      (previous is Some(entry) && entry.envelope != supplied) ||
      (self.materials.get(identity) is Some(saved) && saved != supplied)
    ) {
    return "OutboundDispatchMaterialsCollision"
  }
  if previous is Some(existing) {
    if offer is AdmissionOffer(_, _) {
      return "DuplicateSiteAdmission"
    }
    let refusal = existing.reoffer(offer, ports)
    if refusal != "" {
      return refusal
    }
    accept(existing.ports.work)
    return ""
  }
  if self.closed {
    return "OutboundSiteGatewayClosed"
  }
  let lend = !physical_equal(ports.read, self.absent) &&
    !self.current.contains(identity)
  if self.pending.length().to_double() >= self.limit ||
    (lend && self.current.length().to_double() >= self.limit) {
    return "OutboundSiteGatewayCapacityExceeded"
  }
  let envelope = match offer {
    DispatchOffer(_, Some(wire))
    | OriginalPlan(wire)
    | OriginalTransfer(wire)
    | OriginalCurrent(wire, _)
    | AdmissionOffer(_, wire) => wire
    DispatchOffer(_, None) =>
      match self.materials.get(identity) {
        Some(original) => original
        None => encode()
      }
    _ => encode()
  }
  let entry : GatewayPending[T] = {
    request,
    offer,
    ports,
    envelope,
    offered: false,
    accepted: false,
    observation_only: offer is OutputOffer(_, _, _, true),
  }
  if lend {
    self.current[identity] = { peer: ports.peer, read: ports.read, }
  }
  if offer is DispatchOffer(_, Some(supplied)) {
    self.materials[identity] = supplied
  }
  if offer is OriginalCurrent(_, transfer) &&
    self.pending.get(OriginalTransfer(transfer).key(identity)) is Some(prior) {
    prior.observation_only = true
  }
  self.pending[key] = entry
  if offer is CancelOffer && self.owned(entry) {
    for operation in ["dispatch", "query"] {
      let target = (operation, identity, "")
      if self.pending.get(target) is Some(prior) {
        self.pending.remove(target)
        cancel(prior.ports.work)
      }
    }
  }
  accept(ports.work)
  ""
}

///|
pub fn[T] GatewayQueue::poll(self : GatewayQueue[T], peer : T) -> String? {
  let entries = self.pending.values().to_array()
  let candidates = entries.map(entry => {
    let request = match (entry.operation(), entry.request, entry.offer) {
      (Some(operation), Some(request), _) =>
        PollDispatch(operation, request, owned_work=self.owned(entry))
      (_, _, OutputOffer(_, _, _, _)) =>
        PollOutput(owned_work=self.owned(entry))
      (_, _, AdmissionOffer(_, _)) => PollAdmission
      _ => PollRepeated
    }
    {
      request,
      peer_matches: physical_equal(peer, entry.ports.peer),
      offered: entry.offered,
      observation_only: entry.observation_only,
    }
  })
  match gateway_poll_action(candidates) {
    IdlePoll => None
    RepeatOffer(index) => Some(entries[index].envelope)
    SpendOffer(index) => {
      entries[index].offered = true
      Some(entries[index].envelope)
    }
  }
}

///|
pub fn[T] GatewayQueue::admission(
  self : GatewayQueue[T],
  peer : T,
  cid : String,
) -> T? {
  guard self.pending.get(("admission", cid, "")) is Some(entry) &&
    entry.offered &&
    physical_equal(peer, entry.ports.peer) else {
    return None
  }
  Some(entry.ports.work)
}

///|
pub fn[T] GatewayQueue::lend_current(
  self : GatewayQueue[T],
  peer : T,
  cid : String,
  lend : (T, () -> Bool) -> Unit,
) -> Unit {
  guard self.current.get(cid) is Some(loan) && physical_equal(peer, loan.peer) else {
    return
  }
  lend(loan.read, () => {
    self.current.get(cid) is Some(active) && physical_equal(active, loan)
  })
}

///|
pub fn[T] GatewayQueue::return_current(
  self : GatewayQueue[T],
  cid : String,
) -> Unit {
  self.current.remove(cid)
}

///|
pub fn[T] GatewayQueue::size(self : GatewayQueue[T]) -> Int32 {
  self.pending.length()
}

///|
pub fn[T] GatewayQueue::close(self : GatewayQueue[T]) -> Unit {
  self.closed = true
  self.current.clear()
}

///|
pub fn[T] GatewayQueue::drain(
  self : GatewayQueue[T],
  reject : (T) -> Unit,
) -> Unit {
  let entries = self.pending.values().to_array()
  self.pending.clear()
  self.materials.clear()
  for entry in entries {
    reject(entry.ports.work)
  }
}

///|
fn[T] GatewayQueue::receiver(
  self : GatewayQueue[T],
  entry : GatewayPending[T],
) -> T {
  if self.owned(entry) {
    entry.ports.receive
  } else {
    self.coordinator
  }
}

///|
/// Probe only the authenticated peer's work, in the order in which owners
/// admit their original evidence. Failed probes leave all loans intact.
pub fn[T] GatewayQueue::reply(
  self : GatewayQueue[T],
  peer : T,
  body : String,
  admit : (T) -> Bool,
  report : (T, T) -> Unit,
  absent : (T) -> Unit,
  observe : (T, GatewayOperation, RemoteDispatchResponse, Bool, T, Bool) -> Unit,
  replay : (T) -> Unit,
) -> Unit {
  let entries = self.pending
    .values()
    .filter(entry => physical_equal(entry.ports.peer, peer))
    .to_array()
  let candidates = []
  for index, entry in entries {
    match entry.offer {
      OriginalPlan(_) | OriginalTransfer(_) | OriginalCurrent(_, _) =>
        if admit(entry.ports.work) {
          return report(entry.ports.work, entry.ports.receive)
        }
      _ =>
        if entry.operation() is Some(operation) &&
          entry.request is Some(request) {
          candidates.push((index, operation, request))
        }
    }
  }
  for entry in entries {
    if entry.offer is OutputPlanOffer(_, _, _, _, _) && admit(entry.ports.work) {
      return report(entry.ports.work, entry.ports.receive)
    }
  }
  for entry in entries {
    if entry.offer is OutputOffer(_, _, _, _) && admit(entry.ports.work) {
      return report(entry.ports.work, self.receiver(entry))
    }
  }
  match correlate_gateway_reply(body, candidates) {
    Unmatched =>
      if !physical_equal(self.coordinator, self.absent) {
        replay(self.coordinator)
      }
    NotSeen(index) => absent(entries[index].ports.work)
    Observe(index, kind, response) =>
      observe(
        entries[index].ports.work,
        kind,
        response,
        remote_dispatch_response_kind(response) is StatusReply,
        self.receiver(entries[index]),
        self.owned(entries[index]),
      )
  }
}

///|
pub fn[T] GatewayQueue::delivery(
  self : GatewayQueue[T],
  work : T,
  operation : GatewayOperation,
  response : RemoteDispatchResponse,
  owner : ((GatewayOperation) -> Bool)?,
) -> GatewayDelivery {
  let action = gateway_delivery(operation, response, owner)
  if action is AwaitExecution {
    for _, entry in self.pending {
      if physical_equal(entry.ports.work, work) {
        entry.accepted = true
        break
      }
    }
  }
  action
}

///|
/// A late body can only return to the exact offer that lent its reader,
/// and only while its delivery mode and owner are unchanged.
pub fn[T] GatewayQueue::direct(
  self : GatewayQueue[T],
  peer : T,
  lend : (T, String, Bool, () -> Bool) -> Bool,
) -> Int32 {
  if self.closed {
    return 404
  }
  let mut status = 404
  for key, entry in self.pending {
    guard physical_equal(entry.ports.peer, peer) &&
      entry.offer is OutputOffer(_, _, transfer, _) &&
      !physical_equal(entry.ports.direct, self.absent) &&
      (entry.offered || entry.observation_only) else {
      continue
    }
    let observation_only = entry.observation_only
    let current = () => {
      !self.closed &&
      self.pending.get(key) is Some(registered) &&
      physical_equal(registered, entry) &&
      registered.observation_only == observation_only
    }
    if lend(entry.ports.work, transfer, observation_only, current) {
      if status == 200 {
        return 503
      }
      status = 200
    }
  }
  status
}
