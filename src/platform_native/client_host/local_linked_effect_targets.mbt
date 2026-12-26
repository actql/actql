///|
/// Only the selected Effect registration can supply the target side of a
/// Source alias. Borrow its Mapping references during the existing admission.
priv struct NativeLocalLinkedTargets {
  capture : NativeLocalJournalCapture
  manifest_cid : String
  principal : String
  connection : String
  site_file : String
  declaration : @rows.RowDeclaration
  mappings : Array[Json]
  targets : Map[String, Bool]
}

///|
fn native_linked_target_inventory_cost(count : Int32) -> Int64? {
  // The index, ordered CID slots and target set borrow the admitted strings.
  @execution.preparation_representation_cost({
    record_headers: 5L + 3L * count.to_int64(),
    reference_slots: 16L + 6L * count.to_int64(),
    scalar_words: 8L + 4L * count.to_int64(),
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  })
}

///|
fn NativeLocalSourceQueryAlias::linked_target(
  self : Self,
  site : NativeLocalHttpsSiteSelection,
  site_file : String,
  declaration : @rows.RowDeclaration,
  targets : Map[String, Bool],
) -> String? {
  guard site.site_file == site_file &&
    site.connector_id == Some(declaration.connector_id) &&
    @rows.row_declaration_view(declaration, self.source_ref) is Some(view) &&
    view.view_cid == self.view_cid &&
    view.carrier_schema_cid == self.schema_cid else {
    return None
  }
  let target = "connector://" + declaration.connector_id + "/" + view.resource
  if targets.contains(target) {
    Some(target)
  } else {
    None
  }
}

///|
fn NativeLocalLinkedTargets::identity(
  self : Self,
  journal : NativeLocalJournalCapture,
  runtime : NativeLocalPackagedRuntime,
) -> Result[(String, String), NativeLocalFilePreparationIssue] {
  guard physical_equal(self.capture, journal) &&
    journal.opening is JournalAcquired(host) &&
    host.session.settings.manifest_cid == self.manifest_cid &&
    runtime.manifest() is Ok(manifest) else {
    return Err(OriginalUnavailable)
  }
  // Closed row installation fields, the selected Mapping CIDs and the
  // already admitted runtime manifest are the only writer inputs.
  let count = self.mappings.length().to_int64()
  let units = 2048L +
    3L *
    @host.client_native_local_runtime_original(manifest).length().to_int64() +
    74L * count +
    6L *
    (
      self.connection.length().to_int64() +
      self.declaration.connector_registration.length().to_int64() +
      self.declaration.connector_version.length().to_int64()
    )
  guard units <= 2147483647L &&
    @host.client_protocol_metadata_construction_bytes(
      units.to_int(),
      40L + count,
    )
    is Some((retained, execution)) &&
    journal.fund_saved_result_read_metadata(retained, execution) else {
    return Err(Funding)
  }
  let scope = match
    journal.authority_scope_cid_in_original_read(
      self.principal,
      self.connection,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Authority(issue))
  }
  match
    native_local_row_effect_installation(
      self.declaration,
      self.manifest_cid,
      scope,
      native_local_file_effect_runtime_cid(manifest),
      self.connection,
      self.mappings,
    ) {
    Ok((binding, owner)) => Ok((binding, owner.0))
    Err(_) => Err(Installation)
  }
}

///|
fn native_local_update_alias(
  name : String,
  target : String,
  binding : String,
  owner : String,
) -> Json {
  {
    "name": Json::string(name),
    "targetRef": Json::string(target),
    "installationBindingCid": Json::string(binding),
    "installationOwnerCid": Json::string(owner),
  }
}
