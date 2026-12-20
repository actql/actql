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
/// Documents lent by the adopted administrator, before Site authentication.
pub struct NativeLocalExecutionSiteOriginals {
  site_binding : Bytes
  bundle_manifest : Bytes
  bundle_signature : Bytes
  bundle_trust : Array[@runtime_bundle.NativeRuntimeBundleTrust]
}

///|
/// Borrow the selected originals from the same current adoption Read.
/// The names identify files captured during adoption; no path is opened here.
pub fn NativeLocalJournalCapture::execution_site_originals_in_original_read(
  self : Self,
) -> Result[NativeLocalExecutionSiteOriginals?, NativeLocalAdoptionIssue] {
  self.with_current_adoption_material_in_original_read((host, _, _) => {
    guard host.session.settings.files
      .iter()
      .any(file => file.name == "host.json") else {
      return Ok(None)
    }
    let select = (name : String) => host.session.selected_configuration(name)
    let configuration = select("host.json").bind(
      admit_native_local_public_host_configuration,
    )
    match configuration {
      Err(issue) => Err(issue)
      Ok(configuration) => {
        guard configuration.execution_site_files() is Some(files) else {
          return Ok(None)
        }
        select(files.site_binding).bind(site_binding => {
          select(files.bundle_manifest).bind(bundle_manifest => {
            select(files.bundle_signature).bind(bundle_signature => {
              select(files.bundle_trust)
              .bind(trust => {
                @runtime_bundle.read_native_runtime_bundle_trust(trust, (
                  name,
                  maximum,
                ) => {
                  match select(name) {
                    Ok(key) if key.length().to_int64() <= maximum =>
                      Some(@utf8.decode(key) catch { _ => return None })
                    _ => None
                  }
                }).map_err(_ => InvalidInput)
              })
              .map(bundle_trust => {
                Some({
                  site_binding,
                  bundle_manifest,
                  bundle_signature,
                  bundle_trust,
                })
              })
            })
          })
        })
      }
    }
  })
}
