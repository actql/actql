///|
pub(all) suberror SalesforceEffectRequestRecoveryIssue {
  InvalidPreviewRow
  RecoveryRequest(@catalog.RecoveredWriteRequestIssue)
  PreviewFootprint(@catalog.WriteCollectionRequestIssue)
  RequestIdentity(@catalog.WriteRequestIssue)
  ForeignRecoveredRequest
}

///|
/// Rebuild one bounded request from the exact ordered row of an admitted
/// Preview and compare its identity to the original Ledger claim. Recovery
/// supplies immutable request material. The current Site and Effect owners
/// independently authorize dispatch and hold the credential.
pub fn recover_effect_preview_single_write_request(
  preview : @publication.EffectPreviewIdentity,
  member_index : Int32,
  ordered_row_index : Int32,
  projection : @catalog.WriteProjection,
  api_version : String,
  body_limits : @catalog.WriteBodyLimits,
  request_limits : @catalog.WriteRequestLimits,
  max_identity_bytes : Int32,
  resource_origin : String,
  expected_request_cid : String,
) -> @catalog.SingleWriteRequest raise SalesforceEffectRequestRecoveryIssue {
  guard @publication.effect_preview_ordered_row_identity(
      preview, member_index, ordered_row_index,
    )
    is Some(row_cid) &&
    @publication.effect_preview_row_index(preview, member_index, row_cid)
    is Some(change_index) &&
    @publication.effect_preview_ordered_row_intended_value_wire(
      preview, member_index, ordered_row_index,
    )
    is Some(body_wire) &&
    @publication.effect_preview_ordered_row_correlation_wire(
      preview, member_index, ordered_row_index,
    )
    is Some(correlation_wire) else {
    raise InvalidPreviewRow
  }
  let request = match
    @catalog.recover_single_write_request(
      projection, body_wire, correlation_wire, api_version, body_limits, request_limits,
    ) {
    Ok(value) => value
    Err(issue) => raise RecoveryRequest(issue)
  }
  if @publication.effect_preview_member_kind(preview, member_index) !=
    Some(@catalog.single_write_request_effect_kind(request)) {
    raise InvalidPreviewRow
  }
  match
    single_write_request_matches_preview_footprint(
      preview, member_index, change_index, request, max_identity_bytes,
    ) {
    Ok(true) => ()
    Ok(false) => raise InvalidPreviewRow
    Err(issue) => raise PreviewFootprint(issue)
  }
  let actual_request_cid = match
    @catalog.single_write_request_cid(
      request, resource_origin, max_identity_bytes,
    ) {
    Ok(value) => value
    Err(issue) => raise RequestIdentity(issue)
  }
  if actual_request_cid != expected_request_cid {
    raise ForeignRecoveredRequest
  }
  request
}

///|
/// Compare one request to the intended value and target of its Preview row.
/// Whole-set footprint admission and current dispatch authority are separate.
pub fn single_write_request_matches_preview_footprint(
  preview : @publication.EffectPreviewIdentity,
  member_index : Int32,
  row_index : Int32,
  request : @catalog.SingleWriteRequest,
  max_identity_bytes : Int32,
) -> Result[Bool, @catalog.WriteCollectionRequestIssue] {
  guard @publication.effect_preview_member_footprint(preview, member_index)
    is Some(footprint) else {
    return Ok(false)
  }
  if @publication.effect_preview_row_intended_value_wire(
      preview, member_index, row_index,
    ) !=
    Some(@catalog.single_write_request_value(request)) {
    return Ok(false)
  }
  if @publication.effect_preview_footprint_provider_namespace(footprint) !=
    "salesforce" ||
    @publication.effect_preview_footprint_resource_kind(footprint) !=
    @catalog.single_write_request_resource(request) {
    return Ok(false)
  }
  let boundary = match
    @catalog.single_write_request_boundary_cid(request, max_identity_bytes) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if @publication.effect_preview_footprint_provider_boundary_cid(footprint) !=
    boundary {
    return Ok(false)
  }
  let target = match
    @catalog.single_write_request_target_identity(request, max_identity_bytes) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  match target {
    None =>
      Ok(
        (
          @publication.effect_preview_footprint_kind(footprint) == "collection" ||
          @publication.effect_preview_footprint_kind(footprint) == "opaque"
        ) &&
        @publication.effect_preview_footprint_target_count(footprint) == 0,
      )
    Some(target) => {
      if @publication.effect_preview_footprint_kind(footprint) !=
        "exact_targets" ||
        @publication.effect_preview_footprint_resource_identity_scheme_cid(
          footprint,
        ) !=
        @catalog.write_target_scheme_cid(target) {
        return Ok(false)
      }
      for
        index in 0..<@publication.effect_preview_footprint_target_count(
          footprint,
        ) {
        if @publication.effect_preview_footprint_target_cid(footprint, index) ==
          Some(@catalog.write_target_object_cid(target)) {
          guard @publication.effect_preview_row_correlation_wire(
              preview, member_index, row_index,
            )
            is Some(correlation) else {
            return Ok(false)
          }
          return @catalog.single_write_request_matches_preview_row_target(
            request, correlation, max_identity_bytes,
          )
        }
      }
      Ok(false)
    }
  }
}
