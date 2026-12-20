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
fn NativeLocalHostConnection::execution_site_original(
  self : Self,
  crypto : @crypto.Library,
) -> Result[NativeLocalExecutionSite?, NativeLocalAdoptionIssue] {
  guard self.session.settings.files.iter().any(file => file.name == "host.json") else {
    return Ok(None)
  }
  let select = (name : String) => self.session.selected_configuration(name)
  select("host.json")
  .bind(admit_native_local_public_host_configuration)
  .bind(configuration => {
    guard configuration.execution_site_files() is Some(files) else {
      return Ok(None)
    }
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
      .map(file_producer => {
        Some({ ..site, file_producer: Some(file_producer), })
      })
    })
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
