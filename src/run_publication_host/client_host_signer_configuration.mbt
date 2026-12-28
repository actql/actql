///|
// Host-selected DATA, not project discovery, key custody or resolve authority.
// The original Host installer retains this wire and its physical generation.
struct ClientHostSignerConfiguration {
  wire : String
  explicit_signers : Bool
  execution_site : ClientHostExecutionSiteFiles?
  file_producer : ClientHostFileProducerSelection?
  gateway_file : String?
  receiver_registration : ClientHostExecutionSiteReceiverRegistration?
  signers : Array[ClientHostSignerSelection]
}

///|
/// References to the administrator's selected originals. Each name is
/// resolved inside the adopted Host Read before the originals are admitted.
pub struct ClientHostExecutionSiteFiles {
  site_binding : String
  bundle_manifest : String
  bundle_signature : String
  bundle_trust : String
  signature_key_id : String
  target_triple : String
}

///|
/// The administrator's selected Resident execution and evidence roles.
pub struct ClientHostExecutionSiteReceiverRegistration {
  operation_capability_cid : String
  issuer_capability_cid : String
  budget : @remote.RemoteDispatchBudget?
}

///|
#derive(Eq)
pub(all) enum ClientHostExecutionSiteGatewayPeerRole {
  ExecutionSite
  FileProducerSite
}

///|
pub struct ClientHostExecutionSiteGatewayPeer {
  certificate : String
  role : ClientHostExecutionSiteGatewayPeerRole
}

///|
pub struct ClientHostExecutionSiteListener {
  host : String
  port : Int32
}

///|
/// The existing destination limits for a Direct return, selected in the
/// adopted gateway file and applied by the durable destination owner.
pub struct ClientHostExecutionSiteDirectReceiverLimits {
  max_bytes : Int64
  max_objects : Int64
  max_read_bytes : Int32
}

///|
pub enum ClientHostExecutionSiteOutputRoute {
  DirectOutput(ClientHostExecutionSiteDirectReceiverLimits)
  StoredOutput
}

///|
/// The administrator's separate return route from the execution Site.
pub struct ClientHostExecutionSiteOutputTransfer {
  destination_site_key : String
  destination_site_generation : Int32
  source_grant_cid : String
  destination_grant_cid : String
  route_capability_cid : String
  route : ClientHostExecutionSiteOutputRoute
  origin : String
  receiver_limits : ClientHostExecutionSiteTransferReceiverLimits?
}

///|
pub fn ClientHostExecutionSiteOutputTransfer::transfer_route(
  self : Self,
) -> @transfer.RemoteTransferRoute {
  match self.route {
    DirectOutput(_) => @transfer.DirectStream
    StoredOutput => @transfer.TransferStore
  }
}

///|
pub fn ClientHostExecutionSiteOutputTransfer::admits_output_intent(
  self : Self,
  intent : @remote.RemoteOutputIntentProjection,
) -> Bool {
  intent.destination_site_key == self.destination_site_key &&
  intent.destination_site_generation == self.destination_site_generation &&
  intent.source_grant_cid == self.source_grant_cid &&
  intent.destination_grant_cid == self.destination_grant_cid &&
  intent.route_capability_cid == self.route_capability_cid &&
  intent.transfer_route == self.transfer_route() &&
  intent.transfer_origin == self.origin &&
  (match self.route {
    DirectOutput(limits) => intent.transfer_max_bytes <= limits.max_bytes
    StoredOutput => true
  })
}

///|
/// Measured startup, Transfer rate and workspace of the selected route.
pub struct ClientHostExecutionSiteTransferEstimate {
  startup_ms : Int64
  fixed_ms : Int64
  per_row_ms : Int64
  per_wire_byte_ms : Int64
  retained_bytes : Int64
  execution_bytes : Int64
}

///|
/// Operator-measured Compute rates for one adopted execution Site.
pub struct ClientHostExecutionSiteComputeEstimate {
  site_key : String
  site_generation : Int32
  connector_revision : String
  strategy_revision : String
  fixed_ms : Int64
  per_row_ms : Int64
  per_wire_byte_ms : Int64
}

///|
/// Transfer receiver policy, copied from the exact participating receiver's
/// existing command configuration without using Run or execution budgets.
pub struct ClientHostExecutionSiteTransferReceiverLimits {
  max_bytes : Int64
  max_objects : Int64
  max_chunks : Int32
  max_manifest_bytes : Int32
  max_binding_bytes : Int32
}

///|
pub fn ClientHostExecutionSiteTransferReceiverLimits::manifest_chunks(
  self : Self,
) -> Int32 {
  // The existing receiver reserves one object per manifest chunk.
  Int64::min(self.max_chunks.to_int64(), self.max_objects).to_int()
}

