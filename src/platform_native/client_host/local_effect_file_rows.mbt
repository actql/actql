///|
/// Prepared original file request. The consuming operation separately
/// retains the physical child and acknowledgement.
pub(all) struct NativeLocalSavedEffectFileRow {
  _retained_member_index : Int32
  _retained_row_ordinal : Int32
  _retained_installation : LocalProjectMockWriteInstallation
  _retained_row_binding : LocalProjectMockRowBinding
  request_wire : String
  request_cid : String
  target_cid : String
  outcome_template : String
  identity : String
  changes_wire : String
  version : String
}

///|
fn NativeLocalSavedEffectFileRow::file_write_subject(
  self : Self,
) -> (String, String) {
  let installation = self._retained_installation
  (
    installation._retained_source._retained_connection,
    installation.write.mapping.resource,
  )
}

///|
priv enum NativeLocalFileWriteKind {
  Insert
  Delete
  Update
}

///|
fn NativeLocalSavedEffectFileRow::file_write_kind(
  self : Self,
  ordered : Bool,
) -> NativeLocalFileWriteKind? {
  match self._retained_installation.write.operation {
    "delete" => Some(Delete)
    "create" if !ordered => Some(Insert)
    "upsert" if ordered && self.version.is_empty() => Some(Insert)
    "update" => Some(Update)
    "upsert" if ordered => Some(Update)
    _ => None
  }
}

///|
fn NativeLocalSavedEffectFileRow::ordered_mutation(
  self : Self,
  kind : NativeLocalFileWriteKind,
  staging : String,
) -> @row_file.NativeRelationFileTargetMutation {
  match kind {
    Insert => InsertTarget(self.changes_wire, staging)
    Delete => DeleteTarget(self.version, staging)
    Update => UpdateTarget(self.version, self.changes_wire, staging)
  }
}

///|
pub fn NativeLocalSavedEffectFileRow::file_write_construction(
  self : Self,
  observed_bytes : Int32?,
) -> (@execution.ExecutionCapacity, Int64)? {
  let provider = self._retained_row_binding.provider
  let ordered = provider.has_ordered_key()
  guard self.file_write_kind(ordered) is Some(kind) else { return None }
  let fields = self._retained_installation.write.writable_fields.length()
  if ordered {
    return @row_file.native_relation_file_ordered_target_construction(
      provider,
      fields,
      self.identity,
      self.ordered_mutation(kind, ""),
      observed_bytes,
    )
  }
  match kind {
    Insert =>
      @row_file.native_relation_file_target_insert_construction(
        provider,
        observed_bytes,
        Some(self.changes_wire),
      )
    Delete =>
      @row_file.native_relation_file_target_delete_construction(
        provider,
        observed_bytes.unwrap_or(0),
      )
    Update =>
      @row_file.native_relation_file_target_update_construction(
        provider,
        fields,
        observed_bytes.unwrap_or(0),
        self.changes_wire,
      )
  }
}

///|
pub(all) enum NativeLocalSavedEffectFileWriteIssue {
  TargetUnavailable
  Physical(@row_file.NativeRelationFileIssue)
}

///|
/// Open the same mutation selected for the row's construction quote.
pub fn NativeLocalSavedEffectFileRow::prepare_file_write(
  self : Self,
  staging : String,
  prepare_response : (Int32) -> Bool,
  predecessor : @row_file.NativeRelationFileReplacementAck?,
  root_primitives? : @filesystem.LocalRootPrimitives,
) -> Result[
  @row_file.NativeRelationFileTargetIO,
  NativeLocalSavedEffectFileWriteIssue,
] {
  let provider = self._retained_row_binding.provider
  let ordered = provider.has_ordered_key()
  guard self.file_write_kind(ordered) is Some(kind) else {
    return Err(TargetUnavailable)
  }
  let fields = self._retained_installation.write.writable_fields
  let opened = if ordered {
    @row_file.prepare_native_relation_file_ordered_target_io(
      provider,
      if kind is Insert {
        []
      } else {
        fields
      },
      self.identity,
      self.ordered_mutation(kind, staging),
      prepare_response,
      predecessor~,
      root_primitives?,
    )
  } else {
    match kind {
      Insert =>
        @row_file.prepare_native_relation_file_target_insert_io(
          provider,
          self.identity,
          self.changes_wire,
          staging,
          prepare_response,
          predecessor~,
          root_primitives?,
        )
      Delete =>
        @row_file.prepare_native_relation_file_target_delete_io(
          provider,
          self.identity,
          self.version,
          staging,
          prepare_response,
          predecessor~,
          root_primitives?,
        )
      Update =>
        @row_file.prepare_native_relation_file_target_update_io(
          provider,
          fields,
          self.identity,
          (self.version, self.changes_wire, staging),
          prepare_response,
          predecessor~,
          root_primitives?,
        )
    }
  }
  opened.map_err(issue => Physical(issue))
}

