///|
/// The finite profile and named SDK selection from one adopted configuration.
struct ClientLocalNodeValuesInstalledPolicy {
  profile : ClientLocalRunPolicyProfile
  result_policy : @publication.CapturedEffectDependencyBody
  read : @publication.LocalSDKResultReadSelection
  adoption_cid : String
  authority_scope_cid : String
}

///|
pub fn select_client_local_node_values_installed_policy(
  installation : ClientLocalJournalInstallationOriginal,
  originals : ClientLocalProductCommonOriginals,
  profile_wire : Bytes,
  sdk_read_wire : Bytes,
  principal : String,
  connection : String,
  adoption : Bytes,
) -> Result[
  (ClientLocalNodeValuesInstalledPolicy, String),
  ClientLocalRunPolicyProfileIssue,
] {
  guard adoption.length() > 0 &&
    adoption.length() <= 8192 &&
    profile_wire.length() > 0 &&
    profile_wire.length() <= 8192 &&
    sdk_read_wire.length() > 0 &&
    sdk_read_wire.length() <= 8192 else {
    return Err(InvalidOriginal)
  }
  let profile_text = @utf8.decode(profile_wire) catch {
    _ => return Err(InvalidOriginal)
  }
  let read_text = @utf8.decode(sdk_read_wire) catch {
    _ => return Err(InvalidOriginal)
  }
  let (profile, result_policy) = match
    admit_client_local_run_policy_profile_with_result(profile_text, originals) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard @publication.admit_local_sdk_result_read_selection(
      read_text,
      client_local_run_policy_profile_cid(profile),
      profile.result_policy_cid,
      principal~,
      connection~,
      requested_named=true,
    )
    is Ok(read) else {
    return Err(InvalidOriginal)
  }
  guard client_local_product_standard_installation_control(
      installation,
      installation.account,
      read,
      principal,
    )
    is Ok((actual_principal, actual_connection)) &&
    actual_principal == principal &&
    actual_connection == connection else {
    return Err(InvalidOriginal)
  }
  let adoption_cid = "sha256:" + @sha.hex(adoption)
  let body = match
    client_local_authority_scope_body(
      installation.account,
      adoption_cid,
      principal,
      connection,
    ) {
    Ok(original) => original
    Err(_) => return Err(InvalidOriginal)
  }
  let authority_scope_cid = "sha256:" + @sha.hex(body)
  Ok(
    (
      { profile, result_policy, read, adoption_cid, authority_scope_cid, },
      profile.result_policy_cid,
    ),
  )
}

///|
/// The immutable scope selected with the original adopted SDK control subject.
pub fn client_local_node_values_installed_scope_cid(
  selected : ClientLocalNodeValuesInstalledPolicy,
) -> String {
  selected.authority_scope_cid
}

///|
/// Supply the existing managed issuer with the installed profile's dependencies
/// and the exact deadlines from this Run's creation observation.
pub fn client_local_node_values_retention_parameters(
  selected : ClientLocalNodeValuesInstalledPolicy,
  issued_at : String,
) -> (String, String, String, String, String, String, String)? {
  client_local_run_policy_retention_deadlines(issued_at).map(deadlines => {
    let (available, deletion, metadata) = deadlines
    let profile = selected.profile
    (
      profile.retention_contract_cid,
      profile.result_policy_cid,
      profile.metadata_retention_policy_cid,
      profile.clock_contract_cid,
      available,
      deletion,
      metadata,
    )
  })
}

///|
pub fn bind_client_local_node_values_policy(
  original : ClientLocalNodeValuesAdmission,
  selected : ClientLocalNodeValuesInstalledPolicy,
  retention : @publication.PublicationContract,
) -> Result[ClientLocalRunPolicyOriginal, ClientLocalRunPolicyProfileIssue] {
  guard @publication.run_definition_lifetime(original.definition)
    is Some((issued_at, _)) else {
    return Err(InvalidOriginal)
  }
  bind_client_local_run_policy_original(
    selected.profile,
    original.reference,
    original.request,
    original.definition,
    retention,
    issued_at,
    selected.adoption_cid,
    @publication.local_sdk_result_read_selection_cid(selected.read),
  )
}

///|
fn client_local_node_values_run_lifetime(
  definition : @publication.PublicationContract,
  started_at : String,
) -> Bool {
  guard @values.timestamp_epoch_milliseconds(started_at) is Some(start) &&
    @values.epoch_milliseconds_timestamp(start + 86400000L) is Some(valid_until) else {
    return false
  }
  @publication.run_definition_lifetime(definition) ==
  Some((started_at, valid_until))
}
