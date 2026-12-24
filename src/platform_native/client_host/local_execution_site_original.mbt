///|
fn admit_native_local_public_host_configuration(
  wire : Bytes,
) -> Result[@host.ClientHostSignerConfiguration, NativeLocalAdoptionIssue] {
  let text = @utf8.decode(wire) catch { _ => return Err(Encoding) }
  @host.admit_client_host_signer_configuration(
    text, local_public_host_read_limits,
  ).map_err(native_local_host_configuration_issue)
}

///|
fn admit_native_local_site_host_configuration(
  wire : Bytes,
  calendar_selected : Bool,
) -> Result[@host.ClientHostSignerConfiguration?, NativeLocalAdoptionIssue] {
  let text = @utf8.decode(wire) catch { _ => return Err(Encoding) }
  @host.admit_client_site_host_configuration(
    text,
    local_public_host_read_limits,
    calendar_selected~,
  )
  .map(configuration => {
    configuration.filter(value => value.execution_site_files() is Some(_))
  })
  .map_err(native_local_host_configuration_issue)
}

///|
let local_public_host_read_limits : @host.ClientHostSignerReadLimits = {
  max_wire_bytes: 65536,
  max_nodes: 1024,
  max_depth: 16,
  max_signers: 64,
}

///|
fn native_local_host_configuration_issue(
  issue : @host.ClientHostSignerConfigurationIssue,
) -> NativeLocalAdoptionIssue {
  match issue {
    @host.HostSignerConfigurationLimit => ConfigurationLimit
    @host.InvalidHostSignerConfiguration => InvalidInput
  }
}

///|
/// Local adoption of one exact Site generation and its signed runtime.
/// Network operations still require the gateway's authenticated peer.
pub struct NativeLocalExecutionSite {
  binding : @remote_site.SiteJournalBinding
  manifest : @bundle.RemoteBundleManifest
  priv trust : Array[@runtime_bundle.NativeRuntimeBundleTrust]
  receiver_registration : @host.ClientHostExecutionSiteReceiverRegistration?
  file_producer : NativeLocalFileProducer?
}

///|
priv struct NativeLocalFileReceiverRegistration {
  site : @host.ClientCapturedSiteRegistration
  capability : @remote_site.RemoteExecutionCapability
  issuer : @remote_site.RemoteEvidenceIssuer
  budget : @remote_site.RemoteDispatchBudget
}

///|
fn NativeLocalExecutionSite::file_receiver_registration(
  self : Self,
) -> Result[NativeLocalFileReceiverRegistration?, NativeLocalAdoptionIssue] {
  guard self.receiver_registration
    is Some(
      { operation_capability_cid, issuer_capability_cid, budget: Some(budget), },
    ) else {
    return Ok(None)
  }
  let (connector_registration, connector_revision, strategy_revision) = @bundle.bundle_manifest_registration(
    self.manifest,
  )
  let binding = self.binding
  @remote_site.project_adopted_remote_managed_registration(
    binding,
    self.manifest,
    operation_capability_cid,
    issuer_capability_cid,
  )
  .map_err(_ => NativeLocalAdoptionIssue::InvalidInput)
  .map(pair => {
    let (capability, issuer) = pair
    Some({
      site: {
        destination: {
          site_key: binding.site_key,
          site_generation: binding.site_generation,
          runtime_bundle_cid: binding.runtime_revision,
        },
        connector_registration,
        connector_revision,
        strategy_revision,
        budget_cid: @remote_site.remote_dispatch_budget_cid(budget),
        evidence_issuer_capability_cid: issuer_capability_cid,
        grant_cid: operation_capability_cid,
      },
      capability,
      issuer,
      budget,
    })
  })
}

///|
fn execution_site_bundle_selection(
  files : @host.ClientHostExecutionSiteFiles,
) -> (String, String, String, String, String) {
  (
    files.bundle_manifest,
    files.bundle_signature,
    files.bundle_trust,
    files.signature_key_id,
    files.target_triple,
  )
}