///|
pub(all) suberror NativeLocalSavedEffectFileRowsIssue {
  InstallationUnavailable
  CheckpointUnavailable
  CapacityUnavailable
  RequestUnavailable
  RowUnavailable
  TargetUnavailable
  OutcomeUnavailable
}

///|
fn NativeLocalSavedEffectFileRow::request_text_units(self : Self) -> Int64 {
  self.request_wire.length().to_int64() +
  self.request_cid.length().to_int64() +
  self.target_cid.length().to_int64() +
  self.outcome_template.length().to_int64() +
  self.identity.length().to_int64() +
  self.changes_wire.length().to_int64() +
  self.version.length().to_int64()
}

///|
priv enum NativeOriginalFileRowOutcome[Observation] {
  FileRowApplied
  FileRowUnknown(Observation)
}

///|
fn same_effect_file(
  left : @row_file.NativeRelationFileSelection,
  right : @row_file.NativeRelationFileSelection,
) -> Bool {
  left.directory == right.directory && left.name == right.name
}

///|
/// Bound one fixed backing and one borrowed observation per admitted row.
/// The observations do not copy a File path, dispatch wire or response body.
fn native_file_frontier_construction(
  base : @execution.PreparationRepresentationUnits,
  rows : Int64,
) -> @execution.PreparationRepresentationUnits {
  {
    ..base,
    record_headers: base.record_headers + 1L + rows,
    reference_slots: base.reference_slots + 2L + 2L * rows,
    scalar_words: base.scalar_words + 2L + rows,
    owned_wire_bytes: base.owned_wire_bytes +
    @resources.managed_reference_array_placement(rows),
  }
}

///|
/// A returned and durably recorded unknown stops this physical File. An
/// independent member on another File may proceed with its own original.
/// Only an acknowledged replacement lends its generation to a successor.
fn[Observation] drive_original_file_effect_rows(
  rows : Array[NativeLocalSavedEffectFileRow],
  recent : () -> Iter[
    (
      @row_file.NativeRelationFileSelection,
      @row_file.NativeRelationFileReplacementAck,
    ),
  ],
  apply : (
    Int32,
    NativeLocalSavedEffectFileRow,
    @row_file.NativeRelationFileReplacementAck?,
  ) -> NativeOriginalFileRowOutcome[Observation] raise?,
) -> Array[(Int32, Observation)] raise? {
  let unresolved : Array[(Int32, Observation)] = Array(capacity=rows.length())
  for index, row in rows {
    let target = row._retained_row_binding._retained_selection
    if unresolved.any(prior => {
        same_effect_file(
          rows[prior.0]._retained_row_binding._retained_selection,
          target,
        )
      }) {
      continue
    }
    let predecessor = recent()
      .find_first(pair => same_effect_file(pair.0, target))
      .map(pair => pair.1)
    if apply(index, row, predecessor) is FileRowUnknown(observation) {
      unresolved.push((index, observation))
    }
  }
  unresolved
}

///|
/// Prepare the file operation rows of the same approved Run before dispatch.
/// Keep each completed row with its caller before preparing the next one.
pub fn NativeLocalEffectResumeOriginal::prepare_saved_effect_file_rows_in_original_read(
  self : Self,
  installations : Array[LocalProjectMockWriteInstallation],
  retained_rows : Array[NativeLocalSavedEffectFileRow],
) -> (@execution.ExecutionCapacity, Int64)? raise NativeLocalSavedEffectFileRowsIssue {
  let original = self
    .application_original_in_original_read()
    .unwrap_or_else(() => {
      raise NativeLocalSavedEffectFileRowsIssue::CheckpointUnavailable
    })
  guard self.subject is Some(SavedSigningSubject(read)) else {
    raise NativeLocalSavedEffectFileRowsIssue::CheckpointUnavailable
  }
  read.owner.capture.prepare_effect_file_rows_in_original_read(
    original.application_evidence(),
    installations,
    retained_rows,
    () => {
      !self.retired &&
      self.refused_saved_result_payload() is None &&
      self.same_saved_effect_application_record(read)
    },
  )
}

