///|
#derive(Eq, Debug)
pub(all) enum RemoteBundleIssue {
  InvalidBundle
  BundleIdentityMismatch
  InvalidBundleSignature
  InvalidBundleState
  BundleOwnerLimit
  BundleTransitionNotDurable
}

///|
#derive(Eq, Debug)
pub(all) enum RemoteBundlePhase {
  BundleInstalled
  BundleActive
  BundleDraining
  BundleReclaimed
}

///|
struct RemoteBundleManifest {
  issuer_authority : String
  bundle_name : String
  revision : String
  target_triple : String
  component_cid : String
  component_bytes : Int64
  components : Array[RemoteBundleComponent]
  connector_registration : String
  connector_revision : String
  strategy_revision : String
  runtime_bundle_cid : String
}

///|
pub(all) struct RemoteBundleComponent {
  role : String
  cid : String
  bytes : Int64
}

///|
/// Canonical signature metadata for one admitted bundle manifest. The actual
/// private-key operation and public-key verification are environment
/// operations; this value owns the scheme, preimage and authority binding.
struct RemoteBundleSignatureEnvelope {
  manifest : RemoteBundleManifest
  key_id : String
  signature : String
}

///|
struct RemoteBundleRecord {
  manifest : RemoteBundleManifest
  mut record_revision : Int32
  mut phase : RemoteBundlePhase
  mut owners : Int32
}

///|
struct RemoteBundleTransition {
  record : RemoteBundleRecord
  before_revision : Int32
  before_phase : RemoteBundlePhase
  before_owners : Int32
  after_revision : Int32
  after_phase : RemoteBundlePhase
  after_owners : Int32
}

///|
/// One atomic active-bundle switch. The durable adapter persists every
/// projected transition and the active binding in one transaction before the
/// portable owner commits either in-memory record.
struct RemoteBundleActivation {
  current : RemoteBundleTransition?
  target : RemoteBundleTransition
}

///|
fn valid_cid(value : String) -> Bool {
  if value.length() != 71 || !value.has_prefix("sha256:") {
    return false
  }
  for index = 7; index < 71; index = index + 1 {
    let unit = value[index].to_int()
    if !((unit >= 48 && unit <= 57) || (unit >= 97 && unit <= 102)) {
      return false
    }
  }
  true
}

///|
fn bounded(value : String, maximum : Int32) -> Bool {
  !value.is_empty() && value.length() <= maximum
}

///|
fn valid_manifest(value : RemoteBundleManifest) -> Bool {
  bounded(value.issuer_authority, 512) &&
  bounded(value.bundle_name, 512) &&
  bounded(value.revision, 512) &&
  bounded(value.target_triple, 512) &&
  valid_cid(value.component_cid) &&
  value.component_bytes >= 0L &&
  valid_components(value) &&
  bounded(value.connector_registration, 512) &&
  bounded(value.connector_revision, 512) &&
  bounded(value.strategy_revision, 512)
}

///|
fn valid_components(value : RemoteBundleManifest) -> Bool {
  if value.components.is_empty() || value.components.length() > 16 {
    return false
  }
  let mut previous = ""
  let mut executable_found = false
  for component in value.components {
    if !bounded(component.role, 64) ||
      !valid_cid(component.cid) ||
      component.bytes < 0L ||
      (previous != "" && component.role <= previous) {
      return false
    }
    if component.role == "runtime_executable" {
      executable_found = true
      if component.cid != value.component_cid ||
        component.bytes != value.component_bytes {
        return false
      }
    }
    previous = component.role
  }
  executable_found
}

