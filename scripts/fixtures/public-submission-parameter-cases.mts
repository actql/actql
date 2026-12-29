import assert from 'node:assert/strict';
import type {Client, getSubmissionOutcome} from '@actql/sdk';

const cases = [
  {nonce: 'missing-parameter', parameters: {}, code: 'ClientProgramNeedsInputs', classification: 'requirements'},
  {nonce: 'null-parameter', parameters: {n: null}, code: 'ClientParametersInvalid', classification: 'invalid_input'},
  {nonce: 'wrong-parameter-type', parameters: {n: 'wrong'}, code: 'ClientParametersInvalid', classification: 'invalid_input'},
  {nonce: 'empty-parameter-declarations', declarations: {}, parameters: {n: 1}, code: 'ClientParametersInvalid', classification: 'invalid_input'},
] as const;

export async function exercisePublicSubmissionParameters(client: Pick<Client, 'newSubmission' | 'startSource' | 'lookupSubmission'>,
  submissionOutcome: typeof getSubmissionOutcome, only?: (typeof cases)[number]['nonce']) {
  const source = 'SELECT @n AS answer';
  const parameterDeclarations = {n: {type: 'number', nullable: false}};
  for (const item of cases) {
    const {nonce, parameters, code, classification} = item;
    if (only !== undefined && nonce !== only) continue;
    const submissionRef = client.newSubmission({nonce});
    const declarations = 'declarations' in item ? item.declarations : parameterDeclarations;
    let refusal: ReturnType<typeof getSubmissionOutcome>;
    await assert.rejects(client.startSource(source,
      {format: 'sql', parameterDeclarations: declarations, parameters, submissionRef}),
      (error: {code?: string}) => {
        assert.equal(error.code, 'SubmissionNotAccepted', nonce);
        refusal = submissionOutcome(error);
        assert.equal(refusal?.kind, 'not_accepted', nonce);
        assert.deepEqual(refusal.submissionRef, submissionRef, nonce);
        assert.deepEqual(refusal.problem, {code, classification}, nonce);
        return true;
      }, nonce);
    assert.deepEqual(await client.lookupSubmission(submissionRef), refusal, nonce);
  }
}
