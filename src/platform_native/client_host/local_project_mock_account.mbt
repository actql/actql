///|
/// Build the initial account from the same admitted declarations on CLI and
/// SDK. The caller retains model ownership and lends only installed tasks.
pub fn local_project_mock_account_subjects(
  selected : Array[LocalProjectMockSourceDeclaration],
  task_slots : Int32,
  prepare : (@authorization.AccountConfigurationConstruction) -> Bool,
) -> Result[
  (@authorization.LocalMockAccountSubjects, Array[(String, String)]),
  Unit,
]? {
  guard task_slots >= 0 else { return Some(Err(())) }
  let mut source_slots = 0L
  let mut target_slots = 0L
  for source in selected {
    source_slots += source._retained_declaration.views.length().to_int64()
    target_slots += source._retained_writes.length().to_int64()
  }
  let total_slots = source_slots + target_slots + task_slots.to_int64()
  guard total_slots <= 2147483647L &&
    @shape.reference_array_retained_extent(3L, total_slots) is Some(arrays) else {
    return None
  }
  // Exact backing slots are reserved before the three non-growing Arrays.
  // The Source/target tuples borrow declaration text. The returned subjects,
  // pair and tagged options occupy fixed carriers. Model material projection
  // may also have one transient three-field tuple.
  let retained : @authorization.AccountConfigurationConstructionUnits = {
    record_headers: arrays.record_headers + source_slots + target_slots + 5L,
    reference_slots: arrays.reference_slots +
    2L * (source_slots + target_slots) +
    13L,
    scalar_words: arrays.scalar_words + 3L,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  }
  guard prepare({
    retained,
    execution: {
      ..retained,
      record_headers: retained.record_headers + 1L,
      reference_slots: retained.reference_slots + 3L,
    },
  }) else {
    return None
  }
  let sources : Array[(String, String)] = Array(capacity=source_slots.to_int())
  let tasks : Array[String] = Array(capacity=task_slots)
  let targets : Array[(String, String)] = Array(capacity=target_slots.to_int())
  for source in selected {
    for view in source._retained_declaration.views {
      let subject = (source._retained_connection, view.resource)
      if !sources.contains(subject) {
        sources.push(subject)
      }
    }
    let previous_sources = targets.length()
    for write in source._retained_writes {
      let subject = (source._retained_connection, write.mapping.resource)
      let mut duplicate = false
      for index, existing in targets {
        if existing == subject {
          if index < previous_sources {
            return Some(Err(()))
          }
          duplicate = true
          break
        }
      }
      if !duplicate {
        targets.push(subject)
      }
    }
  }
  let (principal, control_connection) = @host.client_local_product_default_control()
  let subjects : @authorization.LocalMockAccountSubjects = {
    account_id: principal,
    principal,
    control_connection,
    sources,
    model_tasks: tasks,
    request_target: None,
    update_target: if targets.length() == 1 {
      Some(targets[0])
    } else {
      None
    },
    signing_key_resource: None,
  }
  Some(Ok((subjects, targets)))
}

///|
/// Only an installed task may contribute its normalized account resource.
pub fn add_local_mock_account_task(
  subjects : @authorization.LocalMockAccountSubjects,
  normalized : @environment.NormalizedPublicModelTask,
) -> Unit {
  let task = @environment.normalized_public_model_task_materials(normalized).1
  if !subjects.model_tasks.contains(task) {
    subjects.model_tasks.push(task)
  }
}
