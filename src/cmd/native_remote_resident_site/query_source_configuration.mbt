///|
/// Admit the installed operator file through the same Source reader as Local.
/// Flags select the physical Site binding and cannot override its Query limits.
fn resident_query_source_receive(
  matches : @argparse.Matches,
  engine_root : String,
  max_file_bytes : Int64,
  contracts? : (String, String),
) -> Result[
  @acquisition_host.ClientQueryReceiveLimits,
  @resident_host.ResidentSourceIssue,
] {
  let name = "source-installation.json"
  let body = load_text(engine_root, name, max_file_bytes) catch {
    _ => return Err(Acquisition(InvalidSource))
  }
  let installed = @local_host.admit_native_local_source_installation(name, body) catch {
    _ => return Err(Acquisition(InvalidSource))
  }
  guard installed is @local_host.Resident(original) &&
    original.settings.sources is [binding] else {
    return Err(Acquisition(InvalidSource))
  }
  let database_path = optional(matches, "source-database").unwrap_or("")
  let database_file = match database_path.rev_find("/") {
    Some(separator) => database_path[separator + 1:].to_owned()
    None => database_path
  }
  let library = resident_source_library(matches) catch {
    _ => return Err(Acquisition(InvalidSource))
  }
  let (query, evidence) = match contracts {
    Some(value) => value
    None =>
      (
        load_text(engine_root, "query-contract.json", max_file_bytes),
        load_text(engine_root, "query-evidence-contract.json", max_file_bytes),
      ) catch {
        _ => return Err(Acquisition(InvalidSource))
      }
  }
  let settings = original.settings
  guard optional(matches, "source-ref") == Some(binding.source_ref) &&
    optional(matches, "source-contract-cid") ==
    Some(binding.source_contract_cid) &&
    binding.database_file == database_file &&
    optional(matches, "source-schema") == Some(binding.database_schema) &&
    optional(matches, "source-table") == Some(binding.table) &&
    library == settings.compute.library &&
    settings.query_contract_body == query &&
    settings.evidence_contract_body == evidence else {
    return Err(ForeignInput)
  }
  Ok((settings.source_engine.query_receive)(settings.compute).limits())
}

///|
fn resident_query_source_ready(
  matches : @argparse.Matches,
) -> Result[Unit, @resident_host.ResidentSourceIssue] {
  let (root, maximum) = (
    required(matches, "engine-root"),
    required_int64(matches, "max-file-bytes"),
  ) catch {
    _ => return Err(Acquisition(InvalidSource))
  }
  resident_query_source_receive(matches, root, maximum).map(_ => ())
}
