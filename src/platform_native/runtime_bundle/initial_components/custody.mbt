///|
/// Original component custody shared by the installed Native commands.
/// The caller retains its own entry and path-selection fence.
struct NativeInitialComponents {
  mut sqlite : @sqlite.Library?
  mut failed_sqlite : @sqlite.NativeSqliteLibraryLoadFailure?
  mut crypto_component : @signature.OriginalCryptoComponent?
  mut crypto : @signature.Library?
}

///|
pub fn NativeInitialComponents::new() -> NativeInitialComponents {
  { sqlite: None, failed_sqlite: None, crypto_component: None, crypto: None, }
}

///|
fn NativeInitialComponents::has_sqlite(self : NativeInitialComponents) -> Bool {
  self.sqlite is Some(_) || self.failed_sqlite is Some(_)
}

///|
fn NativeInitialComponents::has_crypto(self : NativeInitialComponents) -> Bool {
  self.crypto is Some(_) || self.crypto_component is Some(_)
}

///|
pub fn NativeInitialComponents::is_empty(
  self : NativeInitialComponents,
) -> Bool {
  !self.has_sqlite() && !self.has_crypto()
}

///|
pub fn NativeInitialComponents::sqlite(
  self : NativeInitialComponents,
) -> @sqlite.Library? {
  self.sqlite
}

///|
pub fn NativeInitialComponents::crypto(
  self : NativeInitialComponents,
) -> @signature.Library? {
  self.crypto
}

///|
pub fn NativeInitialComponents::close(self : NativeInitialComponents) -> Bool {
  if self.crypto is Some(original) {
    if original.close_checked() is Err(_) {
      return false
    }
    self.crypto = None
  }
  if self.crypto_component is Some(original) {
    if original.close_checked() is Err(_) {
      return false
    }
    self.crypto_component = None
  }
  if self.failed_sqlite is Some(original) {
    if original.retry_cleanup() is Err(_) {
      return false
    }
    self.failed_sqlite = None
  }
  if self.sqlite is Some(original) {
    if original.close_checked() is Err(_) {
      return false
    }
    self.sqlite = None
  }
  true
}

///|
pub fn NativeInitialComponents::load_sqlite(
  self : NativeInitialComponents,
  path : String,
  heap_bytes : Int64,
  diagnostic_bytes : Int32,
) -> Result[@sqlite.Library, String] {
  if self.has_sqlite() {
    return Err("original SQLite acquisition already attempted")
  }
  match
    @sqlite.load_current_component_with_custody(
      path, heap_bytes, diagnostic_bytes,
    ) {
    Ok(original) => {
      self.sqlite = Some(original)
      Ok(original)
    }
    Err(RefusedBeforeAcquisition(_)) =>
      Err("SQLite component acquisition refused")
    Err(CleanupRequired(original)) => {
      self.failed_sqlite = Some(original)
      Err("SQLite component acquisition cleanup pending")
    }
  }
}

///|
pub fn NativeInitialComponents::load_crypto(
  self : NativeInitialComponents,
  path : String,
  heap_bytes : Int64,
  diagnostic_bytes : Int32,
) -> Result[@signature.Library, String] {
  if self.has_crypto() {
    return Err("original Crypto acquisition already attempted")
  }
  let component = match
    @signature.load_current_crypto_component(path, heap_bytes, diagnostic_bytes) {
    Ok(ReadyCryptoComponent(original)) => {
      self.crypto_component = Some(original)
      original
    }
    Ok(PendingCryptoComponent(original, _)) => {
      self.crypto_component = Some(original)
      return Err("Crypto component acquisition cleanup pending")
    }
    Err(_) => return Err("Crypto component acquisition refused")
  }
  match component.new_library() {
    Ok(ReadyCryptoLibrary(original)) => {
      self.crypto = Some(original)
      Ok(original)
    }
    Ok(PendingCryptoLibrary(original, _)) => {
      self.crypto = Some(original)
      Err("Crypto Library acquisition cleanup pending")
    }
    Err(_) => Err("Crypto Library acquisition refused")
  }
}
