///|
test "effect declarations use the original installed implementation" {
  let descriptions : Array[CapabilityDescription] = [
    { name: "writer", acquisition: false, fixed_compute: false, effect: true, },
    { name: "reader", acquisition: true, fixed_compute: false, effect: false, },
  ]
  let registry = prepare_capability_registry(descriptions, 2, 12).unwrap()
  let writer = capability_registration_at(registry, 0).unwrap()
  let reader = capability_registration_at(registry, 1).unwrap()
  let installed = install_capability_implementations(
    registry,
    [(writer, 71)],
    2,
  ).unwrap()
  let project = fn(registration) {
    prepare_effect_declaration(
      installed,
      registration,
      revision="writer/0.3",
      resource="records",
      operation=Create,
      route=SingleSerial,
      atomicity=PerItem,
      credential_operation="records:create",
    )
  }
  let declared = project(writer).unwrap()
  inspect(
    capability_registration_selection_key(declared.registration),
    content="writer",
  )
  inspect(declared.revision, content="writer/0.3")
  inspect(declared.resource, content="records")
  assert_eq(declared.operation, Create)
  assert_eq(declared.route, SingleSerial)
  assert_eq(declared.atomicity, PerItem)
  inspect(declared.credential_operation, content="records:create")
  assert_eq(declared.implementation, 71)
  assert_true(project(reader) is Err(NotAnEffectRegistration))

  let other = prepare_capability_registry(descriptions, 2, 12).unwrap()
  let foreign = capability_registration_at(other, 0).unwrap()
  assert_true(project(foreign) is Err(ImplementationUnavailable))
  close_capability_registry(registry)
  assert_true(project(writer) is Err(ImplementationUnavailable))
}