///|
/// Client TLS for the File producer's Direct transfer to the execution Site.
/// Both certificates are bound to the existing adopted peers by the Host.
pub struct ClientHostExecutionSiteInputTransfer {
  origin : String
  key : String
  cert : String
  ca : String
  receiver_limits : ClientHostExecutionSiteTransferReceiverLimits?
  estimate : ClientHostExecutionSiteTransferEstimate?
  compute_estimate : ClientHostExecutionSiteComputeEstimate?
}

///|
pub struct ClientHostExecutionSiteGatewayCredentials {
  key : String
  cert : String
  ca : String
  peers : FixedArray[ClientHostExecutionSiteGatewayPeer]
  listener : ClientHostExecutionSiteListener?
  input_transfer : ClientHostExecutionSiteInputTransfer?
  output_transfer : ClientHostExecutionSiteOutputTransfer?
}

///|
/// The existing producer Store location and limits selected by the administrator.
pub struct ClientHostFileProducerStoreSelection {
  root : String
  max_bytes : Int64
  max_record_bytes : Int64
  max_operations : Int32
  max_transfers : Int32
}

///|
/// The administrator selects each role for one File producer and one destination.
pub struct ClientHostFileProducerSelection {
  site : ClientHostExecutionSiteFiles
  runtime_store : ClientHostFileProducerStoreSelection?
  coordinator_authority : String?
  operation_capability_cid : String
  evidence_issuer_capability_cid : String
  budget : @remote.RemoteDispatchBudget
  source_grant_cid : String
  destination_grant_cid : String
  route_capability_cid : String
}

///|
// No constructor or mutable key/kind collection is exposed to callers.
struct ClientHostSignerSelection {
  name : String
  principal : String
  key_id : String
  private_key : String
  public_key : String
  kinds : Array[@checkpoint.CheckpointKind]
}

///|
/// Parsing ceilings only. They reserve no file, key, workspace or execution.
pub(all) struct ClientHostSignerReadLimits {
  max_wire_bytes : Int32
  max_nodes : Int32
  max_depth : Int32
  max_signers : Int32
}

///|
#derive(Eq, Debug)
pub(all) enum ClientHostSignerConfigurationIssue {
  InvalidHostSignerConfiguration
  HostSignerConfigurationLimit
}

///|
priv suberror HostSignerConfigurationStop {
  HostSignerConfigurationStop(ClientHostSignerConfigurationIssue)
}

///|
fn[T] host_signer_decoded(
  value : Result[T, @decode.Issue],
) -> T raise HostSignerConfigurationStop {
  match value {
    Ok(value) => value
    Err(_) => raise HostSignerConfigurationStop(InvalidHostSignerConfiguration)
  }
}

///|
fn host_signer_text(
  value : @decode.Cursor,
) -> String raise HostSignerConfigurationStop {
  let text = host_signer_decoded(@decode.text(value))
  if text.is_empty() || text.contains("\u{0000}") {
    raise HostSignerConfigurationStop(InvalidHostSignerConfiguration)
  }
  text
}

///|
fn host_selected_text(
  fields : @decode.ObjectView,
  name : String,
) -> String raise HostSignerConfigurationStop {
  host_signer_text(host_signer_decoded(@decode.required(fields, name)))
}

///|
fn host_execution_site_files(
  fields : @decode.ObjectView,
) -> ClientHostExecutionSiteFiles raise HostSignerConfigurationStop {
  {
    site_binding: host_selected_text(fields, "site_binding"),
    bundle_manifest: host_selected_text(fields, "bundle_manifest"),
    bundle_signature: host_selected_text(fields, "bundle_signature"),
    bundle_trust: host_selected_text(fields, "bundle_trust"),
    signature_key_id: host_selected_text(fields, "signature_key_id"),
    target_triple: host_selected_text(fields, "target_triple"),
  }
}

///|
fn host_execution_site_receiver_registration(
  cursor : @decode.Cursor,
) -> ClientHostExecutionSiteReceiverRegistration raise HostSignerConfigurationStop {
  let fields = host_signer_decoded(
    @decode.closed_object(cursor, [
      "operation_capability_cid", "issuer_capability_cid", "budget",
    ]),
  )
  let operation_capability_cid = host_selected_text(
    fields, "operation_capability_cid",
  )
  let issuer_capability_cid = host_selected_text(
    fields, "issuer_capability_cid",
  )
  if !@publication.valid_contract_cid(operation_capability_cid) ||
    !@publication.valid_contract_cid(issuer_capability_cid) {
    raise HostSignerConfigurationStop(InvalidHostSignerConfiguration)
  }
  let budget = match @decode.field(fields, "budget") {
    Missing => None
    Present(cursor) => Some(host_execution_site_dispatch_budget(cursor))
    ExplicitNull =>
      raise HostSignerConfigurationStop(InvalidHostSignerConfiguration)
  }
  { operation_capability_cid, issuer_capability_cid, budget, }
}

