///|
/// Nominal parent selection before output reservation, without physical IO or
/// a currentness claim. A lookup/admission-only handle cannot issue this child.
fn saved_result_export_parent(
  value : Instance,
  handle : Int,
) -> (StoredSubmissionProjection, StoredSavedResultRead)? {
  guard value.submissions.get(handle) is Some(parent) &&
    saved_result_projection_kind(parent.kind) &&
    parent.produced &&
    !parent.output_closed &&
    parent.saved_result is Some(saved) &&
    saved.metadata is Available &&
    saved.source is Some(_) &&
    saved.selection is Some(_) &&
    saved.finite is Some(_) &&
    saved.owner is Some(_) &&
    saved.view is Some(_) else {
    return None
  }
  Some((parent, saved))
}

///|
priv enum SavedDeliveryObservation {
  Observe(Bool)
  Continue(Bool)
}

///|
/// Use the restored read-only origin, never a fabricated preflight or _Run.
/// The shared read/grant/delivery/codec Owners retain their current/expiry and
/// original-attempt rules. The first check reads the selected Run and index.
/// An admitted closed delivery phase holds that observation for this export.
fn saved_sdk_read_context(
  value : Instance,
  record : StoredPublicationCommitExport,
  run : Int,
  current_configuration : Int,
  purpose : SavedReadUse,
  closed_read_phase? : Bool = false,
) -> Result[OriginalSDKReadContext, Int] {
  guard run == record.publication &&
    saved_result_export_parent(value, record.publication)
    is Some((parent, saved)) &&
    parent.configuration == current_configuration &&
    value.run_configurations.get(current_configuration) is Some(current) &&
    current.sdk is Some(sdk) &&
    saved.source is Some(source) &&
    saved.finite is Some(finite) &&
    saved.selection is Some(selection) &&
    saved.owner is Some(owner) &&
    saved.view is Some(view) else {
    return Err(-2)
  }
  let (principal, connection, _, _, format, _, _) = @publication.local_sdk_result_read_selection_parameters(
    selection,
  )
  if !@publication.local_sdk_result_read_selection_accepts_name(
      selection,
      saved.result_name,
    ) ||
    principal != current.tuple.principal ||
    connection != current.tuple.connection {
    return Err(-32)
  }
  let retained = purpose is ContinueDelivery
  let closed_saved_read = match
    check_saved_sdk_read_context(
      value,
      record,
      parent,
      saved,
      current,
      source,
      purpose,
      Observe(closed_read_phase),
    ) {
    Err(code) => return Err(code)
    Ok(closed) => closed
  }
  Ok({
    source,
    finite,
    sdk,
    selection,
    current,
    owner,
    view,
    result_name: saved.result_name,
    format,
    retained_saved_delivery: retained,
    closed_saved_read,
    check_current: () => {
      check_saved_sdk_read_context(
        value,
        record,
        parent,
        saved,
        current,
        source,
        purpose,
        if retained {
          Continue(closed_saved_read)
        } else {
          Observe(false)
        },
      ).map(_ => ())
    },
  })
}

///|
fn check_saved_sdk_read_context(
  value : Instance,
  record : StoredPublicationCommitExport,
  parent : StoredSubmissionProjection,
  saved : StoredSavedResultRead,
  current : StoredRunConfiguration,
  source : @local_run.LocalSDKReadSource,
  purpose : SavedReadUse,
  observation : SavedDeliveryObservation,
) -> Result[Bool, Int] {
  if value.closing || value.runtime_closing || record.closing {
    return Err(-5)
  }
  match saved_result_export_parent(value, record.publication) {
    Some((actual, original)) if physical_equal(actual, parent) &&
      physical_equal(original, saved) => ()
    _ => return Err(-32)
  }
  guard value.run_configurations.get(parent.configuration) is Some(installed) &&
    physical_equal(installed, current) else {
    return Err(-32)
  }
  // The callback belongs to the context that completed the first read in
  // this export. Only the original live Reader can cover a later check.
  // An intervening effect or unsupported supplier requires a new read.
  let same_observation = if observation is Continue(true) {
    true
  } else if observation is Continue(false) {
    guard current.host_current is Some(handle) &&
      value.host_currents.get(handle) is Some(original) else {
      return Err(-32)
    }
    match physical_journal_saved_reader_status(original.physical) {
      1L => true
      0L => false
      _ => return Err(-41)
    }
  } else {
    false
  }
  let closed_saved_read = if same_observation {
    observation is Continue(true)
  } else {
    let observed = match purpose {
      ContinueDelivery =>
        validate_saved_delivery_source(
          value,
          parent,
          current,
          saved,
          closed_read_phase=observation is Observe(true),
        )
      ReconcileDelivery =>
        validate_saved_result_read(value, parent, current).map(_ => false)
    }
    match observed {
      Err(code) => return Err(code)
      Ok(closed) => closed
    }
  }
  match
    @local_run.validate_local_sdk_read_source_current(
      source,
      current.account,
      saved.result_name,
    ) {
    Err(Preflight(_)) => return Err(-35)
    Err(_) => return Err(-32)
    Ok(_) => ()
  }
  if !same_observation && !closed_saved_read {
    match run_configuration_current(value, current) {
      Err(code) => return Err(code)
      Ok(_) => ()
    }
  }
  if record.closing || parent.output_closed {
    Err(-5)
  } else {
    Ok(closed_saved_read)
  }
}
