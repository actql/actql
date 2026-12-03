///|
/// Nominal parent selection before output reservation, without physical IO or
/// a currentness claim. A lookup/admission-only handle cannot issue this child.
fn saved_result_export_parent(
  value : Instance,
  handle : Int32,
  awaiting_descriptor~ : Bool = false,
) -> (StoredSubmissionProjection, StoredSavedResultRead)? {
  guard value.submissions.get(handle) is Some(parent) &&
    saved_result_projection_kind(parent.kind) &&
    !parent.output_closed &&
    parent.saved_result is Some(saved) &&
    saved.selection is Some(_) &&
    saved.finite is Some(_) &&
    saved.planning is Some(plan) &&
    plan.context() is Some(_) else {
    return None
  }
  guard (parent.produced && plan.is_ready()) ||
    (
      awaiting_descriptor &&
      !parent.produced &&
      parent.invoked &&
      plan.awaits_current()
    ) else {
    return None
  }
  Some((parent, saved))
}

///|
priv enum SavedDeliveryObservation {
  Observe(Bool)
  ObserveStaged(
    (StoredSubmissionProjection, StoredSavedResultRead, StoredRunConfiguration) -> Result[
      Bool,
      Int32,
    ],
  )
  Continue(Bool)
  ReconcileInRead(Int64, Int64)
}

///|
/// Use the restored read-only origin, never a fabricated preflight or _Run.
/// The shared read/grant/delivery/codec Owners retain their current/expiry and
/// original-attempt rules. The first check reads the selected Run and index.
/// An admitted closed delivery phase holds that observation for this export.
fn saved_sdk_read_context(
  value : Instance,
  record : StoredPublicationCommitExport,
  run : Int32,
  current_configuration : Int32,
  purpose : SavedReadUse,
  closed_read_phase~ : Bool = false,
  staged_observation~ : ((
    StoredSubmissionProjection,
    StoredSavedResultRead,
    StoredRunConfiguration,
  ) -> Result[Bool, Int32])? = None,
) -> Result[OriginalSDKReadContext, Int32] {
  guard run == record.publication &&
    saved_result_export_parent(value, record.publication)
    is Some((parent, saved)) &&
    parent.configuration == current_configuration &&
    value.run_configurations.get(current_configuration) is Some(current) &&
    current.sdk is Some(sdk) &&
    saved.finite is Some(finite) &&
    saved.selection is Some(selection) &&
    saved.planning is Some(plan) &&
    plan.source() is Some(source) &&
    plan.context() is Some((owner, view)) else {
    return Err(-2)
  }
  let (principal, connection, _, _, format, _, _) = @publication.local_sdk_result_read_selection_parameters(
    selection,
  )
  if !@publication.local_sdk_result_read_selection_accepts_name(
      selection,
      saved.request.result_name,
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
      match staged_observation {
        Some(read) => ObserveStaged(read)
        None => Observe(closed_read_phase)
      },
    ) {
    Err(code) => return Err(code)
    Ok(closed) => closed
  }
  // Recovery or explicit lookup must first rebind the complete original.
  // Reuse that proof only while both of its physical Readers are still lent.
  let reconciled = if purpose is ReconcileDelivery {
    saved_reconciliation_readers(value, current)
  } else {
    None
  }
  Ok({
    source,
    finite,
    sdk,
    selection,
    current,
    owner,
    view,
    result_name: saved.request.result_name,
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
        } else if reconciled is Some((journal, publication)) {
          ReconcileInRead(journal, publication)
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
) -> Result[Bool, Int32] {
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
  if observation is ReconcileInRead(journal, publication) {
    guard saved_reconciliation_readers(value, current) ==
      Some((journal, publication)) else {
      return Err(-41)
    }
    match
      saved_result_read_current(
        value,
        parent,
        current,
        saved.request.result_name,
      ) {
      Err(code) => return Err(code)
      Ok(_) => ()
    }
  }
  let same_observation = if observation is Continue(true) ||
    observation is ReconcileInRead(_, _) {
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
        match observation {
          ObserveStaged(read) => read(parent, saved, current)
          _ =>
            validate_saved_delivery_source(
              value,
              parent,
              current,
              saved,
              closed_read_phase=observation is Observe(true),
            )
        }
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
      saved.request.result_name,
    ) {
    Err(Preflight(_)) => return Err(-35)
    Err(_) => return Err(-32)
    Ok(_) => ()
  }
  // Each physical observation above already checked the current adopted
  // configuration. The Account/Result check here is pure and shares it.
  // A later call still verifies its own Reader or obtains a new observation.
  if record.closing || parent.output_closed {
    Err(-5)
  } else {
    Ok(closed_saved_read)
  }
}

///|
/// Both marks are lent by the independently closed physical Stores. A
/// Journal DATA loan enclosing a Publication Write cannot enter this path.
fn saved_reconciliation_readers(
  value : Instance,
  configuration : StoredRunConfiguration,
) -> (Int64, Int64)? {
  guard configuration.host_current is Some(handle) &&
    value.host_currents.get(handle) is Some(current) &&
    !current.closing &&
    !current.output_closed &&
    current.installed_read is Some((journal, _, _)) &&
    current.journal_reader == Some(journal) &&
    current.publication_read is Some((publication, _, _)) else {
    return None
  }
  Some((journal, publication))
}
