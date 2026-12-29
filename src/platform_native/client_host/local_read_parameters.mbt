///|
/// Original disclosure settings only. This metadata is not a grant, current
/// Account decision, expiry observation or permission to open another attempt.
pub(all) struct NativeLocalReadDisclosureParameters {
  purpose : String
  max_output_bytes : Int64
}

///|
/// Read the purpose and ceiling from this Host's exact selected original. The
/// public CLI must not invent them from defaults or parse a current project as
/// a replacement. The existing request/admission/delivery owners still check
/// the Run, named Result, format, current permissions, time and original uses.
pub fn NativeLocalReadPolicyBinding::disclosure_parameters(
  self : NativeLocalReadPolicyBinding,
) -> Result[NativeLocalReadDisclosureParameters, NativeLocalReadBindingIssue] {
  if !self.selection.enabled {
    return Err(Disabled)
  }
  let parameters : NativeLocalReadDisclosureParameters = {
    purpose: self.selection.purpose,
    max_output_bytes: self.selection.max_bytes,
  }
  Ok(parameters)
}

///|
pub(all) struct NativeLocalResultDeliveryGeometry {
  row : @publication.CommittedPublicationLimits
  chunk_bytes : Int32
  limits : @publication.CommittedPublicationLimits
}

///|
/// Project the saved row ceiling and metadata limits from the selected
/// disclosure. The Store applies the same framed body decoder on every
/// delivery route; transport affects only the chunk window.
pub fn NativeLocalReadPolicyBinding::saved_result_delivery_geometry(
  self : Self,
  max_output_bytes : Int64,
) -> NativeLocalResultDeliveryGeometry {
  let row_bytes = max_output_bytes.min(2147483647L).to_int()
  let chunk_bytes = match self.account_purpose {
    ConfiguredHttpsResultDelivery(_) =>
      row_bytes.min(@publication.PUBLICATION_STORE_WINDOW_TARGET_BYTES)
    _ => 16384
  }
  let limits : @publication.CommittedPublicationLimits = match
    self.account_purpose {
    ConfiguredHttpsResultDescription(_) =>
      { wire_bytes: 1000000, nodes: 100000, depth: 64, }
    _ =>
      {
        wire_bytes: @host.CLIENT_RESULT_METADATA_BYTES,
        nodes: 8192,
        depth: 64,
      }
  }
  let row = @publication.durable_result_row_limits(row_bytes, limits.depth)
  { row, chunk_bytes, limits, }
}

///|
/// Project the common result request from the selected read policy.
/// The caller supplies the requested format and any narrower output ceiling.
pub fn NativeLocalReadPolicyBinding::saved_result_delivery_request(
  self : Self,
  principal : String,
  result_name : String,
  select_attempt : (String) -> String raise?,
  format : String,
  purpose~ : String? = None,
  max_output_bytes~ : Int64? = None,
) -> Result[
  (@host.ClientSavedResultReadRequest, NativeLocalResultDeliveryGeometry),
  NativeLocalReadBindingIssue,
] raise? {
  let parameters = match self.disclosure_parameters() {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let ceiling = max_output_bytes.unwrap_or(parameters.max_output_bytes)
  if ceiling > parameters.max_output_bytes {
    return Err(SelectionMismatch)
  }
  let geometry = self.saved_result_delivery_geometry(ceiling)
  let purpose = purpose.unwrap_or(parameters.purpose)
  Ok(
    (
      {
        principal_id: principal,
        purpose,
        result_name,
        attempt_id: select_attempt(purpose),
        format,
        chunk_bytes: geometry.chunk_bytes,
        max_output_bytes,
        limits: geometry.limits,
      },
      geometry,
    ),
  )
}
