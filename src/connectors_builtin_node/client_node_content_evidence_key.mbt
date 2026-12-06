///|
#module("node:crypto")
extern "js" fn node_content_random_bytes(size : Int32) -> Bytes = "randomBytes"

///|
#module("node:crypto")
extern "js" fn node_content_random_name() -> String = "randomUUID"

///|
#module("node:path")
extern "js" fn node_content_path(parent : String, name : String) -> String = "join"

///|
#module("node:fs")
extern "js" fn node_content_mkdir(path : String, mode : Int32) -> Unit = "mkdirSync"

///|
#module("node:fs")
extern "js" fn node_content_open(
  path : String,
  flags : String,
  mode : Int32,
) -> Int32 = "openSync"

///|
#module("node:fs")
extern "js" fn node_content_close(fd : Int32) -> Unit = "closeSync"

///|
#module("node:fs")
extern "js" fn node_content_sync(fd : Int32) -> Unit = "fsyncSync"

///|
#module("node:fs")
extern "js" fn node_content_read(
  fd : Int32,
  buffer : Bytes,
  offset : Int32,
  length : Int32,
  position : Int32,
) -> Int32 = "readSync"

///|
#module("node:fs")
extern "js" fn node_content_write(fd : Int32, body : Bytes) -> Unit = "writeFileSync"

///|
#module("node:fs")
extern "js" fn node_content_rename(
  old_path : String,
  new_path : String,
) -> Unit = "renameSync"

///|
#module("node:fs")
extern "js" fn node_content_unlink(path : String) -> Unit = "unlinkSync"

///|
extern "js" fn node_content_is_regular(path : String) -> Bool =
  #| path => process.getBuiltinModule("node:fs").statSync(path).isFile()

///|
extern "js" fn node_content_slice(body : Bytes, size : Int32) -> Bytes =
  #| (body, size) => body.subarray(0, size)

///|
extern "js" fn node_retire_content_key(key : Bytes) -> Unit = "key => { key.fill(0); }"

///|
fn[T] with_node_content_file(
  path : String,
  flags : String,
  consume : (Int32) -> Result[T, @node_journal.HostError],
) -> Result[T, @node_journal.HostError] {
  @node_journal.attempt(() => node_content_open(path, flags, 0o600)).bind(fd => {
    defer ignore(@node_journal.attempt(() => node_content_close(fd)))
    consume(fd)
  })
}

///|
fn node_read_content_key_file(
  path : String,
  size : Int32,
) -> Result[Bytes, @node_journal.HostError] {
  @node_journal.attempt(() => node_content_is_regular(path)).bind(regular => {
    guard regular else {
      return Err(node_publication_coded_error("PrivateEvidenceKeyUnavailable"))
    }
    with_node_content_file(path, "r", fd => {
      let body = Bytes::make(size + 1, b'\x00')
      match
        @node_journal.attempt(() => node_content_read(fd, body, 0, size + 1, 0)) {
        Ok(read) if read == size => Ok(node_content_slice(body, size))
        result => {
          node_retire_content_key(body)
          match result {
            Err(cause) => Err(cause)
            Ok(_) =>
              Err(node_publication_coded_error("PrivateEvidenceKeyChanged"))
          }
        }
      }
    })
  })
}

///|
fn node_write_content_key_file(
  temporary : String,
  path : String,
  body : Bytes,
) -> Result[Unit, @node_journal.HostError] {
  with_node_content_file(temporary, "wx", fd => {
    let result = @node_journal.attempt(() => {
      node_content_write(fd, body)
      node_content_sync(fd)
      node_content_rename(temporary, path)
    })
    if result is Err(_) {
      ignore(@node_journal.attempt(() => node_content_unlink(temporary)))
    }
    result
  })
}

///|
fn content_evidence_filename(
  file : @publication_host.ClientContentKeyFile,
) -> String {
  match file {
    ContentKeyIntent => "private-evidence-initialization.json"
    ContentKeyMaterial => "private-evidence.key"
    ContentKeyAdoption => "private-evidence-adopted.json"
  }
}

///|
fn node_publication_content_key_issue(
  issue : @publication_host.ClientContentKeyIssue[@node_journal.HostError],
) -> @node_journal.HostError {
  match issue {
    ContentKeyFileFailure(cause) => cause
    ContentKeyChanged | ContentKeyEncoding =>
      node_publication_coded_error("PrivateEvidenceKeyUnavailable")
  }
}

///|
#export_name("clientInstallNodeContentEvidenceKey")
pub fn client_install_node_content_evidence_key(
  installation : ClientNodeLocalJournalInstallation,
  root : String,
  authority : String,
  startup : String,
) -> Result[Bytes, @node_journal.HostError] {
  let store_id = @publication_host.client_local_journal_installation_store_id(
    installation.installation,
  )
  guard @publication_host.client_publication_logical_store_binding(
      store_id, "local", authority,
    )
    is Ok(binding) else {
    return Err(
      node_publication_coded_error("InvalidPrivateEvidenceInstallation"),
    )
  }
  let seed : @publication_host.ClientContentKeySource = match startup {
    "fresh" => CreateContentKey
    "retained" => ReopenContentKey
    _ =>
      return Err(
        node_publication_coded_error("InvalidPrivateEvidenceInstallation"),
      )
  }
  let path = node_content_path(root, "checkpoints")
  let fresh = seed is CreateContentKey
  if fresh {
    guard @node_journal.attempt(() => node_content_mkdir(path, 0o700)) is Ok(_) else {
      return Err(node_publication_coded_error("PrivateEvidenceKeyUnavailable"))
    }
  }
  let key : Ref[Bytes?] = Ref(None)
  defer (if key.val is Some(original) { node_retire_content_key(original) })
  @publication_host.select_client_content_evidence_key(binding, seed, {
    random: () => {
      @node_journal.attempt(() => {
        let original = node_content_random_bytes(32)
        key.val = Some(original)
        original
      })
    },
    read: (file, size) => {
      node_read_content_key_file(
        node_content_path(path, content_evidence_filename(file)),
        size,
      ).map(original => {
        if file is ContentKeyMaterial {
          key.val = Some(original)
        }
        original
      })
    },
    create: (file, body) => {
      let temporary = node_content_path(
        path,
        ".private-evidence-" + node_content_random_name(),
      )
      node_write_content_key_file(
        temporary,
        node_content_path(path, content_evidence_filename(file)),
        body,
      )
    },
  })
  .map_err(node_publication_content_key_issue)
  .bind(original => {
    if fresh {
      with_node_content_file(path, "r", fd => {
        @node_journal.attempt(() => node_content_sync(fd))
      })
      .bind(_ => {
        with_node_content_file(root, "r", fd => {
          @node_journal.attempt(() => node_content_sync(fd))
        })
      })
      .map(_ => original)
    } else {
      Ok(original)
    }
  })
  .map(original => {
    key.val = None
    original
  })
}
