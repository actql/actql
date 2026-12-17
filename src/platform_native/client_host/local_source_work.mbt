///|
// A reference and adoption do not supply Source authority. This closure is
// also used after journal/physical boundaries by the existing Work owner.
fn native_local_run_submission_authorized(
  host : NativeLocalHostConnection,
  crypto : @crypto.Library,
  principal : String,
  connection : String,
  scope : String,
) -> Bool {
  host.authority_scope_cid(principal, connection, crypto) is Ok(current) &&
  current == scope &&
  host.authorize({
    principal,
    connection,
    resource: "run",
    operation: "submit",
  })
  is Ok(@authorization.Allow(_))
}

///|
fn native_local_source_authorized(
  host : NativeLocalHostConnection,
  crypto : @crypto.Library,
  principal : String,
  connection : String,
  scope : String,
  source_ref : String,
) -> Bool {
  native_local_run_submission_authorized(
    host, crypto, principal, connection, scope,
  ) &&
  host.authorize({
    principal,
    connection,
    resource: source_ref,
    operation: "read",
  })
  is Ok(@authorization.Allow(_))
}