///|
fn manifest_body(
  value : RemoteBundleManifest,
) -> Result[String, RemoteBundleIssue] {
  let writer = @encode.writer(16384, 128, 4) catch {
    _ => return Err(InvalidBundle)
  }
  try {
    @encode.begin_object(writer)
    @encode.key(writer, "bundle_name")
    @encode.string_value(writer, value.bundle_name)
    @encode.key(writer, "components")
    @encode.begin_array(writer)
    for component in value.components {
      @encode.begin_object(writer)
      @encode.key(writer, "bytes")
      @encode.string_value(writer, component.bytes.to_string())
      @encode.key(writer, "cid")
      @encode.string_value(writer, component.cid)
      @encode.key(writer, "role")
      @encode.string_value(writer, component.role)
      @encode.end_object(writer)
    }
    @encode.end_array(writer)
    @encode.key(writer, "connector_registration")
    @encode.string_value(writer, value.connector_registration)
    @encode.key(writer, "connector_revision")
    @encode.string_value(writer, value.connector_revision)
    @encode.key(writer, "issuer_authority")
    @encode.string_value(writer, value.issuer_authority)
    @encode.key(writer, "revision")
    @encode.string_value(writer, value.revision)
    @encode.key(writer, "strategy_revision")
    @encode.string_value(writer, value.strategy_revision)
    @encode.key(writer, "target_triple")
    @encode.string_value(writer, value.target_triple)
    @encode.key(writer, "version")
    @encode.string_value(writer, "actql-remote-runtime-bundle/0.1")
    @encode.end_object(writer)
    Ok(@encode.finish(writer))
  } catch {
    _ => Err(InvalidBundle)
  }
}

///|
fn manifest_identity(
  value : RemoteBundleManifest,
) -> Result[String, RemoteBundleIssue] {
  let body = match manifest_body(value) {
    Ok(body) => body
    Err(issue) => return Err(issue)
  }
  match @sha.text_hex(body) {
    Ok(digest) => Ok("sha256:" + digest)
    Err(_) => Err(InvalidBundle)
  }
}

///|
pub fn prepare_bundle_manifest(
  issuer_authority : String,
  bundle_name : String,
  revision : String,
  target_triple : String,
  component_cid : String,
  component_bytes : Int64,
  connector_registration : String,
  connector_revision : String,
  strategy_revision : String,
) -> Result[RemoteBundleManifest, RemoteBundleIssue] {
  prepare_bundle_manifest_components(
    issuer_authority,
    bundle_name,
    revision,
    target_triple,
    [
      prepare_bundle_component(
        "runtime_executable", component_cid, component_bytes,
      ),
    ],
    connector_registration,
    connector_revision,
    strategy_revision,
  )
}

///|
pub fn prepare_bundle_component(
  role : String,
  cid : String,
  bytes : Int64,
) -> RemoteBundleComponent {
  { role, cid, bytes, }
}

///|
pub fn prepare_bundle_manifest_components(
  issuer_authority : String,
  bundle_name : String,
  revision : String,
  target_triple : String,
  components : Array[RemoteBundleComponent],
  connector_registration : String,
  connector_revision : String,
  strategy_revision : String,
) -> Result[RemoteBundleManifest, RemoteBundleIssue] {
  prepare_bundle_manifest_components_view(
    issuer_authority, bundle_name, revision, target_triple, components, connector_registration,
    connector_revision, strategy_revision,
  )
}

///|
pub fn prepare_bundle_manifest_components_view(
  issuer_authority : String,
  bundle_name : String,
  revision : String,
  target_triple : String,
  components : ArrayView[RemoteBundleComponent],
  connector_registration : String,
  connector_revision : String,
  strategy_revision : String,
) -> Result[RemoteBundleManifest, RemoteBundleIssue] {
  let mut primary : RemoteBundleComponent? = None
  for component in components {
    if component.role == "runtime_executable" {
      primary = Some(component)
    }
  }
  guard primary is Some(executable) else { return Err(InvalidBundle) }
  let pending : RemoteBundleManifest = {
    issuer_authority,
    bundle_name,
    revision,
    target_triple,
    component_cid: executable.cid,
    component_bytes: executable.bytes,
    components: Array::makei(components.length(), index => components[index]),
    connector_registration,
    connector_revision,
    strategy_revision,
    runtime_bundle_cid: "pending",
  }
  if !valid_manifest(pending) {
    return Err(InvalidBundle)
  }
  let identity = match manifest_identity(pending) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  Ok({ ..pending, runtime_bundle_cid: identity, })
}

