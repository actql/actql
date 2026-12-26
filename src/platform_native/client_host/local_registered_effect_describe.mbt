///|
/// The selected Site lends its own Describe scope. The File Work supplies
/// the Account, adoption, request and capture originals.
pub type NativeLocalRegisteredDescribeLoan = (
  String,
  String,
  String,
  String,
  String,
  @catalog.CatalogObservationBinding,
) -> ((@catalog.CatalogSync, String, String, Int32) -> Bool)?

///|
// Borrow the Account from the joined Read before File Work enters Business.
// The independently authorized Site still has to match this exact Account.
fn NativeLocalRunPolicyBinding::registered_describe_account_in_original_read(
  self : NativeLocalRunPolicyBinding,
  capture : NativeLocalJournalCapture,
  request : @host.ClientRequestIdentity,
  source_access~ : NativeLocalRelationOriginalAccess? = None,
) -> @authorization.AdmittedAccountConfiguration? {
  if source_access is Some(access) {
    // Source capture returns its Read before target observation. Enter that
    // same Store loan to obtain the Account used by the Describe lease.
    return access.base
      .in_original_read(
        (_, _) => {
          Ok(
            match access.base.configured_https {
              Some(authority) => authority.configured_https_write_account()
              None =>
                self.current_local_account_in_original_read(
                  capture,
                  Some(request),
                  false,
                )
            },
          )
        },
        source=access.source,
      )
      .unwrap_or(None)
  }
  match self.https_write {
    None =>
      self.current_local_account_in_original_read(capture, Some(request), false)
    Some(write) => {
      guard write.matches_original_read(
          capture,
          self.principal,
          self.connection,
          self.scope,
        ) &&
        write.authority.purpose
        is WriteConfiguredHttps(authenticated, _, read_account) &&
        read_account() is Some(wire) &&
        capture.observe_configured_https_subject(authenticated, wire)
        is Ok((host, (principal, connection, scope), account)) &&
        physical_equal(host, self.host) &&
        principal == self.principal &&
        connection == self.connection &&
        scope == self.scope else {
        return None
      }
      Some(account)
    }
  }
}

///|
fn NativeLocalFileEffectWork::lend_registered_effect_describe(
  self : NativeLocalFileEffectWork,
  policy : NativeLocalRunPolicyBinding,
  original_account : @authorization.AdmittedAccountConfiguration?,
  invocation : @publication.PublicationContract,
  capture_current : () -> Bool,
  resource : String,
  target : String,
  mapping_cid : String,
  account_id : String,
  account_cid : String,
  site : @catalog.CatalogObservationBinding,
) -> ((@catalog.CatalogSync, String, String, Int32) -> Bool)? {
  let request = self.first.request
  let headers = @checked.effect_program_static_headers(
    @host.prepared_client_effect_computation_candidate(self._retained_prepared),
  )
  guard capture_current() &&
    @syntax.effect_header_count(headers) == 1 &&
    @syntax.effect_header_at(headers, 0) is Some(header) &&
    @host.client_effect_member_descriptor(
      self._retained_prepared,
      @syntax.effect_header_stage(header),
      @syntax.effect_header_id(header),
      @host.client_standard_effect_computation_limits().effects.max_work,
    )
    is Ok(descriptor) &&
    (
      descriptor.2 == "create" ||
      descriptor.2 == "update" ||
      descriptor.2 == "upsert"
    ) &&
    descriptor.3 == target &&
    descriptor.5 == mapping_cid &&
    @http_effects.installed_published_effect_mutation(
      site.connector_registration,
    )
    is Some(registration) &&
    registration.catalog is Some(catalog) &&
    (catalog.catalog_connection)(site) is Some(connection) &&
    site.principal == policy.principal &&
    site.run_invocation_cid ==
    @publication.publication_contract_identity(invocation) else {
    return None
  }
  guard original_account is Some(account) &&
    account.account_id() == account_id &&
    account.configuration_cid() == account_cid &&
    @authorization.evaluate_account(account, {
      principal: policy.principal,
      connection,
      resource,
      operation: "read",
    })
    is @authorization.Allow(_) &&
    capture_current() else {
    return None
  }
  let used = Ref(false)
  Some((sync, use_cid, digest, max_bytes) => {
    if used.val || !capture_current() {
      return false
    }
    used.val = true
    let binding : @catalog.LocalCatalogObservationBinding = {
      account_configuration_cid: account_cid,
      account_id,
      authority_scope_cid: policy.scope,
      client_request_intent_cid: @host.client_request_intent_cid(request),
      client_request_scope_cid: @host.client_request_scope_cid(request),
      connection_revision: site.connection_revision,
      connector_registration: site.connector_registration,
      connector_revision: site.connector_revision,
      environment: site.environment,
      host_adoption_cid: policy.host.adoption_cid,
      namespace_id: site.namespace_id,
      org_id: site.org_id,
      principal: site.principal,
      resource_origin: site.resource_origin,
      run_invocation_cid: site.run_invocation_cid,
      sync_occurrence: site.sync_occurrence,
    }

    (catalog.project_catalog)(
      sync,
      binding,
      resource,
      descriptor.2,
      use_cid,
      digest,
      max_bytes,
    )
    is Some(_) &&
    capture_current()
  })
}