///|
fn host_execution_site_dispatch_budget(
  cursor : @decode.Cursor,
) -> @remote.RemoteDispatchBudget raise HostSignerConfigurationStop {
  let fields = host_signer_decoded(
    @decode.closed_object(cursor, [
      "retained_bytes", "execution_bytes", "budget_cid",
    ]),
  )
  let retained = host_signer_decoded(
    @decode.decimal_int64(
      host_signer_decoded(@decode.required(fields, "retained_bytes")),
    ),
  )
  let execution = host_signer_decoded(
    @decode.decimal_int64(
      host_signer_decoded(@decode.required(fields, "execution_bytes")),
    ),
  )
  match
    @remote.admit_remote_dispatch_budget(
      retained,
      execution,
      host_selected_text(fields, "budget_cid"),
    ) {
    Ok(value) => value
    Err(_) => raise HostSignerConfigurationStop(InvalidHostSignerConfiguration)
  }
}

///|
fn host_file_producer_store(
  cursor : @decode.Cursor,
) -> ClientHostFileProducerStoreSelection raise HostSignerConfigurationStop {
  let fields = host_signer_decoded(
    @decode.closed_object(cursor, [
      "root", "max_bytes", "max_record_bytes", "max_operations", "max_transfers",
    ]),
  )
  let root = host_selected_text(fields, "root")
  if !product_absolute_location(root) {
    raise HostSignerConfigurationStop(InvalidHostSignerConfiguration)
  }
  let limit = fn(field) raise HostSignerConfigurationStop {
    host_signer_decoded(
      @decode.decimal_int64(
        host_signer_decoded(@decode.required(fields, field)),
      ),
    )
  }
  let count = fn(field) raise HostSignerConfigurationStop {
    host_signer_decoded(
      @decode.int32(host_signer_decoded(@decode.required(fields, field))),
    )
  }
  let max_operations = count("max_operations")
  let max_transfers = count("max_transfers")
  if max_operations <= 0 || max_transfers <= 0 {
    raise HostSignerConfigurationStop(InvalidHostSignerConfiguration)
  }
  {
    root,
    max_bytes: limit("max_bytes"),
    max_record_bytes: limit("max_record_bytes"),
    max_operations,
    max_transfers,
  }
}

///|
fn host_file_producer_selection(
  cursor : @decode.Cursor,
) -> ClientHostFileProducerSelection raise HostSignerConfigurationStop {
  let fields = host_signer_decoded(
    @decode.closed_object(cursor, [
      "site", "coordinator_authority", "operation_capability_cid", "evidence_issuer_capability_cid",
      "budget", "source_grant_cid", "destination_grant_cid", "route_capability_cid",
      "runtime_store",
    ]),
  )
  let site = host_execution_site_files(
    host_signer_decoded(
      @decode.closed_object(
        host_signer_decoded(@decode.required(fields, "site")),
        [
          "site_binding", "bundle_manifest", "bundle_signature", "bundle_trust",
          "signature_key_id", "target_triple",
        ],
      ),
    ),
  )
  let runtime_store = match @decode.field(fields, "runtime_store") {
    Missing => None
    Present(value) => Some(host_file_producer_store(value))
    ExplicitNull =>
      raise HostSignerConfigurationStop(InvalidHostSignerConfiguration)
  }
  let coordinator_authority = match
    @decode.field(fields, "coordinator_authority") {
    Missing => None
    Present(value) => Some(host_signer_text(value))
    ExplicitNull =>
      raise HostSignerConfigurationStop(InvalidHostSignerConfiguration)
  }
  let operation_capability_cid = host_selected_text(
    fields, "operation_capability_cid",
  )
  let evidence_issuer_capability_cid = host_selected_text(
    fields, "evidence_issuer_capability_cid",
  )
  let source_grant_cid = host_selected_text(fields, "source_grant_cid")
  let destination_grant_cid = host_selected_text(
    fields, "destination_grant_cid",
  )
  let route_capability_cid = host_selected_text(fields, "route_capability_cid")
  let budget = host_execution_site_dispatch_budget(
    host_signer_decoded(@decode.required(fields, "budget")),
  )
  let roles = Set([])
  for
    cid in [
      operation_capability_cid, evidence_issuer_capability_cid, source_grant_cid,
      destination_grant_cid, route_capability_cid,
    ] {
    if !@publication.valid_contract_cid(cid) || roles.contains(cid) {
      raise HostSignerConfigurationStop(InvalidHostSignerConfiguration)
    }
    roles.insert(cid)
  }
  {
    site,
    runtime_store,
    coordinator_authority,
    operation_capability_cid,
    evidence_issuer_capability_cid,
    budget,
    source_grant_cid,
    destination_grant_cid,
    route_capability_cid,
  }
}

