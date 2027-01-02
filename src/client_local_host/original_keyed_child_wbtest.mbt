///|
// Fixed authored wire inputs; independent Node SHA-256 preimages are retained
// in reviews/2026-10-13-c-keyed-capture-independent-inputs.json. Neither this
// helper nor parsing the envelope establishes actual Store/Source authority.
fn original_keyed_child_resource(index : Int32) -> String {
  if index == 0 {
    "{\"$actql_ref\":\"resource\",\"authority_scope_cid\":\"sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\",\"boundary_cid\":\"sha256:cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc\",\"identity_cid\":\"sha256:dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd\",\"provider_identity_cid\":\"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\",\"provider_namespace\":\"content-fixture\",\"resource_kind\":\"file\",\"version\":\"actql-resource-ref/0.1\"}"
  } else {
    "{\"$actql_ref\":\"resource\",\"authority_scope_cid\":\"sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\",\"boundary_cid\":\"sha256:cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc\",\"identity_cid\":\"sha256:eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee\",\"provider_identity_cid\":\"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\",\"provider_namespace\":\"content-fixture\",\"resource_kind\":\"file\",\"version\":\"actql-resource-ref/0.1\"}"
  }
}

///|
fn original_keyed_child_content(index : Int32) -> String {
  if index == 0 {
    "{\"$actql_ref\":\"content\",\"content_ref_cid\":\"sha256:47d3281cea0ae2c62b082a6617b2ed53145c822037a37d7179a2f447351c96d9\",\"media_type\":\"application/pdf\",\"metadata\":{\"availability_evidence_cid\":\"sha256:3333333333333333333333333333333333333333333333333333333333333333\",\"capture_authority\":\"read_content\",\"content_cid\":\"sha256:f79c623f18207b93d5e90ec7942ee5eff11e1aa6055df67e496e1d98a60ca8a2\",\"content_store_id\":\"fixture\",\"data_classification\":\"internal\",\"effective_data_policy_cid\":\"sha256:4444444444444444444444444444444444444444444444444444444444444444\",\"issuer_evidence\":{\"capture_authority_cid\":\"sha256:6666666666666666666666666666666666666666666666666666666666666666\",\"content_cid\":\"sha256:f79c623f18207b93d5e90ec7942ee5eff11e1aa6055df67e496e1d98a60ca8a2\",\"content_store_cid\":\"sha256:1111111111111111111111111111111111111111111111111111111111111111\",\"effective_data_policy_cid\":\"sha256:4444444444444444444444444444444444444444444444444444444444444444\",\"evidence_cid\":\"sha256:232594f96193e5251333ddd17a9dc1810a9915a31848dae367fa2b37cbe53a08\",\"issuer_contract_cid\":\"sha256:5555555555555555555555555555555555555555555555555555555555555555\",\"issuer_kind\":\"connector_capture\",\"version\":\"actql-content-issuer-evidence/0.1\",\"workspace_scope_cid\":\"sha256:2222222222222222222222222222222222222222222222222222222222222222\"},\"media_type\":\"application/pdf\",\"retention_class\":\"fixture\",\"size_bytes\":8,\"storage_scope\":\"workspace\",\"truncated\":false},\"version\":\"actql-content-ref/0.1\"}"
  } else {
    "{\"$actql_ref\":\"content\",\"content_ref_cid\":\"sha256:ca5a7a880d1a0ddfebe2a28e7d0cc10ca86872988d273ff396cfdcd6e692e974\",\"media_type\":\"application/pdf\",\"metadata\":{\"availability_evidence_cid\":\"sha256:3333333333333333333333333333333333333333333333333333333333333333\",\"capture_authority\":\"read_content\",\"content_cid\":\"sha256:4c389a11737b6fb04eb746c0c0356c0ef6193cd1f9dc1e6770fc657be643b48a\",\"content_store_id\":\"fixture\",\"data_classification\":\"internal\",\"effective_data_policy_cid\":\"sha256:4444444444444444444444444444444444444444444444444444444444444444\",\"issuer_evidence\":{\"capture_authority_cid\":\"sha256:6666666666666666666666666666666666666666666666666666666666666666\",\"content_cid\":\"sha256:4c389a11737b6fb04eb746c0c0356c0ef6193cd1f9dc1e6770fc657be643b48a\",\"content_store_cid\":\"sha256:1111111111111111111111111111111111111111111111111111111111111111\",\"effective_data_policy_cid\":\"sha256:4444444444444444444444444444444444444444444444444444444444444444\",\"evidence_cid\":\"sha256:b95ecd238ba2a1b66bdcb0357691205b4f562be3e32a933c2f1e3f6e8605d2f6\",\"issuer_contract_cid\":\"sha256:5555555555555555555555555555555555555555555555555555555555555555\",\"issuer_kind\":\"connector_capture\",\"version\":\"actql-content-issuer-evidence/0.1\",\"workspace_scope_cid\":\"sha256:2222222222222222222222222222222222222222222222222222222222222222\"},\"media_type\":\"application/pdf\",\"retention_class\":\"fixture\",\"size_bytes\":8,\"storage_scope\":\"workspace\",\"truncated\":false},\"version\":\"actql-content-ref/0.1\"}"
  }
}