///|
pub fn bundle_manifest_identity(value : RemoteBundleManifest) -> String {
  value.runtime_bundle_cid
}

///|
pub fn bundle_manifest_json(
  value : RemoteBundleManifest,
) -> Result[String, RemoteBundleIssue] {
  if !valid_manifest(value) {
    return Err(InvalidBundle)
  }
  let identity = match manifest_identity(value) {
    Ok(result) => result
    Err(issue) => return Err(issue)
  }
  if identity != value.runtime_bundle_cid {
    return Err(BundleIdentityMismatch)
  }
  manifest_body(value)
}

///|
priv suberror RemoteBundleDecodeStop {
  RemoteBundleDecodeStop
}

///|
fn[T] decoded(
  value : Result[T, @decode.Issue],
) -> T raise RemoteBundleDecodeStop {
  match value {
    Ok(result) => result
    Err(_) => raise RemoteBundleDecodeStop
  }
}

///|
fn field(
  object : @decode.ObjectView,
  key : String,
) -> String raise RemoteBundleDecodeStop {
  decoded(@decode.text(decoded(@decode.required(object, key))))
}

///|
fn nonnegative_int64(value : String) -> Int64 raise RemoteBundleDecodeStop {
  if value.is_empty() {
    raise RemoteBundleDecodeStop
  }
  let mut result = 0L
  for index = 0; index < value.length(); index = index + 1 {
    let digit = value[index].to_int() - 48
    if digit < 0 ||
      digit > 9 ||
      result > (9223372036854775807L - digit.to_int64()) / 10L {
      raise RemoteBundleDecodeStop
    }
    result = result * 10L + digit.to_int64()
  }
  result
}

///|
pub fn admit_bundle_manifest_json(
  body : String,
  claimed_runtime_bundle_cid : String,
) -> Result[RemoteBundleManifest, RemoteBundleIssue] {
  try {
    let node = match
      @source.parse_json_bytes(@utf8.encode(body), {
        max_input_bytes: 16384,
        max_nodes: 128,
        max_depth: 4,
      }) {
      Ok(value) => value
      Err(_) => raise RemoteBundleDecodeStop
    }
    let cursor = decoded(
      @decode.admit(node, {
        max_nodes: 128,
        max_depth: 4,
        max_string_bytes: 16384,
        max_total_string_bytes: 16384,
      }),
    )
    let object = decoded(
      @decode.closed_object(cursor, [
        "bundle_name", "components", "connector_registration", "connector_revision",
        "issuer_authority", "revision", "strategy_revision", "target_triple", "version",
      ]),
    )
    if field(object, "version") != "actql-remote-runtime-bundle/0.1" {
      raise RemoteBundleDecodeStop
    }
    let components_node = decoded(@decode.required(object, "components"))
    let count = match @decode.array_length(components_node) {
      Some(value) if value > 0 && value <= 16 => value
      _ => raise RemoteBundleDecodeStop
    }
    let components : Array[RemoteBundleComponent] = []
    for index in 0..<count {
      let component_object = decoded(
        @decode.closed_object(
          @decode.element_at(components_node, index).unwrap(),
          ["bytes", "cid", "role"],
        ),
      )
      components.push(
        prepare_bundle_component(
          field(component_object, "role"),
          field(component_object, "cid"),
          nonnegative_int64(field(component_object, "bytes")),
        ),
      )
    }
    let manifest = match
      prepare_bundle_manifest_components(
        field(object, "issuer_authority"),
        field(object, "bundle_name"),
        field(object, "revision"),
        field(object, "target_triple"),
        components,
        field(object, "connector_registration"),
        field(object, "connector_revision"),
        field(object, "strategy_revision"),
      ) {
      Ok(value) => value
      Err(_) => raise RemoteBundleDecodeStop
    }
    if bundle_manifest_json(manifest) != Ok(body) {
      raise RemoteBundleDecodeStop
    }
    if manifest.runtime_bundle_cid != claimed_runtime_bundle_cid {
      Err(BundleIdentityMismatch)
    } else {
      Ok(manifest)
    }
  } catch {
    RemoteBundleDecodeStop => Err(InvalidBundle)
  }
}

