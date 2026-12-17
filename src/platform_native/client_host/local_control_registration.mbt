///|
pub(all) struct NativeLocalControlRootsRegistrar {
  journal_capture : () -> Unit
  adoption_binding : () -> Unit
}

///|
/// Return the registrars for the native C callbacks when present.
#cfg(target="native")
pub fn native_local_control_roots_registrar() -> NativeLocalControlRootsRegistrar? {
  Some({
    journal_capture: register_native_local_journal_capture_roots,
    adoption_binding: register_native_local_adoption_binding_roots,
  })
}

///|
#cfg(target="js")
pub fn native_local_control_roots_registrar() -> NativeLocalControlRootsRegistrar? {
  None
}