///|
fn original_keyed_child_expected_row(index : Int32) -> String {
  if index == 0 {
    "{\"content\":{\"$actql_ref\":\"content\",\"content_ref_cid\":\"sha256:47d3281cea0ae2c62b082a6617b2ed53145c822037a37d7179a2f447351c96d9\",\"media_type\":\"application/pdf\",\"metadata\":{\"availability_evidence_cid\":\"sha256:3333333333333333333333333333333333333333333333333333333333333333\",\"capture_authority\":\"read_content\",\"content_cid\":\"sha256:f79c623f18207b93d5e90ec7942ee5eff11e1aa6055df67e496e1d98a60ca8a2\",\"content_store_id\":\"fixture\",\"data_classification\":\"internal\",\"effective_data_policy_cid\":\"sha256:4444444444444444444444444444444444444444444444444444444444444444\",\"issuer_evidence\":{\"capture_authority_cid\":\"sha256:6666666666666666666666666666666666666666666666666666666666666666\",\"content_cid\":\"sha256:f79c623f18207b93d5e90ec7942ee5eff11e1aa6055df67e496e1d98a60ca8a2\",\"content_store_cid\":\"sha256:1111111111111111111111111111111111111111111111111111111111111111\",\"effective_data_policy_cid\":\"sha256:4444444444444444444444444444444444444444444444444444444444444444\",\"evidence_cid\":\"sha256:232594f96193e5251333ddd17a9dc1810a9915a31848dae367fa2b37cbe53a08\",\"issuer_contract_cid\":\"sha256:5555555555555555555555555555555555555555555555555555555555555555\",\"issuer_kind\":\"connector_capture\",\"version\":\"actql-content-issuer-evidence/0.1\",\"workspace_scope_cid\":\"sha256:2222222222222222222222222222222222222222222222222222222222222222\"},\"media_type\":\"application/pdf\",\"retention_class\":\"fixture\",\"size_bytes\":8,\"storage_scope\":\"workspace\",\"truncated\":false},\"version\":\"actql-content-ref/0.1\"},\"resource\":{\"$actql_ref\":\"resource\",\"authority_scope_cid\":\"sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\",\"boundary_cid\":\"sha256:cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc\",\"identity_cid\":\"sha256:dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd\",\"provider_identity_cid\":\"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\",\"provider_namespace\":\"content-fixture\",\"resource_kind\":\"file\",\"version\":\"actql-resource-ref/0.1\"},\"version\":\"v1\"}"
  } else {
    "{\"content\":{\"$actql_ref\":\"content\",\"content_ref_cid\":\"sha256:ca5a7a880d1a0ddfebe2a28e7d0cc10ca86872988d273ff396cfdcd6e692e974\",\"media_type\":\"application/pdf\",\"metadata\":{\"availability_evidence_cid\":\"sha256:3333333333333333333333333333333333333333333333333333333333333333\",\"capture_authority\":\"read_content\",\"content_cid\":\"sha256:4c389a11737b6fb04eb746c0c0356c0ef6193cd1f9dc1e6770fc657be643b48a\",\"content_store_id\":\"fixture\",\"data_classification\":\"internal\",\"effective_data_policy_cid\":\"sha256:4444444444444444444444444444444444444444444444444444444444444444\",\"issuer_evidence\":{\"capture_authority_cid\":\"sha256:6666666666666666666666666666666666666666666666666666666666666666\",\"content_cid\":\"sha256:4c389a11737b6fb04eb746c0c0356c0ef6193cd1f9dc1e6770fc657be643b48a\",\"content_store_cid\":\"sha256:1111111111111111111111111111111111111111111111111111111111111111\",\"effective_data_policy_cid\":\"sha256:4444444444444444444444444444444444444444444444444444444444444444\",\"evidence_cid\":\"sha256:b95ecd238ba2a1b66bdcb0357691205b4f562be3e32a933c2f1e3f6e8605d2f6\",\"issuer_contract_cid\":\"sha256:5555555555555555555555555555555555555555555555555555555555555555\",\"issuer_kind\":\"connector_capture\",\"version\":\"actql-content-issuer-evidence/0.1\",\"workspace_scope_cid\":\"sha256:2222222222222222222222222222222222222222222222222222222222222222\"},\"media_type\":\"application/pdf\",\"retention_class\":\"fixture\",\"size_bytes\":8,\"storage_scope\":\"workspace\",\"truncated\":false},\"version\":\"actql-content-ref/0.1\"},\"resource\":{\"$actql_ref\":\"resource\",\"authority_scope_cid\":\"sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\",\"boundary_cid\":\"sha256:cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc\",\"identity_cid\":\"sha256:eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee\",\"provider_identity_cid\":\"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\",\"provider_namespace\":\"content-fixture\",\"resource_kind\":\"file\",\"version\":\"actql-resource-ref/0.1\"},\"version\":\"v2\"}"
  }
}

///|
fn original_keyed_child_limits() -> @row_source_host.RowKeyedLimits {
  {
    page: { max_bytes: 4096, max_nodes: 2000, max_depth: 32, max_rows: 2, },
    retention: {
      max_nodes: 2000,
      max_depth: 32,
      max_text_bytes: 32768,
      max_work: 100000,
    },
    request: {
      max_work: 100000,
      max_pairs: 4,
      values: { max_nodes: 2000, max_depth: 32, max_text_bytes: 32768, },
    },
    wire: {
      max_bytes: 8192,
      max_nodes: 2000,
      max_columns: 10,
      max_order_work: 100000,
      max_depth: 32,
    },
  }
}
