///|
test "Node evidence cipher opens the existing Native Store vector" {
  let key = Bytes::makei(32, i => i.to_byte())
  let cid = "sha256:0000000000000000000000000000000000000000000000000000000000000000"
  let aad = @publication.private_evidence_aad("effect_capture", cid).unwrap()
  let fixture = @utf8.encode(
    (
      #|{"version":"actql-private-publication-evidence/0.1","nonce":"AAECAwQFBgcICQoL","tag":"Kl0I/chTHRBRVhomWM83vQ==","ciphertext":"KWOicrOA72v/KOHqxYxVCPW/41GeGDpRXg6d8WgbZQ=="}
    ),
  )
  let plaintext = b"native-private-evidence-fixture"
  assert_eq(
    open_node_private_evidence(fixture, aad, key, @publication.EvidenceLeaf),
    Some(plaintext),
  )
  let envelope = seal_node_private_evidence_bytes(key, aad, plaintext).unwrap()
  assert_eq(
    open_node_private_evidence(envelope, aad, key, @publication.EvidenceLeaf),
    Some(plaintext),
  )
}