///|
fn host_execution_site_gateway_listener(
  cursor : @decode.Cursor,
) -> ClientHostExecutionSiteListener raise HostSignerConfigurationStop {
  let fields = host_signer_decoded(
    @decode.closed_object(cursor, ["host", "port"]),
  )
  let host = host_selected_text(fields, "host")
  let port = host_signer_decoded(
    @decode.int32(host_signer_decoded(@decode.required(fields, "port"))),
  )
  if port < 1 || port > 65535 || !@credential.valid_origin("https://" + host) {
    raise HostSignerConfigurationStop(InvalidHostSignerConfiguration)
  }
  { host, port, }
}

///|
fn host_execution_site_direct_receiver(
  cursor : @decode.Cursor,
) -> ClientHostExecutionSiteDirectReceiverLimits raise HostSignerConfigurationStop {
  let fields = host_signer_decoded(
    @decode.closed_object(cursor, ["max_bytes", "max_objects", "max_read_bytes"]),
  )
  let max_bytes = host_signer_decoded(
    @decode.decimal_int64(
      host_signer_decoded(@decode.required(fields, "max_bytes")),
    ),
  )
  let max_objects = host_signer_decoded(
    @decode.decimal_int64(
      host_signer_decoded(@decode.required(fields, "max_objects")),
    ),
  )
  let max_read_bytes = host_signer_decoded(
    @decode.int32(
      host_signer_decoded(@decode.required(fields, "max_read_bytes")),
    ),
  )
  if max_bytes <= 0L ||
    max_objects <= 0L ||
    !@transfer.valid_destination_read_window(max_read_bytes) {
    raise HostSignerConfigurationStop(InvalidHostSignerConfiguration)
  }
  { max_bytes, max_objects, max_read_bytes, }
}

///|
fn host_execution_site_output_transfer(
  cursor : @decode.Cursor,
  producer : ClientHostFileProducerSelection,
) -> ClientHostExecutionSiteOutputTransfer raise HostSignerConfigurationStop {
  let fields = host_signer_decoded(
    @decode.closed_object(cursor, [
      "destination_site_key", "destination_site_generation", "source_grant_cid",
      "destination_grant_cid", "route_capability_cid", "route", "origin", "direct_receiver",
      "receiver_limits",
    ]),
  )
  let source_grant_cid = host_selected_text(fields, "source_grant_cid")
  let destination_grant_cid = host_selected_text(
    fields, "destination_grant_cid",
  )
  let route_capability_cid = host_selected_text(fields, "route_capability_cid")
  let forward_grants = [
    producer.source_grant_cid,
    producer.destination_grant_cid,
    producer.operation_capability_cid,
    producer.evidence_issuer_capability_cid,
  ]
  if [source_grant_cid, destination_grant_cid].any(cid => {
      !@publication.valid_contract_cid(cid) || forward_grants.contains(cid)
    }) ||
    !@publication.valid_contract_cid(route_capability_cid) ||
    source_grant_cid == destination_grant_cid ||
    source_grant_cid == route_capability_cid ||
    destination_grant_cid == route_capability_cid {
    raise HostSignerConfigurationStop(InvalidHostSignerConfiguration)
  }
  let route = match
    (
      host_selected_text(fields, "route"),
      @decode.field(fields, "direct_receiver"),
    ) {
    ("direct", Present(value)) =>
      DirectOutput(host_execution_site_direct_receiver(value))
    ("store", Missing) => StoredOutput
    _ => raise HostSignerConfigurationStop(InvalidHostSignerConfiguration)
  }
  let origin = host_selected_text(fields, "origin")
  let destination_site_generation = host_signer_decoded(
    @decode.int32(
      host_signer_decoded(
        @decode.required(fields, "destination_site_generation"),
      ),
    ),
  )
  if destination_site_generation < 0 || !@credential.valid_origin(origin) {
    raise HostSignerConfigurationStop(InvalidHostSignerConfiguration)
  }
  {
    destination_site_key: host_selected_text(fields, "destination_site_key"),
    destination_site_generation,
    source_grant_cid,
    destination_grant_cid,
    route_capability_cid,
    route,
    origin,
    receiver_limits: host_execution_site_receiver_limits(fields),
  }
}

///|
fn host_execution_site_estimate_quantity(
  fields : @decode.ObjectView,
  name : String,
  count_bytes~ : Bool = false,
) -> Int64 raise HostSignerConfigurationStop {
  let field = host_signer_decoded(@decode.required(fields, name))
  let value = host_signer_decoded(
    if count_bytes {
      @decode.decimal_int64(field)
    } else {
      @decode.safe_integer(field)
    },
  )
  if value < 0L {
    raise HostSignerConfigurationStop(InvalidHostSignerConfiguration)
  }
  value
}

