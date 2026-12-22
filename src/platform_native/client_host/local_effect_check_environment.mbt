///|
/// Only the adopted policy is needed to construct the registration's
/// declaration. Model and Calendar checkers belong to the Request's exact wire.
pub fn NativeLocalJournalCapture::configured_effect_site_seed_in_original_read(
  self : Self,
) -> Result[String, NativeLocalAdoptionIssue] {
  guard self.retained_operator_settings() is Some((_, name, evidence)) else {
    return Err(CustodyLost)
  }
  self
  .read_adopted_check_wire_in_original_read(name, evidence)
  .bind(wire => self.project_effect_check_wire_in_original_read(wire, None))
  .map(pair => pair.0)
}

///|
/// The Request contributes its original adopted wire. The visible Site
/// contributes declaration DATA while its exact publication remains borrowed.
pub fn NativeLocalJournalCapture::admit_effect_check_environment_in_original_read(
  self : Self,
  context : NativeLocalAdoptedRequestEnvironment,
  declaration : @checked.CheckEnvironment,
) -> Result[NativeLocalAdoptedRequestEnvironment, NativeLocalAdoptionIssue] {
  guard (context.source is None || context.source is Some(HttpsSite(_))) &&
    self.retained_operator_settings() is Some(_) else {
    return Err(CustodyLost)
  }
  let base = @checked.checking_environment_wire(context.environment)
  let effect = @checked.checking_environment_wire(declaration)
  self
  .project_effect_check_wire_in_original_read(base, Some(effect))
  .bind(pair => self.admit_adopted_wire_text_in_original_read(pair.0, pair.1))
  .bind(wire => {
    let selected = @checked.checking_environment_profile_selection(
      context.environment,
    )
    self.admit_adopted_check_wire_in_original_read(
      wire,
      graph=selected.graph,
      calendar=selected.calendar_profile_cid is Some(_),
    )
  })
  .map(environment => { ..context, environment, })
}

///|
fn NativeLocalJournalCapture::project_effect_check_wire_in_original_read(
  self : Self,
  base : @environment.WireEnvironment,
  declaration : @environment.WireEnvironment?,
) -> Result[(String, String), NativeLocalAdoptionIssue] {
  let (base_bytes, base_nodes, base_depth) = @environment.emission_geometry(
    base,
  )
  let (added_bytes, added_nodes, added_depth) = declaration
    .map(@environment.emission_geometry)
    .unwrap_or((0, 0, 0))
  // The joined wire retains the adopted envelope and copies only members
  // of the declaration; both complete originals bound the resulting writer.
  let bytes = base_bytes.to_int64() + added_bytes.to_int64()
  let nodes = base_nodes.to_int64() + added_nodes.to_int64()
  let depth = Int32::max(base_depth, added_depth)
  guard bytes < 2147483647L && nodes < 2147483647L else {
    return Err(ConfigurationLimit)
  }
  let bytes = bytes.to_int()
  let nodes = nodes.to_int()
  guard @environment.installed_effect_environment_projection_extent(
      bytes,
      nodes,
      depth,
      manifest_merge=declaration is Some(_),
    ).bind(extent => {
      @execution.preparation_representation_cost(
        native_model_http_metadata_units(extent),
      )
    })
    is Some(working) &&
    @execution.preparation_representation_cost({
      record_headers: 1L,
      reference_slots: 0L,
      scalar_words: 0L,
      owned_utf16_units: bytes.to_int64(),
      owned_wire_bytes: 0L,
    })
    is Some(retained) &&
    self.fund_saved_result_read_metadata(retained, working) else {
    return Err(ConfigurationLimit)
  }
  @environment.project_installed_effect_environment(base, declaration, {
    max_bytes: bytes,
    max_nodes: nodes,
    max_depth: depth,
    max_members: nodes,
  }).map_err(_ => CustodyLost)
}