///|
/// Connector and strategy coordinates carried by this runtime manifest.
pub fn bundle_manifest_registration(
  manifest : RemoteBundleManifest,
) -> (String, String, String) {
  (
    manifest.connector_registration,
    manifest.connector_revision,
    manifest.strategy_revision,
  )
}

///|
pub fn bundle_manifest_matches_runtime_registration(
  manifest : RemoteBundleManifest,
  connector_registration : String,
  connector_revision : String,
  strategy_revision : String,
) -> Bool {
  manifest.connector_registration == connector_registration &&
  manifest.connector_revision == connector_revision &&
  manifest.strategy_revision == strategy_revision
}

///|
pub fn bundle_manifest_projection(
  value : RemoteBundleManifest,
) -> Array[String] {
  project_bundle_manifest(value, Array::makei)
}

///|
pub fn bundle_manifest_projection_fixed(
  value : RemoteBundleManifest,
) -> FixedArray[String] {
  project_bundle_manifest(value, FixedArray::makei)
}

///|
fn[Projection] project_bundle_manifest(
  value : RemoteBundleManifest,
  collect : (Int32, (Int32) -> String) -> Projection,
) -> Projection {
  collect(10, index => {
    match index {
      0 => value.runtime_bundle_cid
      1 => value.issuer_authority
      2 => value.bundle_name
      3 => value.revision
      4 => value.target_triple
      5 => value.component_cid
      6 => value.component_bytes.to_string()
      7 => value.connector_registration
      8 => value.connector_revision
      9 => value.strategy_revision
      _ => panic()
    }
  })
}

///|
pub fn bundle_manifest_component(
  value : RemoteBundleManifest,
  role : String,
) -> RemoteBundleComponent? {
  for component in value.components {
    if component.role == role {
      return Some(component)
    }
  }
  None
}

///|
pub fn bundle_manifest_component_count(value : RemoteBundleManifest) -> Int32 {
  value.components.length()
}

///|
pub fn bundle_component_projection(
  value : RemoteBundleComponent,
) -> Array[String] {
  project_bundle_component(value, (role, cid, bytes) => [role, cid, bytes])
}

///|
pub fn bundle_component_projection_fixed(
  value : RemoteBundleComponent,
) -> FixedArray[String] {
  project_bundle_component(value, (role, cid, bytes) => [role, cid, bytes])
}

///|
fn[Projection] project_bundle_component(
  value : RemoteBundleComponent,
  collect : (String, String, String) -> Projection,
) -> Projection {
  collect(value.role, value.cid, value.bytes.to_string())
}

///|
pub fn bundle_manifest_components_projection(
  value : RemoteBundleManifest,
) -> Array[Array[String]] {
  value.components.map(bundle_component_projection)
}

///|
pub fn bundle_manifest_components_projection_fixed(
  value : RemoteBundleManifest,
) -> FixedArray[FixedArray[String]] {
  FixedArray::makei(value.components.length(), index => {
    bundle_component_projection_fixed(value.components[index])
  })
}

///|
fn valid_signature(value : String) -> Bool {
  if value.length() != 86 {
    return false
  }
  for character in value.iter() {
    if !((character >= 'a' && character <= 'z') ||
      (character >= 'A' && character <= 'Z') ||
      (character >= '0' && character <= '9') ||
      character == '-' ||
      character == '_') {
      return false
    }
  }
  let terminal = value[value.length() - 1]
  terminal == 'A' || terminal == 'Q' || terminal == 'g' || terminal == 'w'
}

///|
pub fn bundle_signature_preimage(
  manifest : RemoteBundleManifest,
) -> Result[Bytes, RemoteBundleIssue] {
  let body = match bundle_manifest_json(manifest) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  Ok(
    @utf8.encode(
      "actql-remote-runtime-bundle-signature/0.1\u{0000}" +
      manifest.runtime_bundle_cid +
      "\u{0000}" +
      body,
    ),
  )
}

