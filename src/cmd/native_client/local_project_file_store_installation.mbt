///|
// A selected Native installation occurrence. This binds metadata to the
// original Project file and Runtime observation. The Effect caller still
// admits the draft row, checks write authority, and acquires its physical Root.
priv struct LocalProjectFileStoreInstallation {
  file : LocalProjectFileInput
  target : @row_host.LocalFileStoreTargetIdentity
  declaration : @row_host.RowDeclaration
  binding_cid : String
  authority : String
  runtime_cid : String
  owner_cid : String
  _retained_owner : @run_host.ClientEffectTargetInstallationData
}

///|
fn LocalCommandPreparationOriginal::bind_project_file_store_installations(
  self : Self,
  files : LocalProjectFileInputs,
  capture : @local_host.NativeLocalJournalCapture,
  runtime : @local_host.NativeLocalPackagedRuntime,
  principal : String,
) -> Array[LocalProjectFileStoreInstallation] raise ClientStop {
  guard local_project_file_environment_owner_current(self, files) &&
    self.journal is Some(original_capture) &&
    physical_equal(original_capture, capture) &&
    self.runtime is Some(original_runtime) &&
    physical_equal(original_runtime, runtime) else {
    stop("LocalBusinessOriginalUnavailable")
  }
  local_host_metadata_prepare(0L, local_host_metadata_entry_bytes)
  let manifest = command_preparation_result(
    runtime.manifest().map_err(issue => CommandRuntime(issue)),
    stage=Some("project-file-store-runtime"),
  )
  let runtime_wire = @run_host.client_native_local_runtime_original(manifest)
  let runtime_peak = local_host_metadata_price({
    ..local_host_metadata_units(16L, 24L, 180L, 160L),
    owned_wire_bytes: 4L * runtime_wire.length().to_int64() + 192L,
  })
  // The Runtime's wire is borrowed. Charge the new digest and the actual
  // UTF-8 input/hash frame before computing it.
  local_host_metadata_prepare(
    local_host_metadata_price(local_host_metadata_units(1L, 0L, 0L, 71L)),
    runtime_peak,
  )
  let runtime_cid = "sha256:" + @sha.hex(@utf8.encode(runtime_wire))
  let slots = @execution.preparation_array_representation(
      1L,
      2L * files.files.length().to_int64(),
      true,
    )
    .bind(@execution.preparation_representation_cost)
    .unwrap_or_else(() => stop("InvalidProjectBindings"))
  local_host_metadata_prepare(slots, slots)
  let result : Array[LocalProjectFileStoreInstallation] = []
  for entry in files.files {
    guard files.environment_declaration(entry) is Some(declaration) &&
      entry.declaration is Some((_, scope, _)) &&
      @row_host.local_file_store_target_identity(declaration) is Some(target) else {
      stop("InvalidProjectBindings")
    }
    // Account scope identifies the adopted installation. It carries no
    // decision to write this Collection or to send a particular Effect row.
    let authority = command_preparation_result(
      capture
      .authority_scope_cid_in_original_read(principal, entry.name)
      .map_err(issue => CommandAdoption(issue)),
      stage=Some("project-file-store-authority"),
    )
    if !local_project_file_environment_owner_current(self, files) {
      stop("LocalBusinessOriginalUnavailable")
    }
    // These fixed profile strings and all CIDs are ASCII, and the sole
    // connector ID has the original 128-byte limit. The existing Common
    // issuer measures then emits at most one closed owner body at this site.
    guard @encode.text_writer_construction_inventory(2048, 32, 4)
      is Some(writer) &&
      @encode.hash_writer_construction_inventory(6, 2) is Some(hash) else {
      stop("InvalidProjectBindings")
    }
    let peak = local_host_metadata_price({
      record_headers: 2L * writer.record_headers + hash.record_headers + 22L,
      reference_slots: 2L * writer.reference_slots + hash.reference_slots + 64L,
      scalar_words: 2L * writer.scalar_words + hash.scalar_words + 192L,
      owned_utf16_units: 2L * writer.owned_utf16_units +
      hash.owned_utf16_units +
      4096L,
      owned_wire_bytes: hash.owned_wire_bytes + 2048L,
    })
    local_host_metadata_prepare(0L, peak)
    let binding_cid = @local_host.native_local_file_store_installation_binding(
      declaration, scope, authority,
    ).unwrap_or_else(() => stop("InvalidProjectBindings"))
    let (owner_cid, owner_wire, owner) = @run_host.issue_client_effect_target_installation_data([
        binding_cid,
        entry.name,
        "local",
        "local/0.1",
        binding_cid,
        "actql-installed-row-effect-continuation/0.1",
        "binding_cid",
        "actql-installed-row-effect-dispatch/0.1",
        "actql-installed-row-effect-recovery/0.1",
        "actql-installed-row-effect-source/0.1",
        "actql-installed-row-effect-check/0.1",
        "actql-installed-row-effect-unit/0.1",
        runtime_cid,
      ],
    ).unwrap_or_else(() => stop("InvalidProjectBindings"))
    // Retain the issued owner, not its parser, writer or SHA scratch.
    let held = local_host_metadata_price(
      local_host_metadata_units(
        6L,
        17L,
        4L,
        owner_wire.length().to_int64() + 284L,
      ),
    )
    local_host_metadata_prepare(held, held)
    result.push({
      file: entry,
      target,
      declaration,
      binding_cid,
      authority,
      runtime_cid,
      owner_cid,
      _retained_owner: owner,
    })
  }
  result
}
