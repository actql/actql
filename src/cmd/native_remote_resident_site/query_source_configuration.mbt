///|
priv struct ResidentInstalledQuerySource {
  root : String
  binding : @local_host.NativeLocalResidentSourceBinding
  settings : @local_host.NativeLocalResidentSourceSettings
  receive : @acquisition_host.ClientQueryReceiveLimits
}

///|
/// One operator original per control or holder process. A refused read keeps
/// its cleanup owner until the original file acquisition has been returned.
fn read_resident_source_installation(
  matches : @argparse.Matches,
) -> Result[ResidentInstalledQuerySource, @resident_host.ResidentSourceIssue] {
  guard optional(matches, "engine-root") is Some(root) else {
    return Err(SourceInstallationMissing)
  }
  let maximum = required_int64(matches, "max-file-bytes") catch {
    _ => return Err(SourceInstallationInvalid)
  }
  let name = "source-installation.json"
  let body = match
    @bounded_files.read_bounded_text_file_with_custody(root, name, maximum) {
    Ok(value) => value
    Err(original) => {
      let issue = original.issue()
      while original.retry_cleanup() is Err(_) {
        resident_control_diagnostic_ffi(5)
        wait_resident_initial_cleanup()
      }
      return Err(
        match issue {
          Missing => SourceInstallationMissing
          _ => SourceInstallationInvalid
        },
      )
    }
  }
  let installed = @local_host.admit_native_local_source_installation(name, body) catch {
    _ => return Err(SourceInstallationInvalid)
  }
  guard installed.registered_engine() is Some(original) &&
    original.settings.sources is [binding] else {
    return Err(SourceInstallationInvalid)
  }
  let settings = original.settings
  Ok({
    root,
    binding,
    settings,
    receive: (settings.source_engine.query_receive)(settings.compute).limits(),
  })
}

///|
/// The checked Source identity, database member and receiver all belong to the
/// same admitted installation. The fragment is the existing Compute original.
fn source_configuration(
  matches : @argparse.Matches,
  original : ResidentInstalledQuerySource,
) -> Result[
  @resident_host.ResidentQuerySource,
  @resident_host.ResidentSourceIssue,
] raise CommandStop {
  let { root, binding, settings, receive, } = original
  let fragment = load_text(
    root,
    "fragment.json",
    required_int64(matches, "max-file-bytes"),
  ) catch {
    _ => return Err(SourceInstallationInvalid)
  }
  guard (settings.source_engine.load)(settings.compute.library)
    is Some(physical) else {
    return Err(SourceInstallationInvalid)
  }
  let source = binding.physical_source(settings, physical, root, fragment)
  Ok({
    configuration: {
      ..source,
      retained_output_root: optional(matches, "retained-input-root"),
      ledger: {
        ..source.ledger,
        transfer_bytes: Int64::min(
          source.ledger.transfer_bytes,
          required_int64(matches, "max-output-bytes"),
        ),
        retained_bytes: Int64::min(
          source.ledger.retained_bytes,
          required_int64(matches, "budget-retained-bytes"),
        ),
        execution_bytes: Int64::min(
          source.ledger.execution_bytes,
          required_int64(matches, "budget-execution-bytes"),
        ),
      },
    },
    receive,
  })
}