///|
pub fn prepare_bundle_signature_envelope(
  manifest : RemoteBundleManifest,
  key_id : String,
  signature : String,
) -> Result[RemoteBundleSignatureEnvelope, RemoteBundleIssue] {
  if !bounded(key_id, 512) || !valid_signature(signature) {
    return Err(InvalidBundleSignature)
  }
  match bundle_signature_preimage(manifest) {
    Ok(_) => Ok({ manifest, key_id, signature, })
    Err(issue) => Err(issue)
  }
}

///|
pub fn admit_bundle_signature_envelope(
  version : String,
  key_id : String,
  runtime_bundle_cid : String,
  body : String,
  signature : String,
) -> Result[RemoteBundleSignatureEnvelope, RemoteBundleIssue] {
  if version != "actql-remote-runtime-bundle-signature/0.1" {
    return Err(InvalidBundleSignature)
  }
  let manifest = match admit_bundle_manifest_json(body, runtime_bundle_cid) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  prepare_bundle_signature_envelope(manifest, key_id, signature)
}

///|
pub fn bundle_signature_envelope_projection(
  envelope : RemoteBundleSignatureEnvelope,
) -> FixedArray[String] {
  [
    "actql-remote-runtime-bundle-signature/0.1",
    envelope.key_id,
    envelope.manifest.runtime_bundle_cid,
    bundle_manifest_json(envelope.manifest).unwrap(),
    envelope.signature,
    envelope.manifest.issuer_authority,
  ]
}

///|
pub fn bundle_signature_envelope_manifest(
  envelope : RemoteBundleSignatureEnvelope,
) -> RemoteBundleManifest {
  envelope.manifest
}

///|
fn phase_code(value : RemoteBundlePhase) -> Int32 {
  match value {
    BundleInstalled => 0
    BundleActive => 1
    BundleDraining => 2
    BundleReclaimed => 3
  }
}

///|
fn code_phase(value : Int32) -> RemoteBundlePhase? {
  match value {
    0 => Some(BundleInstalled)
    1 => Some(BundleActive)
    2 => Some(BundleDraining)
    3 => Some(BundleReclaimed)
    _ => None
  }
}

///|
pub fn open_bundle_record(value : RemoteBundleManifest) -> RemoteBundleRecord {
  { manifest: value, record_revision: 0, phase: BundleInstalled, owners: 0, }
}

///|
fn transition(
  record : RemoteBundleRecord,
  phase : RemoteBundlePhase,
  owners : Int32,
) -> Result[RemoteBundleTransition, RemoteBundleIssue] {
  if record.record_revision < 0 ||
    record.record_revision >= 2147483647 ||
    record.owners < 0 ||
    owners < 0 {
    return Err(InvalidBundleState)
  }
  Ok({
    record,
    before_revision: record.record_revision,
    before_phase: record.phase,
    before_owners: record.owners,
    after_revision: record.record_revision + 1,
    after_phase: phase,
    after_owners: owners,
  })
}

///|
pub fn prepare_bundle_activate(
  record : RemoteBundleRecord,
) -> Result[RemoteBundleTransition, RemoteBundleIssue] {
  if record.phase != BundleInstalled && record.phase != BundleDraining {
    return Err(InvalidBundleState)
  }
  transition(record, BundleActive, record.owners)
}

///|
pub fn prepare_bundle_drain(
  record : RemoteBundleRecord,
) -> Result[RemoteBundleTransition, RemoteBundleIssue] {
  if record.phase != BundleActive {
    return Err(InvalidBundleState)
  }
  transition(record, BundleDraining, record.owners)
}

///|
/// Prepare an explicit active-binding removal. The environment Store supplies
/// its durable active binding, while MoonBit owns whether that binding permits
/// the lifecycle transition.
pub fn prepare_active_bundle_drain(
  active_bundle_cid : String?,
  record : RemoteBundleRecord,
) -> Result[RemoteBundleTransition, RemoteBundleIssue] {
  guard active_bundle_cid is Some(active) &&
    active == record.manifest.runtime_bundle_cid else {
    return Err(InvalidBundleState)
  }
  prepare_bundle_drain(record)
}