///|
fn host_execution_site_transfer_estimate(
  cursor : @decode.Cursor,
) -> ClientHostExecutionSiteTransferEstimate raise HostSignerConfigurationStop {
  let fields = host_signer_decoded(
    @decode.closed_object(cursor, [
      "startup_ms", "fixed_ms", "per_row_ms", "per_wire_byte_ms", "retained_bytes",
      "execution_bytes",
    ]),
  )
  {
    startup_ms: host_execution_site_estimate_quantity(fields, "startup_ms"),
    fixed_ms: host_execution_site_estimate_quantity(fields, "fixed_ms"),
    per_row_ms: host_execution_site_estimate_quantity(fields, "per_row_ms"),
    per_wire_byte_ms: host_execution_site_estimate_quantity(
      fields, "per_wire_byte_ms",
    ),
    retained_bytes: host_execution_site_estimate_quantity(
      fields,
      "retained_bytes",
      count_bytes=true,
    ),
    execution_bytes: host_execution_site_estimate_quantity(
      fields,
      "execution_bytes",
      count_bytes=true,
    ),
  }
}

///|
fn host_execution_site_compute_estimate(
  cursor : @decode.Cursor,
) -> ClientHostExecutionSiteComputeEstimate raise HostSignerConfigurationStop {
  let fields = host_signer_decoded(
    @decode.closed_object(cursor, [
      "site_key", "site_generation", "connector_revision", "strategy_revision", "fixed_ms",
      "per_row_ms", "per_wire_byte_ms",
    ]),
  )
  let site_generation = host_signer_decoded(
    @decode.int32(
      host_signer_decoded(@decode.required(fields, "site_generation")),
    ),
  )
  if site_generation < 0 {
    raise HostSignerConfigurationStop(InvalidHostSignerConfiguration)
  }
  {
    site_key: host_selected_text(fields, "site_key"),
    site_generation,
    connector_revision: host_selected_text(fields, "connector_revision"),
    strategy_revision: host_selected_text(fields, "strategy_revision"),
    fixed_ms: host_execution_site_estimate_quantity(fields, "fixed_ms"),
    per_row_ms: host_execution_site_estimate_quantity(fields, "per_row_ms"),
    per_wire_byte_ms: host_execution_site_estimate_quantity(
      fields, "per_wire_byte_ms",
    ),
  }
}

///|
fn host_execution_site_receiver_limits(
  fields : @decode.ObjectView,
) -> ClientHostExecutionSiteTransferReceiverLimits? raise HostSignerConfigurationStop {
  let cursor = match @decode.field(fields, "receiver_limits") {
    Missing => return None
    Present(value) => value
    ExplicitNull =>
      raise HostSignerConfigurationStop(InvalidHostSignerConfiguration)
  }
  let selected = host_signer_decoded(
    @decode.closed_object(cursor, [
      "max_bytes", "max_objects", "max_chunks", "max_manifest_bytes", "max_binding_bytes",
    ]),
  )
  let bytes = fn(name) raise HostSignerConfigurationStop {
    host_signer_decoded(
      @decode.decimal_int64(
        host_signer_decoded(@decode.required(selected, name)),
      ),
    )
  }
  let count = fn(name) raise HostSignerConfigurationStop {
    host_signer_decoded(
      @decode.int32(host_signer_decoded(@decode.required(selected, name))),
    )
  }
  let max_bytes = bytes("max_bytes")
  let max_objects = bytes("max_objects")
  let max_chunks = count("max_chunks")
  let max_manifest_bytes = count("max_manifest_bytes")
  let max_binding_bytes = count("max_binding_bytes")
  if max_bytes < 1L ||
    max_objects < 1L ||
    max_chunks < 1 ||
    max_manifest_bytes < 1 ||
    max_binding_bytes < 1 {
    raise HostSignerConfigurationStop(InvalidHostSignerConfiguration)
  }
  Some({
    max_bytes,
    max_objects,
    max_chunks,
    max_manifest_bytes,
    max_binding_bytes,
  })
}

///|
fn host_execution_site_input_transfer(
  cursor : @decode.Cursor,
) -> ClientHostExecutionSiteInputTransfer raise HostSignerConfigurationStop {
  let fields = host_signer_decoded(
    @decode.closed_object(cursor, [
      "origin", "key", "cert", "ca", "estimate", "receiver_limits", "compute_estimate",
    ]),
  )
  let origin = host_selected_text(fields, "origin")
  if !@credential.valid_origin(origin) {
    raise HostSignerConfigurationStop(InvalidHostSignerConfiguration)
  }
  let estimate = match @decode.field(fields, "estimate") {
    Missing => None
    Present(value) => Some(host_execution_site_transfer_estimate(value))
    ExplicitNull =>
      raise HostSignerConfigurationStop(InvalidHostSignerConfiguration)
  }
  {
    origin,
    key: host_selected_text(fields, "key"),
    cert: host_selected_text(fields, "cert"),
    ca: host_selected_text(fields, "ca"),
    estimate,
    compute_estimate: match @decode.field(fields, "compute_estimate") {
      Missing => None
      Present(value) => Some(host_execution_site_compute_estimate(value))
      ExplicitNull =>
        raise HostSignerConfigurationStop(InvalidHostSignerConfiguration)
    },
    receiver_limits: host_execution_site_receiver_limits(fields),
  }
}

