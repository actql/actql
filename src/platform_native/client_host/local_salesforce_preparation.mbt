///|
pub(all) enum NativeLocalSalesforcePreparationIssue {
  InvalidSelection
  ForeignInstallation
  AuthorizationDenied
  Adoption(NativeLocalAdoptionIssue)
  Original(NativeClientPreparationFenceIssue)
  Target(NativeClientLocalPreparationTargetIssue)
  Credential(@credential.RemoteCredentialIssue)
  Issuer(NativeLocalCredentialIssuerIssue)
  Journal(NativeClientRunJournalIssue)
}