///|
pub fn prepare_bundle_retain(
  record : RemoteBundleRecord,
  max_owners : Int32,
) -> Result[RemoteBundleTransition, RemoteBundleIssue] {
  if max_owners < 0 || record.phase != BundleActive {
    return Err(InvalidBundleState)
  }
  if record.owners >= max_owners {
    return Err(BundleOwnerLimit)
  }
  transition(record, record.phase, record.owners + 1)
}

///|
pub fn prepare_active_bundle_retain(
  active_bundle_cid : String?,
  record : RemoteBundleRecord,
  max_owners : Int32,
) -> Result[RemoteBundleTransition, RemoteBundleIssue] {
  guard active_bundle_cid is Some(active) &&
    active == record.manifest.runtime_bundle_cid else {
    return Err(InvalidBundleState)
  }
  prepare_bundle_retain(record, max_owners)
}

///|
pub fn prepare_bundle_release(
  record : RemoteBundleRecord,
) -> Result[RemoteBundleTransition, RemoteBundleIssue] {
  if record.phase == BundleReclaimed || record.owners <= 0 {
    return Err(InvalidBundleState)
  }
  transition(record, record.phase, record.owners - 1)
}

///|
pub fn prepare_bundle_reclaim(
  record : RemoteBundleRecord,
) -> Result[RemoteBundleTransition, RemoteBundleIssue] {
  if record.owners != 0 ||
    (record.phase != BundleInstalled && record.phase != BundleDraining) {
    return Err(InvalidBundleState)
  }
  transition(record, BundleReclaimed, 0)
}

///|
pub fn prepare_inactive_bundle_reclaim(
  active_bundle_cid : String?,
  record : RemoteBundleRecord,
) -> Result[RemoteBundleTransition, RemoteBundleIssue] {
  if active_bundle_cid == Some(record.manifest.runtime_bundle_cid) {
    return Err(InvalidBundleState)
  }
  prepare_bundle_reclaim(record)
}

///|
/// Prepare the complete state change for selecting a different active bundle.
/// A physical Store may choose its own transaction mechanism, but it cannot
/// omit draining the prior active record or activate an ineligible target.
pub fn prepare_bundle_activation(
  current : RemoteBundleRecord?,
  target : RemoteBundleRecord,
) -> Result[RemoteBundleActivation, RemoteBundleIssue] {
  let target_cid = target.manifest.runtime_bundle_cid
  let prior = match current {
    Some(value) => {
      if value.manifest.runtime_bundle_cid == target_cid {
        return Err(InvalidBundleState)
      }
      match prepare_bundle_drain(value) {
        Ok(transition) => Some(transition)
        Err(issue) => return Err(issue)
      }
    }
    None => None
  }
  match prepare_bundle_activate(target) {
    Ok(activation) => Ok({ current: prior, target: activation, })
    Err(issue) => Err(issue)
  }
}

///|
pub fn bundle_activation_transition_count(
  value : RemoteBundleActivation,
) -> Int32 {
  if value.current is Some(_) {
    2
  } else {
    1
  }
}

///|
pub fn bundle_activation_transition_at(
  value : RemoteBundleActivation,
  index : Int32,
) -> Result[RemoteBundleTransition, RemoteBundleIssue] {
  match (value.current, index) {
    (Some(current), 0) => Ok(current)
    (Some(_), 1) => Ok(value.target)
    (None, 0) => Ok(value.target)
    _ => Err(InvalidBundleState)
  }
}

///|
fn transition_state(value : RemoteBundleTransition) -> Int32 {
  let record = value.record
  if record.record_revision == value.before_revision &&
    record.phase == value.before_phase &&
    record.owners == value.before_owners {
    0
  } else if record.record_revision == value.after_revision &&
    record.phase == value.after_phase &&
    record.owners == value.after_owners {
    1
  } else {
    -1
  }
}