///|
fn host_execution_site_gateway_credentials(
  cursor : @decode.Cursor,
  site : ClientHostExecutionSiteFiles,
  producer : ClientHostFileProducerSelection?,
) -> ClientHostExecutionSiteGatewayCredentials raise HostSignerConfigurationStop {
  let fields = host_signer_decoded(
    @decode.closed_object(cursor, [
      "key", "cert", "ca", "peers", "listener", "input_transfer", "output_transfer",
    ]),
  )
  let list = host_signer_decoded(@decode.required(fields, "peers"))
  guard @decode.array_length(list) is Some(count) &&
    count > 0 &&
    count <= (if producer is Some(_) { 2 } else { 1 }) else {
    raise HostSignerConfigurationStop(InvalidHostSignerConfiguration)
  }
  let peers : Array[ClientHostExecutionSiteGatewayPeer] = []
  for index in 0..<count {
    guard @decode.element_at(list, index) is Some(peer) else {
      raise HostSignerConfigurationStop(InvalidHostSignerConfiguration)
    }
    let fields = host_signer_decoded(
      @decode.closed_object(peer, ["certificate", "site_binding"]),
    )
    let certificate = host_selected_text(fields, "certificate")
    let site_binding = host_selected_text(fields, "site_binding")
    let role = if site_binding == site.site_binding {
      ExecutionSite
    } else if producer is Some(source) &&
      site_binding == source.site.site_binding {
      FileProducerSite
    } else {
      raise HostSignerConfigurationStop(InvalidHostSignerConfiguration)
    }
    if peers.any(peer => peer.certificate == certificate || peer.role == role) {
      raise HostSignerConfigurationStop(InvalidHostSignerConfiguration)
    }
    peers.push({ certificate, role, })
  }
  if !peers.any(peer => peer.role is ExecutionSite) {
    raise HostSignerConfigurationStop(InvalidHostSignerConfiguration)
  }
  let listener = match @decode.field(fields, "listener") {
    Missing => None
    Present(value) => Some(host_execution_site_gateway_listener(value))
    ExplicitNull =>
      raise HostSignerConfigurationStop(InvalidHostSignerConfiguration)
  }
  let input_transfer = match @decode.field(fields, "input_transfer") {
    Missing => None
    Present(value) => {
      guard producer is Some(_) &&
        peers.any(peer => peer.role is FileProducerSite) else {
        raise HostSignerConfigurationStop(InvalidHostSignerConfiguration)
      }
      Some(host_execution_site_input_transfer(value))
    }
    ExplicitNull =>
      raise HostSignerConfigurationStop(InvalidHostSignerConfiguration)
  }
  let output_transfer = match @decode.field(fields, "output_transfer") {
    Missing => None
    Present(value) => {
      guard producer is Some(producer) && listener is Some(_) else {
        raise HostSignerConfigurationStop(InvalidHostSignerConfiguration)
      }
      Some(host_execution_site_output_transfer(value, producer))
    }
    ExplicitNull =>
      raise HostSignerConfigurationStop(InvalidHostSignerConfiguration)
  }
  {
    key: host_selected_text(fields, "key"),
    cert: host_selected_text(fields, "cert"),
    ca: host_selected_text(fields, "ca"),
    peers: FixedArray::makei(peers.length(), index => peers[index]),
    listener,
    input_transfer,
    output_transfer,
  }
}

///|
fn host_signer_configuration_cursor(
  wire : Bytes,
  limits : ClientHostSignerReadLimits,
) -> @decode.Cursor raise HostSignerConfigurationStop {
  if limits.max_wire_bytes < 1 ||
    limits.max_nodes < 1 ||
    limits.max_depth < 1 ||
    wire.length() > limits.max_wire_bytes {
    raise HostSignerConfigurationStop(HostSignerConfigurationLimit)
  }
  let source = match
    @source.parse_json_bytes_preserving(wire, {
      max_input_bytes: limits.max_wire_bytes,
      max_nodes: limits.max_nodes,
      max_depth: limits.max_depth,
    }) {
    Ok(value) => value
    Err(_) => raise HostSignerConfigurationStop(InvalidHostSignerConfiguration)
  }
  host_signer_decoded(
    @decode.admit(source, {
      max_nodes: limits.max_nodes,
      max_depth: limits.max_depth,
      max_string_bytes: limits.max_wire_bytes,
      max_total_string_bytes: limits.max_wire_bytes,
    }),
  )
}

