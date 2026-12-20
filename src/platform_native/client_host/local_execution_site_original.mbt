///|
fn admit_native_local_public_host_configuration(
  wire : Bytes,
) -> Result[@host.ClientHostSignerConfiguration, NativeLocalAdoptionIssue] {
  let text = @utf8.decode(wire) catch { _ => return Err(Encoding) }
  @host.admit_client_host_signer_configuration(text, {
    max_wire_bytes: 65536,
    max_nodes: 1024,
    max_depth: 16,
    max_signers: 64,
  }).map_err(issue => {
    match issue {
      @host.HostSignerConfigurationLimit => ConfigurationLimit
      @host.InvalidHostSignerConfiguration => InvalidInput
    }
  })
}

///|
/// Local adoption of one exact Site generation and its signed runtime.
/// Network operations still require the gateway's authenticated peer.
pub struct NativeLocalExecutionSite {
  binding : @remote_site.SiteJournalBinding
  manifest : @bundle.RemoteBundleManifest
  file_producer : NativeLocalFileProducer?
}

///|
fn NativeLocalExecutionSite::matches_placement(
  self : Self,
  site_key : String,
  site_generation : Int32,
  runtime_bundle_cid : String,
) -> Bool {
  let binding = self.binding
  binding.site_key == site_key &&
  binding.site_generation == site_generation &&
  binding.runtime_revision == runtime_bundle_cid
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
    return Ok({ binding, manifest: original.manifest, file_producer: None, })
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
  .map(manifest => { binding, manifest, file_producer: None, })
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
  guard self.session.settings.files.iter().any(file => file.name == "host.json") else {
    return Ok(None)
  }
  self.session
  .selected_configuration("host.json")
  .bind(admit_native_local_public_host_configuration)
  .map(value => Some(value))
}

///|
fn NativeLocalHostConnection::admit_execution_site_original(
  self : Self,
  configuration : @host.ClientHostSignerConfiguration,
  crypto : @crypto.Library,
) -> Result[NativeLocalExecutionSite?, NativeLocalAdoptionIssue] {
  guard configuration.execution_site_files() is Some(files) else {
    return Ok(None)
  }
  let select = (name : String) => self.session.selected_configuration(name)
  admit_original_execution_site(select, files, crypto).bind(site => {
    guard configuration.file_producer_selection() is Some(producer) else {
      return Ok(Some(site))
    }
    admit_original_execution_site(
      select,
      producer.site,
      crypto,
      verified=Some((files, site)),
    )
    .bind(source => admit_original_file_producer(source, site, producer))
    .map(file_producer => Some({ ..site, file_producer: Some(file_producer), }))
  })
}

///|
fn NativeLocalHostConnection::execution_site_original(
  self : Self,
  crypto : @crypto.Library,
) -> Result[NativeLocalExecutionSite?, NativeLocalAdoptionIssue] {
  self
  .execution_site_configuration_original()
  .bind(configuration => {
    match configuration {
      Some(value) => self.admit_execution_site_original(value, crypto)
      None => Ok(None)
    }
  })
}

///|
/// Verify the signed runtime bundle named by the Site Journal binding while
/// borrowing the exact administrator originals from the same adoption Read.
pub fn NativeLocalJournalCapture::execution_site_in_original_read(
  self : Self,
) -> Result[NativeLocalExecutionSite?, NativeLocalAdoptionIssue] {
  self.with_current_adoption_material_in_original_read((host, _, _) => {
    host.execution_site_original(self.crypto)
  })
}

///|
pub struct NativeLocalSiteGatewayPeer {
  fingerprint : String
  binding : @remote_site.SiteJournalBinding
}

///|
/// TLS material captured from this Host's adopted originals. The physical
/// listener receives the projected peer keys and generations from this value.
pub struct NativeLocalSiteGatewayOriginal {
  key : Bytes
  cert : Bytes
  ca : Bytes
  peers : FixedArray[NativeLocalSiteGatewayPeer]
}

///|
fn NativeLocalHostConnection::site_gateway_original(
  self : Self,
  gateway : @host.ClientHostExecutionSiteGatewayFiles,
  site : NativeLocalExecutionSite,
  fingerprint : (Bytes) -> String?,
) -> Result[NativeLocalSiteGatewayOriginal, NativeLocalAdoptionIssue] {
  let peers : Array[NativeLocalSiteGatewayPeer] = []
  for peer in gateway.peers {
    let binding = match peer.role {
      ExecutionSite => site.binding
      FileProducerSite => {
        guard site.file_producer is Some(original) else {
          return Err(InvalidInput)
        }
        original.binding
      }
    }
    let certificate = match
      self.session.selected_configuration(peer.certificate) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    guard fingerprint(certificate) is Some(id) &&
      !id.is_empty() &&
      !peers.any(peer => peer.fingerprint == id) else {
      return Err(InvalidInput)
    }
    peers.push({ fingerprint: id, binding, })
  }
  self.session
  .selected_configuration(gateway.key)
  .bind(key => {
    self.session
    .selected_configuration(gateway.cert)
    .bind(cert => {
      self.session
      .selected_configuration(gateway.ca)
      .map(ca => {
        key,
        cert,
        ca,
        peers: FixedArray::makei(peers.length(), index => peers[index]),
      })
    })
  })
}

///|
/// Bind the physical certificate fingerprint to the adopted Site before the
/// original Read is returned. The callback only parses the given certificate.
pub fn NativeLocalJournalCapture::site_gateway_in_original_read(
  self : Self,
  fingerprint : (Bytes) -> String?,
) -> Result[NativeLocalSiteGatewayOriginal?, NativeLocalAdoptionIssue] {
  self.with_current_adoption_material_in_original_read((host, _, _) => {
    host
    .execution_site_configuration_original()
    .bind(configuration => {
      guard configuration is Some(configuration) &&
        configuration.execution_site_gateway_files() is Some(gateway) else {
        return Ok(None)
      }
      host
      .admit_execution_site_original(configuration, self.crypto)
      .bind(site => {
        guard site is Some(site) else { return Err(InvalidInput) }
        host
        .site_gateway_original(gateway, site, fingerprint)
        .map(value => Some(value))
      })
    })
  })
}
