///|
pub(all) enum NativeLocalSalesforcePreparationIssue {
  InvalidSelection
  ForeignInstallation
  AuthorizationDenied
  Adoption(NativeLocalAdoptionIssue)
  Original(NativeClientPreparationFenceIssue)
  Credential(@credential.RemoteCredentialIssue)
  Issuer(NativeLocalCredentialIssuerIssue)
  Journal(NativeClientRunJournalIssue)
}
