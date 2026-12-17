///|
/// Return the registrar for the native journal C callbacks when present.
#cfg(target="native")
pub fn native_local_journal_roots_registrar() -> (() -> Unit)? {
  Some(register_native_local_journal_capture_roots)
}

///|
#cfg(target="js")
pub fn native_local_journal_roots_registrar() -> (() -> Unit)? {
  None
}

///|
/// Return the registrar for the native adoption C callbacks when present.
#cfg(target="native")
pub fn native_local_adoption_roots_registrar() -> (() -> Unit)? {
  Some(register_native_local_adoption_binding_roots)
}

///|
#cfg(target="js")
pub fn native_local_adoption_roots_registrar() -> (() -> Unit)? {
  None
}
