///|
/// Original canonical bytes for the Native Bundle acceptance fixtures.
pub(all) struct CoordinatorBundleFixture {
  cid : String
  body : String
  preimage : Bytes
}

///|
#export_name("coordinatorBundleFixturePrepare")
pub fn coordinator_bundle_fixture_prepare(
  issuer_authority : String,
  bundle_name : String,
  revision : String,
  target_triple : String,
  components : FixedArray[@bundle.RemoteBundleComponent],
  connector_registration : String,
  connector_revision : String,
  strategy_revision : String,
) -> Result[CoordinatorBundleFixture, @bundle.RemoteBundleIssue] {
  @bundle.prepare_bundle_manifest_components_view(
    issuer_authority,
    bundle_name,
    revision,
    target_triple,
    components.exact_view(),
    connector_registration,
    connector_revision,
    strategy_revision,
  ).bind(manifest => {
    @bundle.bundle_manifest_json(manifest).bind(body => {
      @bundle.bundle_signature_preimage(manifest).map(preimage => {
        cid: @bundle.bundle_manifest_identity(manifest),
        body,
        preimage,
      })
    })
  })
}
