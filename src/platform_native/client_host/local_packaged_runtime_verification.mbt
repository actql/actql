///|
priv struct NativeLocalRuntimeVerification {
  root : @filesystem.Root
  ownership : @filesystem.NativeFileOwnership
  mut pending : Bytes?
  mut writer : @filesystem.Writer?
}

///|
let local_runtime_verification_name : String = "runtime-verification"

///|
let local_runtime_verification_staging : String = "runtime-verification.stage"

///|
/// Bound to the already checked manifest and the complete, ordered set of
/// fresh physical observations. The receipt only permits digest reuse.
fn local_runtime_generation_record(
  runtime : NativeLocalPackagedRuntime,
  location : (String, Int32)?,
  manifest_sha256 : String,
  members : Array[@host.ClientNativeLocalRuntimeMember],
) -> Bytes? raise LocalRuntimeStop {
  guard location is Some((location, ceiling)) &&
    local_runtime_path_valid(location) else {
    return None
  }
  let root = match
    @filesystem.open_private_root_in_current_read_context_with_custody(
      location, ceiling,
    ) {
    Ok(root) => root
    Err(failure) => {
      if failure.retry_cleanup() is Err(_) {
        runtime.root_open_failure = Some(failure)
        local_runtime_stop(CleanupPending)
      }
      return None
    }
  }
  guard root.private_ownership() is Ok(ownership) && root.writable() else {
    if root.close() is Err(_) {
      runtime.roots.push(root)
      local_runtime_stop(CleanupPending)
    }
    return None
  }
  runtime.verification = Some({ root, ownership, pending: None, writer: None, })
  let header = b"AQLRTV01"
  let record = FixedArray::make(
    header.length() + runtime.witnesses.length() * 120,
    b'\x00',
  )
  record.blit_from_bytes(0, header, 0, header.length())
  for index, original in runtime.witnesses {
    guard original.generation_facts() is Ok(facts) && facts.length() == 56 else {
      return None
    }
    let digest = @utf8.encode(
      if index == 0 {
        manifest_sha256
      } else {
        members[index - 1].sha256
      },
    )
    guard digest.length() == 64 else { return None }
    let offset = header.length() + index * 120
    record.blit_from_bytes(offset, facts, 0, facts.length())
    record.blit_from_bytes(offset + facts.length(), digest, 0, digest.length())
  }
  Some(Bytes::from_array(record))
}

///|
fn local_runtime_read_verification(
  runtime : NativeLocalPackagedRuntime,
  owner : NativeLocalRuntimeVerification,
  expected : Bytes,
) -> Bool raise LocalRuntimeStop {
  guard owner.root.observe_file(local_runtime_verification_name) is Ok(file) &&
    file.mode() is Ok(0o600) &&
    file.generation() is Ok(generation) &&
    generation.size == expected.length().to_int64() else {
    return false
  }
  let reader = match file.open_reader_with_custody() {
    Ok(reader) => reader
    Err(failure) => {
      if failure.retry_cleanup() is Err(_) {
        runtime.reader_open_failure = Some(failure)
        local_runtime_stop(CleanupPending)
      }
      return false
    }
  }
  match local_adoption_read_reader(reader, generation, original=Some(file)) {
    Ok((body, _)) =>
      body == expected &&
      file.check_current() is Ok(_) &&
      owner.root.writable() &&
      owner.root.private_ownership() is Ok(current) &&
      current == owner.ownership
    Err(ReadPending(reader, _)) => {
      runtime.reader = Some(reader)
      local_runtime_stop(CleanupPending)
    }
    Err(_) => false
  }
}

///|
fn local_runtime_close_verification(
  runtime : NativeLocalPackagedRuntime,
) -> Result[Unit, NativeLocalPackagedRuntimeIssue] {
  guard runtime.verification is Some(owner) else { return Ok(()) }
  if owner.writer is Some(writer) {
    if !writer.is_sealed() && writer.cancel() is Err(_) {
      return Err(CleanupPending)
    }
    owner.writer = None
  }
  if owner.root.close() is Err(_) {
    return Err(CleanupPending)
  }
  runtime.verification = None
  Ok(())
}

///|
fn local_runtime_reclaim_verification(
  root : @filesystem.Root,
  name : String,
) -> Bool {
  match root.inspect_generation(name) {
    Ok(None) => true
    Ok(Some(generation)) => root.reclaim_generation(name, generation) is Ok(_)
    Err(_) => false
  }
}

///|
fn local_runtime_write_verification(
  owner : NativeLocalRuntimeVerification,
  body : Bytes,
) -> Unit {
  let root = owner.root
  guard root.writable() &&
    root.lock_original_directory(owner.ownership, shared=false) is Ok(_) &&
    local_runtime_reclaim_verification(root, local_runtime_verification_staging) else {
    return
  }
  guard root.create_writer(
      local_runtime_verification_staging,
      body.length().to_int64(),
    )
    is Ok(writer) else {
    return
  }
  owner.writer = Some(writer)
  if writer.append(body) is Ok(_) &&
    local_runtime_reclaim_verification(root, local_runtime_verification_name) {
    ignore(writer.seal(local_runtime_verification_name))
  }
}

///|
/// Refresh the optional receipt only after the installed command succeeds.
pub fn NativeLocalPackagedRuntime::remember_verified_generations(
  self : NativeLocalPackagedRuntime,
) -> Unit {
  guard self.verification is Some(owner) &&
    owner.pending is Some(body) &&
    local_runtime_read_begin(self) is Ok(_) else {
    return
  }
  if self.witnesses.all(original => original.check_current() is Ok(_)) {
    local_runtime_write_verification(owner, body)
  }
  owner.pending = None
  ignore(
    local_runtime_read_finish(self, local_runtime_close_verification(self)),
  )
}
