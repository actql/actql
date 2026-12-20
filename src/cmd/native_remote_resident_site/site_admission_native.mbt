///|
fn resident_control_admission_scope(
  environment : ControlEnvironment,
  delegation : @resident.ResidentSiteDelegation,
) -> @remote.RemoteSiteAdmissionScope {
  {
    coordinator_authority: delegation.coordinator_authority,
    site_key: environment.site_key,
    site_generation: environment.site_generation,
    runtime_bundle_cid: environment.runtime_bundle_cid,
    connector_registration: delegation.connector_registration,
    connector_revision: delegation.connector_revision,
    strategy_revision: delegation.strategy_revision,
  }
}

///|
fn report_resident_control_admission(
  client : @http.Client,
  observation_url : String,
  query : @remote.RemoteSiteAdmissionQuery,
  accepting : Bool,
) -> Unit {
  guard @remote.remote_site_admission_observation_json(query, accepting)
    is Ok(body) else {
    return
  }
  let (_, request_cid) = @remote.remote_site_admission_query_wire(query)
  match
    client.request(
      @http.Post,
      observation_url,
      [
        { name: "content-type", value: "application/json", },
        { name: "actql-site-admission-request", value: request_cid, },
      ],
      @utf8.encode(body),
    ) {
    Ok(reply) if reply.status == 200 => ()
    _ => report("site-admission-observation-unavailable", [])
  }
}
