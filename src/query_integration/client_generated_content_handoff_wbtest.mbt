///|
test "generated Content refuses handoff after its issuer retires availability" {
  acquired_serialization_generation_fixture(revoke_issuer=true)
}