///|
/// Project the explicit signers and execution Site selection from the exact
/// Host wire. Their original files, authority and custody are admitted by
/// their own Owners. Missing selections confer no default authority.
pub fn admit_client_host_signer_configuration(
  wire : String,
  limits : ClientHostSignerReadLimits,
) -> Result[ClientHostSignerConfiguration, ClientHostSignerConfigurationIssue] {
  admit_client_site_host_configuration(wire, limits, calendar_selected=false).bind(configuration => {
      match configuration {
        Some(value) => Ok(value)
        None => Err(InvalidHostSignerConfiguration)
      }
    },
  )
}

///|
/// The default operator owns only the Host version and optional Calendar policy.
pub fn client_default_operator_host_fields(
  cursor : @decode.Cursor,
) -> Result[@decode.ObjectView, @decode.Issue] {
  @decode.closed_object(cursor, ["version", "calendar"])
}

///|
/// Select from the adopted Host once. A Calendar-only original belongs to the
/// Calendar policy reader and makes no Site or signer selection.
pub fn admit_client_site_host_configuration(
  wire : String,
  limits : ClientHostSignerReadLimits,
  calendar_selected~ : Bool,
) -> Result[ClientHostSignerConfiguration?, ClientHostSignerConfigurationIssue] {
  if limits.max_signers < 1 {
    return Err(HostSignerConfigurationLimit)
  }
  try {
    let cursor = host_signer_configuration_cursor(@utf8.encode(wire), limits)
    let calendar_only = if calendar_selected {
      client_default_operator_host_fields(cursor)
      .to_option()
      .filter(fields => @decode.lookup(fields, "calendar") is Some(_))
    } else {
      None
    }
    let root = match calendar_only {
      Some(fields) => fields
      None =>
        host_signer_decoded(
          @decode.closed_object(cursor, [
            "version", "account_config", "run_policy", "effect_policy", "signers",
            "execution_site",
          ]),
        )
    }
    if host_signer_text(host_signer_decoded(@decode.required(root, "version"))) !=
      "actql-host/0.1" {
      return Err(InvalidHostSignerConfiguration)
    }
    if calendar_only is Some(_) {
      return Ok(None)
    }
    let (execution_site, file_producer, gateway_file, receiver_registration) = match
      @decode.field(root, "execution_site") {
      Missing => (None, None, None, None)
      ExplicitNull => return Err(InvalidHostSignerConfiguration)
      Present(value) => {
        let fields = host_signer_decoded(
          @decode.closed_object(value, [
            "site_binding", "bundle_manifest", "bundle_signature", "bundle_trust",
            "signature_key_id", "target_triple", "file_producer", "gateway", "receiver_registration",
          ]),
        )
        let producer = match @decode.field(fields, "file_producer") {
          Missing => None
          ExplicitNull => return Err(InvalidHostSignerConfiguration)
          Present(value) => Some(host_file_producer_selection(value))
        }
        let site = host_execution_site_files(fields)
        let gateway_file = match @decode.field(fields, "gateway") {
          Missing => None
          ExplicitNull => return Err(InvalidHostSignerConfiguration)
          Present(file) => Some(host_signer_text(file))
        }
        let receiver = match @decode.field(fields, "receiver_registration") {
          Missing => None
          ExplicitNull => return Err(InvalidHostSignerConfiguration)
          Present(value) =>
            Some(host_execution_site_receiver_registration(value))
        }
        (Some(site), producer, gateway_file, receiver)
      }
    }
    let signers : Array[ClientHostSignerSelection] = []
    let explicit_signers = match @decode.field(root, "signers") {
      Missing => false
      ExplicitNull => return Err(InvalidHostSignerConfiguration)
      Present(value) => {
        guard @decode.object_length(value) is Some(length) else {
          return Err(InvalidHostSignerConfiguration)
        }
        if length > limits.max_signers {
          return Err(HostSignerConfigurationLimit)
        }
        for index in 0..<length {
          guard @decode.field_at(value, index) is Some((name, item)) &&
            !name.is_empty() &&
            !name.contains("\u{0000}") else {
            return Err(InvalidHostSignerConfiguration)
          }
          let fields = host_signer_decoded(
            @decode.closed_object(item, [
              "principal", "key_id", "private_key", "public_key", "checkpoint_kinds",
            ]),
          )
          let kinds_value = host_signer_decoded(
            @decode.required(fields, "checkpoint_kinds"),
          )
          guard @decode.array_length(kinds_value) is Some(count) &&
            count > 0 &&
            count <= 6 else {
            return Err(InvalidHostSignerConfiguration)
          }
          let kinds : Array[@checkpoint.CheckpointKind] = []
          for ordinal in 0..<count {
            guard @decode.element_at(kinds_value, ordinal) is Some(item) else {
              return Err(InvalidHostSignerConfiguration)
            }
            guard @checkpoint.parse_checkpoint_kind(host_signer_text(item))
              is Some(kind) &&
              !kinds.contains(kind) else {
              return Err(InvalidHostSignerConfiguration)
            }
            kinds.push(kind)
          }
          signers.push({
            name,
            principal: host_signer_text(
              host_signer_decoded(@decode.required(fields, "principal")),
            ),
            key_id: host_signer_text(
              host_signer_decoded(@decode.required(fields, "key_id")),
            ),
            private_key: host_signer_text(
              host_signer_decoded(@decode.required(fields, "private_key")),
            ),
            public_key: host_signer_text(
              host_signer_decoded(@decode.required(fields, "public_key")),
            ),
            kinds,
          })
        }
        true
      }
    }
    Ok(
      Some({
        wire,
        explicit_signers,
        execution_site,
        file_producer,
        gateway_file,
        receiver_registration,
        signers,
      }),
    )
  } catch {
    HostSignerConfigurationStop(issue) => Err(issue)
  }
}

