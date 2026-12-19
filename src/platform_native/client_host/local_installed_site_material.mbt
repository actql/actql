///|
/// The installed Site has its own preparation census on the same Host.
/// Its constructors may grow without changing the adopted Read's original.
struct NativeLocalInstalledSiteMaterial[I] {
  scope : @arena.InstalledLocalRequestScope[I]
  input : I
  mut seed : @resources.PreparationCapacity[I, Unit]?
  mut entered : Bool
}

///|
pub fn[I] prepare_native_local_installed_site_material(
  read : @arena.InstalledArenaPinnedLocalRead,
  input : I,
) -> NativeLocalInstalledSiteMaterial[I]? {
  read
  .prepare_local_request_scope(input)
  .map(scope => { scope, input, seed: None, entered: false, })
}

///|
fn[I] NativeLocalInstalledSiteMaterial::enter(self : Self[I]) -> Bool {
  if !self.entered {
    guard self.scope.enter() is Ok(_) else { return false }
    self.entered = true
  }
  true
}

///|
fn[I] NativeLocalInstalledSiteMaterial::leave(self : Self[I]) -> Bool {
  if self.entered {
    guard self.scope.leave() is Ok(_) else { return false }
    self.entered = false
  }
  true
}

///|
pub fn[I] NativeLocalInstalledSiteMaterial::acquire(
  self : Self[I],
  limits : @resources.LedgerLimits,
) -> @resources.PreparationCapacity[I, Unit]? {
  let bootstrap_bytes = 1048576L
  guard self.scope.acquire(
      2L * bootstrap_bytes,
      limits,
      {
        bootstrap_retained: bootstrap_bytes,
        bootstrap_execution: bootstrap_bytes,
      },
      grow_in_process_window=true,
    )
    is Ok((_, initial)) &&
    self.enter() &&
    @resources.start_backed_preparation_admission(initial, self.input)
    is Ok(ledger) &&
    @resources.reserve_preparation_capacity(
      ledger,
      self.input,
      0L,
      0L,
      max_borrowers=2147483647,
    )
    is Ok(seed) else {
    return None
  }
  self.seed = Some(seed)
  Some(seed)
}

///|
/// The registered constructor now owns retirement of this original token.
pub fn[I] NativeLocalInstalledSiteMaterial::accept_cleanup(
  self : Self[I],
) -> Unit {
  self.seed = None
}

///|
pub fn[I] NativeLocalInstalledSiteMaterial::finish_construction(
  self : Self[I],
  constructed : Bool,
) -> Bool {
  self.leave() &&
  constructed &&
  self.scope.return_unused_capacity_after_cleanup() is Ok(_)
}

///|
pub fn[I] NativeLocalInstalledSiteMaterial::close(self : Self[I]) -> Bool {
  // A constructor that never accepted custody leaves the untouched seed here.
  if self.seed is Some(seed) {
    guard self.enter() &&
      @resources.abort_preparation_capacity_after_cleanup(seed, self.input)
      is Ok(true) else {
      return false
    }
    self.seed = None
  }
  self.leave() && self.scope.close() is Ok(_)
}