///|
/// Both initial and delegated applications project the same ordered rows
/// from a checked Preview. The original caller owns live authorization.
fn NativeLocalJournalCapture::prepare_effect_file_rows_in_original_read(
  self : Self,
  original : NativeEffectApplicationEvidence,
  installations : Array[LocalProjectMockWriteInstallation],
  retained_rows : Array[NativeLocalSavedEffectFileRow],
  current : () -> Bool,
) -> (@execution.ExecutionCapacity, Int64)? raise NativeLocalSavedEffectFileRowsIssue {
  guard retained_rows.is_empty() else {
    raise NativeLocalSavedEffectFileRowsIssue::InstallationUnavailable
  }
  let materials = original.materials
  let preview = original.preview
  let headers = @checked.effect_program_static_headers(
    @host.prepared_client_effect_computation_candidate(materials.prepared),
  )
  let policy = @host.client_standard_effect_computation_limits()
  let request_limits : @checkpoint.WireLimits = {
    max_wire_bytes: local_project_mock_relation_wire_bytes,
    max_nodes: local_project_mock_relation_wire_nodes,
    max_depth: local_project_mock_relation_wire_depth,
  }
  let mut demand : (@execution.ExecutionCapacity, Int64)? = None
  let mut retained_units = 0L
  for member_index in 0..<@publication.effect_preview_member_count(preview) {
    guard @publication.effect_preview_member_effect_id(preview, member_index)
      is Some(effect_id) &&
      @syntax.effect_header_at(headers, member_index) is Some(header) &&
      @syntax.effect_header_id(header) == effect_id &&
      @publication.effect_preview_row_count(preview, member_index) is Some(rows) else {
      raise NativeLocalSavedEffectFileRowsIssue::InstallationUnavailable
    }
    let descriptor = @host.client_effect_member_descriptor(
      materials.prepared,
      @syntax.effect_header_stage(header),
      effect_id,
      policy.effects.max_work,
    ).unwrap_or_else(() => {
      raise NativeLocalSavedEffectFileRowsIssue::InstallationUnavailable
    })
    let deleting = descriptor.2 == "delete"
    guard descriptor.0 == member_index &&
      @publication.effect_preview_member_kind(preview, member_index) ==
      Some(descriptor.2) &&
      @publication.effect_preview_member_source_binding_cid(
        preview, member_index,
      )
      is Some(binding_cid) &&
      @publication.effect_preview_member_resolved_contract(
        preview, member_index,
      )
      is Some(@publication.Mapping(reference, mapping_cid)) &&
      reference == descriptor.4 &&
      mapping_cid == descriptor.5 &&
      select_native_local_file_effect_installation(
        installations,
        descriptor.2,
        descriptor.3,
        reference,
        mapping_cid,
        binding_cid=Some(binding_cid),
      )
      is Some(installation) &&
      installation.target_row() is Some(row_binding) else {
      raise NativeLocalSavedEffectFileRowsIssue::InstallationUnavailable
    }
    if rows == 0 {
      continue
    }
    let outcome_limits : @checkpoint.WireLimits = {
      max_wire_bytes: row_binding.limits.page.max_bytes,
      max_nodes: row_binding.limits.page.max_nodes,
      max_depth: row_binding.limits.page.max_depth,
    }
    for row_ordinal in 0..<rows {
      let { request_wire, request_cid, identity, changes_wire, version, } = self
        .prepare_application_file_request_in_original_read(
          original,
          current,
          member_index,
          row_ordinal,
          installation,
          retained_units,
          retained_rows.length(),
          request_limits,
          ordered_key=row_binding.provider.has_ordered_key(),
        )
        .unwrap_or_else(() => {
          raise NativeLocalSavedEffectFileRowsIssue::RequestUnavailable
        })
      // Prepare every immutable response/target frame BEFORE the durable
      // dispatch and physical Writer. Oversized DATA cannot first fail to
      // encode only after a real file replacement.
      let original_row = original
        .ordered_row_original(member_index, row_ordinal)
        .unwrap_or_else(() => {
          raise NativeLocalSavedEffectFileRowsIssue::RowUnavailable
        })
      let selected_fields = installation.write.mapping.write_fields
      if deleting {
        guard selected_fields.is_empty() && changes_wire.is_empty() else {
          raise NativeLocalSavedEffectFileRowsIssue::RequestUnavailable
        }
      } else {
        guard @canonical.object_field(original_row, "intended_changes")
          is Some(intended) &&
          @canonical.object_field(intended, "value") is Some(changes) &&
          @canonical.object_field_count(changes) ==
          Some(selected_fields.length()) &&
          selected_fields.all(name => {
            @canonical.object_field(changes, name) is Some(_)
          }) else {
          raise NativeLocalSavedEffectFileRowsIssue::RequestUnavailable
        }
      }
      let target = @canonical.object_field(original_row, "target_row_identity")
      let selector = if descriptor.2 == "create" {
        // The restored key is the fixed ASCII digest derived from this same
        // Preview. Its content/occurrence remains the logical row identity.
        "\"" + identity + "\""
      } else if row_binding.provider.has_ordered_key() {
        // The approved ordered correlation is already a canonical tuple.
        identity
      } else {
        @canonical.stringify_value(
          target.unwrap_or_else(() => {
            raise NativeLocalSavedEffectFileRowsIssue::RowUnavailable
          }),
          local_project_mock_relation_wire_bytes,
          local_project_mock_relation_wire_nodes,
          local_project_mock_relation_wire_depth,
        ) catch {
          _ => raise NativeLocalSavedEffectFileRowsIssue::RowUnavailable
        }
      }
      let selected = row_binding._retained_selection
      let target_cid = @publication.effect_file_target_cid(
        installation.binding,
        selected.directory,
        selected.name,
        selected.resource,
        selector,
        row_binding.limits.page.max_bytes,
        row_binding.limits.page.max_nodes,
        row_binding.limits.page.max_depth,
      ).unwrap_or_else(() => {
        raise NativeLocalSavedEffectFileRowsIssue::TargetUnavailable
      })
      let outcome_template = (installation.codec.outcome)(
        identity,
        if row_binding.provider.has_ordered_key() {
          target
        } else {
          None
        },
        outcome_limits,
      ).unwrap_or_else(() => {
        raise NativeLocalSavedEffectFileRowsIssue::OutcomeUnavailable
      })
      // Retain before any later constructor or scope return can fail.
      let prepared_row : NativeLocalSavedEffectFileRow = {
        _retained_member_index: member_index,
        _retained_row_ordinal: row_ordinal,
        _retained_installation: installation,
        _retained_row_binding: row_binding,
        request_wire,
        request_cid,
        target_cid,
        outcome_template,
        identity,
        changes_wire,
        version,
      }
      retained_rows.push(prepared_row)
      retained_units = @execution.checked_preparation_add_product(
        retained_units,
        prepared_row.request_text_units(),
        1L,
      ).unwrap_or_else(() => {
        raise NativeLocalSavedEffectFileRowsIssue::CapacityUnavailable
      })
      let (physical, raw) = prepared_row
        .file_write_construction(None)
        .unwrap_or_else(() => {
          raise NativeLocalSavedEffectFileRowsIssue::CapacityUnavailable
        })
      demand = Some(
        match demand {
          None => (physical, raw)
          Some((prior, prior_raw)) =>
            (
              native_file_effect_capacity_envelope(prior, physical).unwrap_or_else(() => {
                  raise NativeLocalSavedEffectFileRowsIssue::CapacityUnavailable
                },
              ),
              Int64::max(prior_raw, raw),
            )
        },
      )
    }
  }
  // Explicit no-file-call inventory, not a successful missing constructor.
  // Zero rows still require the later original Set/Run/publication chain.
  demand
}

///|
/// Select the original adopted File writer before preparing rows for a saved
/// Effect. The physical application receives these same checked rows.
pub fn NativeLocalEffectResumeOriginal::prepare_adopted_file_effect_rows_in_original_read(
  self : Self,
  file : NativeLocalFileRun,
  rows : Array[NativeLocalSavedEffectFileRow],
) -> (@execution.ExecutionCapacity, Int64)? raise NativeLocalSavedEffectFileRowsIssue {
  guard file.declared_sources() is Some(declarations) else {
    raise NativeLocalSavedEffectFileRowsIssue::InstallationUnavailable
  }
  self.prepare_saved_effect_file_rows_in_original_read(
    declarations.effect_writes,
    rows,
  )
}