///|
fn admit_original_execution_site(
  select : (String) -> Result[Bytes, NativeLocalAdoptionIssue],
  files : @host.ClientHostExecutionSiteFiles,
  crypto : @crypto.Library,
  verified~ : (@host.ClientHostExecutionSiteFiles, NativeLocalExecutionSite)? = None,
) -> Result[NativeLocalExecutionSite, NativeLocalAdoptionIssue] {
  let select_text = name => {
    select(name).bind(body => {
      Ok(@utf8.decode(body) catch { _ => return Err(Encoding) })
    })
  }
  let binding = match
    select_text(files.site_binding).bind(wire => {
      @remote_site.admit_site_journal_binding_json(wire).map_err(_ => {
        InvalidInput
      })
    }) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if verified is Some((original_files, original)) &&
    original.binding.runtime_revision == binding.runtime_revision &&
    execution_site_bundle_selection(original_files) ==
    execution_site_bundle_selection(files) {
    return Ok({
      binding,
      manifest: original.manifest,
      trust: original.trust,
      receiver_registration: None,
      file_producer: None,
    })
  }
  let manifest = match select_text(files.bundle_manifest) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let signature = match select_text(files.bundle_signature) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let trust = match
    select(files.bundle_trust).bind(body => {
      @runtime_bundle.read_native_runtime_bundle_trust(body, (name, maximum) => {
        match select(name) {
          Ok(key) if key.length().to_int64() <= maximum =>
            Some(@utf8.decode(key) catch { _ => return None })
          _ => None
        }
      }).map_err(_ => InvalidInput)
    }) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  @runtime_bundle.admit_signed_bundle(
    crypto,
    trust.map(entry => entry.authority),
    "actql-remote-runtime-bundle-signature/0.1",
    files.signature_key_id,
    binding.runtime_revision,
    manifest,
    signature,
    files.target_triple,
  )
  .map(manifest => {
    binding,
    manifest,
    trust,
    receiver_registration: None,
    file_producer: None,
  })
  .map_err(issue => {
    match issue {
      @runtime_bundle.Signature(physical) => Crypto(physical)
      _ => InvalidInput
    }
  })
}

///|
fn NativeLocalHostConnection::execution_site_configuration_original(
  self : Self,
) -> Result[@host.ClientHostSignerConfiguration?, NativeLocalAdoptionIssue] {
  // The enclosing Read has already checked the adopted settings original.
  self.session.settings.execution_site_host
}

///|
pub(all) enum NativeLocalFileSitePlacementIssue {
  Original(NativeLocalAdoptionIssue)
  GatewayUnavailable
}

///|
/// A new File Run may use the Local driver without an installed gateway only
/// when the adopted Host did not select separate-Site File placement.
pub fn NativeLocalJournalCapture::require_file_site_placement_in_original_read(
  self : Self,
) -> Result[Unit, NativeLocalFileSitePlacementIssue] {
  let required = self.with_current_adoption_material_in_original_read((
    host,
    _,
    _,
  ) => {
    if self.file_site_placement is Some(_) {
      return Ok(false)
    }
    host
    .execution_site_configuration_original()
    .map(configuration => {
      configuration is Some(original) && original.selects_file_site_placement()
    })
  })
  match required {
    Ok(false) => Ok(())
    Ok(true) => Err(GatewayUnavailable)
    Err(issue) => Err(Original(issue))
  }
}

///|
fn NativeLocalJournalCapture::admit_execution_site_original(
  self : Self,
  host : NativeLocalHostConnection,
  material : @host.ClientLocalAdoptedHostMaterial[
    @sqlite.Database,
    NativeLocalAdoptionIssue,
  ],
  configuration : @host.ClientHostSignerConfiguration,
) -> Result[NativeLocalExecutionSite?, NativeLocalAdoptionIssue] {
  guard configuration.execution_site_files() is Some(files) else {
    return Ok(None)
  }
  let select = (name : String) => host.session.selected_configuration(name)
  admit_original_execution_site(select, files, self.crypto).bind(original => {
    let site = {
      ..original,
      receiver_registration: configuration.execution_site_receiver_registration(),
    }
    guard configuration.file_producer_selection() is Some(producer) else {
      return Ok(Some(site))
    }
    let authority = match producer.coordinator_authority {
      Some(pinned) => Ok(pinned)
      None => self.file_site_coordinator_scope_in_original_read(host, material)
    }
    authority.bind(coordinator_authority => {
      admit_original_execution_site(
        select,
        producer.site,
        self.crypto,
        verified=Some((files, site)),
      )
      .bind(source => {
        admit_original_file_producer(
          source, site, producer, coordinator_authority,
        )
      })
      .map(file_producer => {
        Some({ ..site, file_producer: Some(file_producer), })
      })
    })
  })
}

///|
/// The configured Host and the Local Host expose their original submission
/// scope through the same Read used to select the Site.
fn NativeLocalJournalCapture::file_site_coordinator_scope_in_original_read(
  self : Self,
  host : NativeLocalHostConnection,
  material : @host.ClientLocalAdoptedHostMaterial[
    @sqlite.Database,
    NativeLocalAdoptionIssue,
  ],
) -> Result[String, NativeLocalAdoptionIssue] {
  if host.configured_https_policy is Some(policy) {
    return Ok(@host.client_local_node_values_installed_scope_cid(policy))
  }
  let (principal, connection) = match self.retained_operator_settings() {
    Some((settings, _, _)) => (settings.principal, settings.connection)
    None => @host.client_local_product_default_control()
  }
  self.operation_scope(host, material, principal, connection)
}

