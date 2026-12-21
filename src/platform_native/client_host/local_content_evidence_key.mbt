///|
fn open_native_content_evidence_key(
  root : @filesystem.Root,
  installation : @host.ClientLocalJournalInstallationOriginal,
  authority : String,
  crypto : @crypto.Library,
  fresh~ : Bool,
) -> Result[Bytes, NativeLocalAdoptionIssue] {
  let store_id = @host.client_local_journal_installation_store_id(installation)
  guard @host.client_publication_logical_store_binding(
      store_id, "local", authority,
    )
    is Ok(binding) else {
    return Err(Encoding)
  }
  @host.select_client_content_evidence_key(
    binding,
    if fresh {
      CreateContentKey
    } else {
      ReopenContentKey
    },
    {
      random: () => {
        crypto
        .random_bytes(32)
        .map_err(issue => NativeLocalAdoptionIssue::Crypto(issue))
      },
      read: (file, maximum) => {
        guard root.observe_file(file.filename()) is Ok(original) &&
          original.mode() is Ok(0o600) &&
          original.generation() is Ok(generation) &&
          generation.size >= 0L &&
          generation.size <= maximum.to_int64() + 1L else {
          return Err(ContentEvidenceKeyUnavailable)
        }
        local_adoption_reader_result(original.open_reader_with_custody())
        .bind(reader => {
          local_adoption_read_reader(
            reader,
            generation,
            original=Some(original),
          )
        })
        .map(value => value.0)
      },
      create: (file, body) => {
        local_adoption_write(root, file.filename(), body).bind(_ => {
          root.sync_directory().map_err(issue => Filesystem(issue))
        })
      },
    },
  ).map_err(issue => {
    match issue {
      ContentKeyFileFailure(cause) => cause
      ContentKeyChanged | ContentKeyMaterialChanged | ContentKeySize =>
        ContentEvidenceKeyUnavailable
    }
  })
}

///|
/// The retained Standard SDK Account and Store have already been matched to
/// this installation. That recipe's key lives under its protected checkpoints
/// Root and is bound to the exact admitted Store authority.
fn open_native_retained_standard_content_evidence_key(
  parent : @filesystem.Root,
  installation : @host.ClientLocalJournalInstallationOriginal,
  authority : String,
  crypto : @crypto.Library,
  custody : NativeLocalAdoptionOpenFailure?,
) -> Result[Bytes, NativeLocalAdoptionIssue] {
  guard custody is Some(owner) else { return Err(CustodyLost) }
  let name = "checkpoints"
  guard parent.inspect_directory(name) is Ok(Some(expected)) else {
    return Err(ContentEvidenceKeyUnavailable)
  }
  local_adoption_open_child(parent, name, custody).bind(root => {
    owner.content_key_root = Some(root)
    guard root.private_ownership() is Ok(actual) && actual == expected else {
      return Err(ContentEvidenceKeyUnavailable)
    }
    open_native_content_evidence_key(
      root,
      installation,
      authority,
      crypto,
      fresh=false,
    ).bind(key => {
      guard parent.inspect_directory(name) is Ok(Some(current)) &&
        current == expected &&
        root.private_ownership() is Ok(held) &&
        held == expected else {
        return Err(ContentEvidenceKeyUnavailable)
      }
      root
      .close()
      .map_err(issue => Filesystem(issue))
      .map(_ => {
        owner.content_key_root = None
        key
      })
    })
  })
}

///|
/// Keep the original epoch custody refusal in the captured Journal Read.
/// The encryption key is borrowed only from the adopted private installation.
fn native_content_evidence_key(
  host : NativeLocalHostConnection,
  reads : NativeClientJournalReadAccess,
) -> Result[Bytes, NativeLocalAdoptionIssue] {
  guard host.session.content_evidence_key is Some(key) else {
    return Err(ContentEvidenceKeyUnavailable)
  }
  read_epoch_custody(host.database, reads=Some(reads))
  .map(_ => key)
  .map_err(issue => Epoch(issue))
}
