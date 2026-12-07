///|
/// Current lookup authorization is distinct from read admission and the
/// original grant. No read/receipt hook is substituted when it is unavailable.
pub fn lookup_native_result_delivery_attempt(
  service : NativeResultAccessService,
  request : @publication.DeliveryAttemptLookupScope,
) -> Result[@store.NativeResultDeliveryLookup?, NativeResultAccessIssue] {
  authorize_delivery_lookup(service, request, () => {
    service.store.with_publication_read(read => read.lookup_result_delivery(request))
  })
}

///|
pub fn lookup_native_result_delivery_attempt_in_journal_read(
  service : NativeResultAccessService,
  request : @publication.DeliveryAttemptLookupScope,
  journal_read : @sqlite.NativeStoreRead,
) -> Result[@store.NativeResultDeliveryLookup?, NativeResultAccessIssue] {
  authorize_delivery_lookup(service, request, () => {
    service.store.with_journal_publication_read(journal_read, read => {
      read.lookup_result_delivery(request)
    })
  })
}

///|
fn authorize_delivery_lookup(
  service : NativeResultAccessService,
  request : @publication.DeliveryAttemptLookupScope,
  observe : () -> Result[@store.NativeResultDeliveryLookup?, @store.NativePublicationStoreIssue],
) -> Result[@store.NativeResultDeliveryLookup?, NativeResultAccessIssue] {
  if request.namespace_id.is_empty() ||
    !valid_cid(request.authority_scope_cid) ||
    !valid_cid(request.run_definition_cid) ||
    request.principal_id.is_empty() ||
    request.purpose.is_empty() ||
    request.result_name.is_empty() ||
    request.attempt_id.is_empty() ||
    request.attempt_id.length() > 256 {
    return Err(InvalidRequest)
  }
  guard service.authority.authorize_lookup is Some(authorize) else {
    return Err(LookupUnavailable)
  }
  if !authorize(request) {
    return Err(AccessDenied)
  }
  let observed = observe()
  // Do not disclose saved facts or distinguish absence/errors after a policy
  // change while Store access was in progress. No grant/byte/Run state changes.
  if !authorize(request) {
    return Err(AccessDenied)
  }
  store_result(observed)
}

///|
/// Observe the attempt attached to a sink that completed its delivery.
pub fn NativeResultSink::lookup_completed_attempt(
  self : NativeResultSink,
) -> Result[@store.NativeResultDeliveryLookup?, NativeResultAccessIssue] {
  if !(self.phase is Complete(_)) {
    return Err(InvalidProgress)
  }
  let request = self.session.request
  store_result(
    self.session.service.store.with_publication_read(read => {
      read.lookup_result_delivery({
        namespace_id: request.namespace_id,
        authority_scope_cid: request.authority_scope_cid,
        run_definition_cid: request.run_definition_cid,
        principal_id: request.principal_id,
        purpose: request.purpose,
        result_name: request.result_name,
        attempt_id: request.attempt_id,
      })
    }),
  )
}
