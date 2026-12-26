///|
pub let salesforce_prior_recovery_kind : String = "salesforce-named-catalog"

///|
fn salesforce_effect_request_wire(
  dispatch : String,
  request : String,
) -> String {
  dispatch + "/" + request
}

///|
/// Admit the prior signed named Describe and dispatch associations. The Host
/// still rebuilds every request from its approved Preview and current Mapping.
pub fn restore_salesforce_effect_requests(
  installed : @installed_effect.InstalledHttpEffectPublishedOriginalInput,
  environment : @environment.WireEnvironment,
  recovered : @installed_effect.InstalledHttpEffectPublishedRecoveryInput,
) -> Result[
  Map[String, String],
  @installed_effect.InstalledHttpEffectDeclarationIssue,
] {
  let installed = { ..installed, fund: recovered.fund, }
  let publication = match
    admit_salesforce_effect_publication(
      installed,
      @environment.cid(environment),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard publication.matches_environment(environment) &&
    publication.mapping(
      recovered.selection.mapping_ref,
      recovered.selection.mapping_cid,
    )
    is Some(mapping) &&
    mapping.resource == recovered.selection.resource &&
    salesforce_effect_operation(recovered.kind, mapping.operation) &&
    installed_salesforce_published_effect_site(installed.site) is Some(site) else {
    return Err(InvalidConfiguration)
  }
  Ok(restore_named_effect_requests(installed, site, recovered, mapping)) catch {
    SalesforceEffectPublicationCapacity => Err(ConfigurationCapacity)
    _ => Err(InvalidConfiguration)
  }
}

///|
fn restore_named_effect_requests(
  installed : @installed_effect.InstalledHttpEffectPublishedOriginalInput,
  site : InstalledSalesforceSite,
  recovered : @installed_effect.InstalledHttpEffectPublishedRecoveryInput,
  mapping : @catalog.ExecutionMapping,
) -> Map[String, String] raise SalesforceEffectPublicationIssue {
  let fields = require_effect_publication(
    @decode.closed_object(recovered.original, [
      "evidence", "apiVersion", "resourceName", "operation", "externalTargetField",
      "fieldNames", "resourceOrigin", "requestBindings",
    ]),
  )
  let external = match mapping.operation {
    @catalog.WriteUpsertByExternalId(field) => field
    _ => ""
  }
  let recorded_external = @decode.lookup(fields, "externalTargetField").bind(value => {
    @decode.text(value).to_option()
  })
  let current_api = installed.site.fields
    .get("apiVersion")
    .bind(value => @decode.text(value).to_option())
  guard effect_publication_text(fields, "operation") == recovered.kind &&
    effect_publication_text(fields, "resourceName") == mapping.resource &&
    effect_publication_text(fields, "resourceOrigin") == site.resource_origin &&
    current_api == Some(effect_publication_text(fields, "apiVersion")) &&
    recorded_external == Some(external) &&
    effect_publication_texts(
      require_effect_publication(@decode.required(fields, "fieldNames")),
    ) ==
    mapping.fields else {
    raise ForeignSalesforceEffectPublication
  }
  let evidence = require_effect_publication(
    @decode.required(fields, "evidence"),
  )
  let original = require_effect_publication(@decode.open_object(evidence))
  let observation = effect_publication_text(original, "observationJson")
  let maximum = effect_publication_integer(
    require_effect_publication(
      @decode.required(original, "maxObservationBytes"),
    ),
  )
  guard @scalar.utf8_length_within(observation, maximum) is Some(bytes) else {
    raise InvalidSalesforceEffectPublication
  }
  let fund = recovered.fund
  let limits : @source.ParseLimits = {
    max_input_bytes: bytes,
    max_nodes: bytes,
    max_depth: 64,
  }
  guard effect_recovery_preview_construction_capacity(
      bytes,
      limits.max_nodes,
      limits.max_depth,
    )
    is Some(quote) &&
    fund(quote.retained_bytes, quote.execution_bytes) else {
    raise SalesforceEffectPublicationCapacity
  }
  guard @source.parse_json_bytes_preserving(@utf8.encode(observation), limits)
    is Ok(body) &&
    @decode.admit(body, {
      max_nodes: limits.max_nodes,
      max_depth: limits.max_depth,
      max_string_bytes: bytes,
      max_total_string_bytes: bytes,
    })
    is Ok(cursor) &&
    @decode.lookup_original_field(cursor, "binding") is Some(original_binding) else {
    raise InvalidSalesforceEffectPublication
  }
  let binding = effect_publication_binding(original_binding)
  guard site_binding_matches(site, binding) &&
    binding.run_invocation_cid == recovered.invocation_cid else {
    raise ForeignSalesforceEffectPublication
  }
  let retained = restore_named_effect_observation(
    site,
    binding,
    evidence,
    installed.connector_id,
    [mapping.resource],
    { max_bytes: 4000000, max_nodes: 400000, max_depth: 64, },
    capacity => fund(capacity.retained_bytes, capacity.execution_bytes),
  )
  guard retained.observation.cid == recovered.observation_cid &&
    @catalog.prepare_write_projection(
      retained.observation,
      binding,
      mapping.resource,
      mapping.operation,
      mapping.fields,
      mapping.fields.length(),
    )
    is Ok(_) else {
    raise ForeignSalesforceEffectPublication
  }
  let requests = require_effect_publication(
    @decode.required(fields, "requestBindings").bind(@decode.elements),
  )
  guard requests.length() == recovered.row_count else {
    raise ForeignSalesforceEffectPublication
  }
  let stored = Map([])
  for request in requests {
    let fields = require_effect_publication(
      @decode.closed_object(request, ["dispatchKeyCid", "canonicalRequestCid"]),
    )
    let dispatch = effect_publication_text(fields, "dispatchKeyCid")
    let canonical = effect_publication_text(fields, "canonicalRequestCid")
    guard @publication.valid_contract_cid(dispatch) &&
      @publication.valid_contract_cid(canonical) &&
      !stored.contains(dispatch) else {
      raise ForeignSalesforceEffectPublication
    }
    stored[dispatch] = salesforce_effect_request_wire(dispatch, canonical)
  }
  stored
}
