///|
priv struct NativeLocalSavedAccountOriginal {
  root : @filesystem.Root
  ownership : @filesystem.NativeFileOwnership
  generation : @filesystem.NativeFileGeneration
  body : Bytes
  principal : String
}

///|
#borrow(destination)
extern "C" fn native_effective_account_name(
  destination : Bytes,
  capacity : Int32,
) -> Int32 = "actql_native_client_effective_account_name"

///|
fn open_native_local_saved_account(
  parent : @filesystem.Root,
  source_name : String,
  source_body : Bytes,
  custody : NativeLocalAdoptionOpenFailure?,
  construction : ((@authorization.AccountConfigurationConstruction) -> Bool)?,
) -> Result[NativeLocalSavedAccountOriginal, NativeLocalAdoptionIssue] {
  guard custody is Some(owner) else { return Err(InvalidInput) }
  let root = match local_adoption_open_child(parent, "account", custody) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  owner.live_account_root = Some(root)
  let ownership = match root.private_ownership() {
    Ok(value) => value
    Err(issue) => return Err(Filesystem(issue))
  }
  let (body, generation) = match
    local_account_read(
      root,
      source_name,
      Some(Int64::min(65536L, source_body.length().to_int64())),
      construction,
      retain=true,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard body == source_body &&
    parent.inspect_directory("account") is Ok(Some(current)) &&
    current == ownership &&
    root.verify_generation(source_name, generation) else {
    return Err(SourceChanged)
  }
  if construction is Some(prepare) &&
    !prepare(local_account_file_read_construction(256L, true)) {
    return Err(ConfigurationLimit)
  }
  let name = Bytes::make(256, 0)
  let size = native_effective_account_name(name, name.length())
  guard size > 0 && size <= name.length() else { return Err(ForeignAccount) }
  let principal = @utf8.decode(name[0:size]) catch {
    _ => return Err(ForeignAccount)
  }
  Ok({ root, ownership, generation, body, principal, })
}

///|
fn NativeLocalSavedAccountOriginal::check_current(
  self : Self,
  parent : @filesystem.Root,
  name : String,
  construction : ((@authorization.AccountConfigurationConstruction) -> Bool)?,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  let (body, generation) = match
    local_account_read(
      self.root,
      name,
      Some(self.generation.size),
      construction,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard body == self.body &&
    generation == self.generation &&
    self.root.private_ownership() is Ok(held) &&
    held == self.ownership &&
    parent.inspect_directory("account") is Ok(Some(current)) &&
    current == self.ownership &&
    self.root.verify_generation(name, generation) else {
    return Err(SourceChanged)
  }
  Ok(())
}
