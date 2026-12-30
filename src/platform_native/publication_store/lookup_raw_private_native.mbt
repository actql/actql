///|
/// Borrow the adopted installation key for this Store only. The Source never
/// receives key bytes or a general encryption operation.
struct NativeLookupRawProtection {
  store : Store
  crypto : @signature.Library
  key : Bytes
}

///|
pub fn Store::prepare_lookup_raw_protection(
  self : Store,
  crypto : @signature.Library,
  key : Bytes,
) -> Result[NativeLookupRawProtection, NativePublicationStoreIssue] {
  if self.closed {
    return Err(Closed)
  }
  if self.retiring {
    return Err(CleanupPending)
  }
  guard key.length() == 32 else { return Err(PrivateEvidence(InvalidInput)) }
  Ok({ store: self, crypto, key, })
}

///|
// The existing evidence leaf bounds one AEAD operation. The response may span
// several leaves. Its exact byte length still determines the file reservation.
priv struct LookupRawExtent {
  content : Int32
  metadata : Int32
  descriptor : Int32
  envelope : Int32
  quoted_envelope : Int64
}

///|
fn lookup_raw_extent(
  original : @publication.PublicationContract,
  size : Int64,
) -> LookupRawExtent? {
  let leaf = @publication.EvidenceLeaf.limit()
  guard size >= 0L &&
    size <= 2147483647L &&
    @scalar.admit_utf8_length(
      @publication.publication_contract_json(original),
      leaf,
    )
    is Ok(metadata) else {
    return None
  }
  let frames = (size + leaf.to_int64() - 1L) / leaf.to_int64()
  let descriptor = metadata + 28 * frames.to_int()
  guard @publication.private_evidence_embedded_record_bytes(descriptor)
    is Some((envelope, quoted_envelope)) else {
    return None
  }
  Some({
    content: size.to_int(),
    metadata,
    descriptor,
    envelope,
    quoted_envelope,
  })
}

///|
// Only the verified original remains reachable after the final I/O return.
// A descriptor authenticates the ordered nonce/tag pairs for the file, so a
// leaf cannot be moved, truncated or substituted under another attempt.
priv struct LookupRawCustody {
  original : @publication.PublicationContract
  extent : LookupRawExtent
  mut protection : NativeLookupRawProtection?
  mut descriptor : Bytes?
}

///|
fn LookupRawCustody::write(
  self : Self,
  writer : @filesystem.Writer,
  bytes : Bytes,
) -> Result[String, NativePublicationStoreIssue] {
  guard self.protection is Some(loan) &&
    bytes.length() == self.extent.content &&
    @publication.lookup_raw_response_evidence_aad(self.original)
    is Some((descriptor_aad, content_aad)) else {
    return Err(StateCollision)
  }
  let wire = @utf8.encode(@publication.publication_contract_json(self.original))
  let descriptor = FixedArray::make(self.extent.descriptor, (0 : Byte))
  descriptor.blit_from_bytes(0, wire, 0, wire.length())
  let mut header = wire.length()
  let mut offset = 0
  while offset < bytes.length() {
    let length = Int32::min(
      bytes.length() - offset,
      @publication.EvidenceLeaf.limit(),
    )
    let part = if length == bytes.length() {
      bytes
    } else {
      bytes[offset:offset + length].to_owned()
    }
    let encrypted = match
      loan.crypto.original_private_evidence_cipher(
        loan.key,
        content_aad,
        part,
        length,
        true,
      ) {
      Ok(value) if value.length() == length + 28 => value
      Ok(_) => return Err(PrivateEvidence(CipherRejected))
      Err(issue) => return Err(PrivateEvidence(issue))
    }
    descriptor.blit_from_bytes(header, encrypted, 0, 12)
    descriptor.blit_from_bytes(header + 12, encrypted, length + 12, 16)
    match filesystem(writer.append(encrypted[12:length + 12].to_owned())) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
    header += 28
    offset += length
  }
  let plaintext = descriptor.unsafe_reinterpret_as_bytes()
  let envelope = match
    seal_original_private_evidence(
      loan.crypto,
      loan.key,
      descriptor_aad,
      plaintext,
      EvidenceLeaf,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let wire = @utf8.decode(envelope) catch {
    _ => return Err(PrivateEvidence(CipherRejected))
  }
  self.descriptor = Some(plaintext)
  Ok(wire)
}

///|
fn LookupRawCustody::restore_descriptor(self : Self, wire : String) -> Bool {
  guard self.protection is Some(loan) &&
    wire.length() == self.extent.envelope &&
    @scalar.admit_utf8_length(wire, self.extent.envelope) is Ok(_) &&
    @publication.lookup_raw_response_evidence_aad(self.original)
    is Some((descriptor_aad, _)) &&
    open_original_private_evidence(
      loan.crypto,
      loan.key,
      descriptor_aad,
      @utf8.encode(wire),
      EvidenceLeaf,
    )
    is Ok(plaintext) &&
    plaintext.length() == self.extent.descriptor else {
    return false
  }
  let expected = @utf8.encode(
    @publication.publication_contract_json(self.original),
  )
  guard plaintext[:expected.length()] == expected[:] else { return false }
  self.descriptor = Some(plaintext)
  true
}

///|
// Reassemble only one bounded leaf. The original read window still controls
// each physical read. No unauthenticated byte reaches the digest.
fn LookupRawCustody::read_digest(
  self : Self,
  reader : @filesystem.Reader,
  window : Int32,
  hash : @sha.Hasher,
) -> Result[Int64, NativePublicationStoreIssue] {
  guard self.protection is Some(loan) &&
    self.descriptor is Some(descriptor) &&
    @publication.lookup_raw_response_evidence_aad(self.original)
    is Some((_, content_aad)) else {
    return Err(StateCollision)
  }
  let mut received = 0
  let mut header = self.extent.metadata
  while received < self.extent.content {
    let length = Int32::min(
      self.extent.content - received,
      @publication.EvidenceLeaf.limit(),
    )
    let encrypted = FixedArray::make(length + 28, (0 : Byte))
    encrypted.blit_from_bytes(0, descriptor, header, 12)
    encrypted.blit_from_bytes(12 + length, descriptor, header + 12, 16)
    let mut copied = 0
    while copied < length {
      let chunk = match
        filesystem(reader.next(Int32::min(window, length - copied))) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      guard !chunk.eof &&
        chunk.bytes.length() > 0 &&
        chunk.bytes.length() <= length - copied else {
        return Err(DigestMismatch)
      }
      encrypted.blit_from_bytes(
        12 + copied,
        chunk.bytes,
        0,
        chunk.bytes.length(),
      )
      copied += chunk.bytes.length()
    }
    let plaintext = match
      loan.crypto.original_private_evidence_cipher(
        loan.key,
        content_aad,
        encrypted.unsafe_reinterpret_as_bytes(),
        length,
        false,
      ) {
      Ok(value) if value.length() == length => value
      _ => return Err(DigestMismatch)
    }
    @sha.update(hash, plaintext) catch {
      _ => return Err(DigestMismatch)
    }
    header += 28
    received += length
  }
  match filesystem(reader.next(window)) {
    Ok({ eof: true, bytes, }) if bytes.length() == 0 => Ok(received.to_int64())
    Ok(_) => Err(DigestMismatch)
    Err(issue) => Err(issue)
  }
}