///|
/// Commit an activation only after its entire durable transaction succeeds.
/// Mixed before/after state is rejected so a retry cannot silently accept a
/// partially applied active-bundle switch.
pub fn commit_bundle_activation(
  value : RemoteBundleActivation,
  durable : Bool,
) -> Result[RemoteBundleRecord, RemoteBundleIssue] {
  if !durable {
    return Err(BundleTransitionNotDurable)
  }
  let target_state = transition_state(value.target)
  if target_state < 0 {
    return Err(InvalidBundleState)
  }
  let current_state = match value.current {
    Some(current) => transition_state(current)
    None => target_state
  }
  if current_state < 0 || current_state != target_state {
    return Err(InvalidBundleState)
  }
  if target_state == 1 {
    return Ok(value.target.record)
  }
  match value.current {
    Some(current) =>
      match commit_bundle_transition(current, true) {
        Ok(_) => ()
        Err(issue) => return Err(issue)
      }
    None => ()
  }
  commit_bundle_transition(value.target, true)
}

///|
pub fn bundle_transition_projection(
  value : RemoteBundleTransition,
) -> (Array[String], Array[String]) {
  project_bundle_transition(value, (revision, phase, owners) => {
    [revision, phase, owners]
  })
}

///|
pub fn bundle_transition_projection_fixed(
  value : RemoteBundleTransition,
) -> (FixedArray[String], FixedArray[String]) {
  project_bundle_transition(value, (revision, phase, owners) => {
    [revision, phase, owners]
  })
}

///|
fn[State] project_bundle_transition(
  value : RemoteBundleTransition,
  collect : (String, String, String) -> State,
) -> (State, State) {
  (
    project_bundle_state(
      value.before_revision,
      value.before_phase,
      value.before_owners,
      collect,
    ),
    project_bundle_state(
      value.after_revision,
      value.after_phase,
      value.after_owners,
      collect,
    ),
  )
}

///|
fn[State] project_bundle_state(
  revision : Int32,
  phase : RemoteBundlePhase,
  owners : Int32,
  collect : (String, String, String) -> State,
) -> State {
  collect(
    revision.to_string(),
    phase_code(phase).to_string(),
    owners.to_string(),
  )
}

///|
pub fn bundle_transition_key(value : RemoteBundleTransition) -> String {
  value.record.manifest.runtime_bundle_cid
}

///|
pub fn commit_bundle_transition(
  value : RemoteBundleTransition,
  durable : Bool,
) -> Result[RemoteBundleRecord, RemoteBundleIssue] {
  if !durable {
    return Err(BundleTransitionNotDurable)
  }
  let record = value.record
  if record.record_revision == value.after_revision &&
    record.phase == value.after_phase &&
    record.owners == value.after_owners {
    return Ok(record)
  }
  if record.record_revision != value.before_revision ||
    record.phase != value.before_phase ||
    record.owners != value.before_owners {
    return Err(InvalidBundleState)
  }
  record.record_revision = value.after_revision
  record.phase = value.after_phase
  record.owners = value.after_owners
  Ok(record)
}

///|
pub fn bundle_record_projection(value : RemoteBundleRecord) -> Array[String] {
  project_bundle_state(value.record_revision, value.phase, value.owners, (
    revision,
    phase,
    owners,
  ) => [revision, phase, owners])
}

///|
pub fn bundle_record_projection_fixed(
  value : RemoteBundleRecord,
) -> FixedArray[String] {
  project_bundle_state(value.record_revision, value.phase, value.owners, (
    revision,
    phase,
    owners,
  ) => [revision, phase, owners])
}

///|
pub fn restore_bundle_record(
  manifest : RemoteBundleManifest,
  revision : Int32,
  phase : Int32,
  owners : Int32,
) -> Result[RemoteBundleRecord, RemoteBundleIssue] {
  guard code_phase(phase) is Some(restored_phase) else {
    return Err(InvalidBundleState)
  }
  if revision < 0 ||
    owners < 0 ||
    (restored_phase == BundleReclaimed && owners != 0) {
    return Err(InvalidBundleState)
  }
  Ok({ manifest, record_revision: revision, phase: restored_phase, owners, })
}