///|
/// Verify the signed runtime bundle named by the Site Journal binding while
/// borrowing the exact administrator originals from the same adoption Read.
pub fn NativeLocalJournalCapture::execution_site_in_original_read(
  self : Self,
) -> Result[NativeLocalExecutionSite?, NativeLocalAdoptionIssue] {
  self.with_current_adoption_material_in_original_read((host, material, _) => {
    host
    .execution_site_configuration_original()
    .bind(configuration => {
      match configuration {
        Some(value) => self.admit_execution_site_original(host, material, value)
        None => Ok(None)
      }
    })
  })
}

///|
pub struct NativeLocalSiteGatewayPeer {
  fingerprint : String
  binding : @remote_site.SiteJournalBinding
}

///|
/// The exact outgoing HTTPS endpoint and its source and destination Site peers.
pub struct NativeLocalSiteInputTransfer {
  credentials : @host.ClientHostExecutionSiteInputTransfer
  source : NativeLocalSiteGatewayPeer
  destination : NativeLocalSiteGatewayPeer
}

///|
/// TLS material captured from this Host's adopted originals. The physical
/// listener receives the projected peer keys and generations from this value.
pub struct NativeLocalSiteGatewayOriginal {
  key : String
  cert : String
  ca : String
  peers : FixedArray[NativeLocalSiteGatewayPeer]
  listener : @host.ClientHostExecutionSiteListener?
  input_transfer : NativeLocalSiteInputTransfer?
  output_transfer : @host.ClientHostExecutionSiteOutputTransfer?
}

///|
fn NativeLocalExecutionSite::admit_gateway_credentials(
  self : Self,
  gateway : @host.ClientHostExecutionSiteGatewayCredentials,
  fingerprint : (String) -> String?,
) -> Result[NativeLocalSiteGatewayOriginal, NativeLocalAdoptionIssue] {
  let peers : Array[NativeLocalSiteGatewayPeer] = []
  let mut source = None
  let mut destination = None
  for peer in gateway.peers {
    let binding = match peer.role {
      ExecutionSite => self.binding
      FileProducerSite => {
        guard self.file_producer is Some(original) else {
          return Err(InvalidInput)
        }
        original.binding
      }
    }
    guard fingerprint(peer.certificate) is Some(id) &&
      !id.is_empty() &&
      !peers.any(peer => peer.fingerprint == id) else {
      return Err(InvalidInput)
    }
    let selected = { fingerprint: id, binding, }
    peers.push(selected)
    match peer.role {
      FileProducerSite => source = Some(selected)
      ExecutionSite => destination = Some(selected)
    }
  }
  let input_transfer = match gateway.input_transfer {
    None => None
    Some(credentials) => {
      // The client certificate must authenticate as the already adopted
      // producer. The receiver pin always comes from the adopted Site peer.
      guard source is Some(source) &&
        destination is Some(destination) &&
        fingerprint(credentials.cert) == Some(source.fingerprint) else {
        return Err(InvalidInput)
      }
      Some({ credentials, source, destination, })
    }
  }
  if gateway.output_transfer is Some(output) {
    guard self.receiver_registration is Some(receiver) &&
      output.destination_site_key != self.binding.site_key else {
      return Err(InvalidInput)
    }
    let execution_roles = [
      receiver.operation_capability_cid,
      receiver.issuer_capability_cid,
    ]
    // The adopted execution and issuer roles cannot become return grants.
    if [
        output.source_grant_cid,
        output.destination_grant_cid,
        output.route_capability_cid,
      ].any(cid => execution_roles.contains(cid)) {
      return Err(InvalidInput)
    }
  }
  Ok({
    key: gateway.key,
    cert: gateway.cert,
    ca: gateway.ca,
    peers: FixedArray::makei(peers.length(), index => peers[index]),
    listener: gateway.listener,
    input_transfer,
    output_transfer: gateway.output_transfer,
  })
}

///|
fn NativeLocalHostConnection::admit_execution_site_gateway_original(
  self : Self,
  configuration : @host.ClientHostSignerConfiguration,
  gateway_file : String,
  site : NativeLocalExecutionSite,
  fingerprint : (String) -> String?,
) -> Result[NativeLocalSiteGatewayOriginal, NativeLocalAdoptionIssue] {
  self.session
  .selected_configuration(gateway_file)
  .bind(original => {
    configuration
    .admit_execution_site_gateway_credentials(
      original, local_public_host_read_limits,
    )
    .map_err(native_local_host_configuration_issue)
  })
  .bind(gateway => site.admit_gateway_credentials(gateway, fingerprint))
}