///|
pub fn ClientHostSignerConfiguration::original_wire(self : Self) -> String {
  self.wire
}

///|
pub fn ClientHostSignerConfiguration::execution_site_files(
  self : Self,
) -> ClientHostExecutionSiteFiles? {
  self.execution_site
}

///|
pub fn ClientHostSignerConfiguration::file_producer_selection(
  self : Self,
) -> ClientHostFileProducerSelection? {
  self.file_producer
}

///|
/// Select the separate Site inventory from the same operator Host original.
pub fn ClientHostSignerConfiguration::selects_file_site_placement(
  self : Self,
) -> Bool {
  self.execution_site is Some(destination) &&
  self.file_producer is Some(source) &&
  source.site.site_binding != destination.site_binding &&
  source.runtime_store is Some(_) &&
  self.gateway_file is Some(_) &&
  self.receiver_registration is Some({ budget: Some(_), .. })
}

///|
pub fn ClientHostSignerConfiguration::execution_site_gateway_file(
  self : Self,
) -> String? {
  self.gateway_file
}

///|
pub fn ClientHostSignerConfiguration::execution_site_receiver_registration(
  self : Self,
) -> ClientHostExecutionSiteReceiverRegistration? {
  self.receiver_registration
}

///|
/// Decode one already adopted private file. Resolve peer roles against the
/// original Host selection and keep filesystem references out of TLS logic.
pub fn ClientHostSignerConfiguration::admit_execution_site_gateway_credentials(
  self : Self,
  wire : Bytes,
  limits : ClientHostSignerReadLimits,
) -> Result[
  ClientHostExecutionSiteGatewayCredentials,
  ClientHostSignerConfigurationIssue,
] {
  guard self.execution_site is Some(site) else {
    return Err(InvalidHostSignerConfiguration)
  }
  try {
    let cursor = host_signer_configuration_cursor(wire, limits)
    Ok(
      host_execution_site_gateway_credentials(cursor, site, self.file_producer),
    )
  } catch {
    HostSignerConfigurationStop(issue) => Err(issue)
  }
}

///|
pub fn ClientHostSignerConfiguration::has_explicit_signers(self : Self) -> Bool {
  self.explicit_signers
}

///|
pub fn ClientHostSignerConfiguration::signer_count(self : Self) -> Int32 {
  self.signers.length()
}

///|
pub fn ClientHostSignerConfiguration::signer_at(
  self : Self,
  index : Int32,
) -> ClientHostSignerSelection? {
  if index < 0 || index >= self.signers.length() {
    None
  } else {
    Some(self.signers[index])
  }
}

///|
/// Exact original name lookup, not implicit first/default signer selection.
pub fn ClientHostSignerConfiguration::select_signer(
  self : Self,
  name : String,
) -> ClientHostSignerSelection? {
  self.signers.iter().find_first(value => value.name == name)
}

///|
pub fn ClientHostSignerSelection::name(self : Self) -> String {
  self.name
}

///|
pub fn ClientHostSignerSelection::principal(self : Self) -> String {
  self.principal
}

///|
pub fn ClientHostSignerSelection::key_id(self : Self) -> String {
  self.key_id
}

///|
pub fn ClientHostSignerSelection::private_key_file(self : Self) -> String {
  self.private_key
}

///|
pub fn ClientHostSignerSelection::public_key_file(self : Self) -> String {
  self.public_key
}

///|
/// Declared kind membership only, never current resolve/key authorization.
pub fn ClientHostSignerSelection::allows_kind(
  self : Self,
  kind : @checkpoint.CheckpointKind,
) -> Bool {
  self.kinds.contains(kind)
}

///|
/// The existing Checkpoint Owner decodes spellings; no second kind table.
pub fn ClientHostSignerSelection::allows_kind_name(
  self : Self,
  name : String,
) -> Bool {
  match @checkpoint.parse_checkpoint_kind(name) {
    Some(kind) => self.allows_kind(kind)
    None => false
  }
}
