"""Independent wire fixtures shared by both facades. No execution simulation."""
from copy import deepcopy

AUTHORITY = 'sha256:' + 'a' * 64
RUN_REF = {'namespaceId': 'python-fixture', 'authorityScopeCid': AUTHORITY, 'runDefinitionCid': 'sha256:' + 'd' * 64}
EPOCH = {'version': 'actql-submission-epoch/0.1', 'authorityScopeCid': AUTHORITY,
         'epochNonce': 'b' * 64, 'notBefore': 1800000000000, 'expiresAt': 1800000001000, 'authenticator': 'c' * 64}
PROFILE = {'version': 'actql-client-host/0.1', 'mode': 'remote', 'owner': 'remote', 'durability': 'durable',
           'scopeRef': 'python-fixture', 'submissionEpoch': EPOCH, 'capabilities': [], 'limits': {
               'maxReadWireBytes': 4096, 'maxRowWireBytes': 1024, 'maxRowRetainedValueBytes': 2048,
               'maxRetainedValueBytes': 4096, 'maxRows': 100, 'maxBatchRows': 10, 'maxBatchRetainedValueBytes': 2048}}
ADMISSION = {'ref': RUN_REF, 'durability': 'durable', 'revision': 0}
REVISION = 'rev:' + '1' * 64
SELECTED = {'mode': 'remote', 'owner': 'remote', 'durability': 'durable', 'consentRefs': [], 'runners': []}


def check_report(*, kind='text', byte_length=10, pointer='', start=0, end=4):
    location = ({'kind': 'text', 'document_id': 'source', 'revision': REVISION, 'precision': 'exact', 'start_byte': start, 'end_byte': end}
                if kind == 'text' else {'kind': 'structured', 'document_id': 'program', 'revision': REVISION, 'pointer': pointer})
    return {'version': 'actql-check-outcome/0.1',
            'reason_schema_cid': 'sha256:b76465d38c3fdd2a24ad3c42a5ad04e9aa5fcad23dd2d834019c3d04d7d060f4',
            'outcome_schema_cid': 'sha256:cc69bc07407ad96d74916e2c51f74ddddda24e60a267bccd2f13fcc3d56eb463',
            'outcome': 'completed', 'report': {'context_ref': 'ctx:independent-python', 'scope': {'kind': 'bound_input'},
                'verdict': 'invalid', 'runnable': {'verdict': 'no', 'reasons': [{'code': 'query_lexical_invalid' if kind == 'text' else 'program_structure_invalid'}]}, 'inputs': [{'document_id': location['document_id'], 'revision': REVISION,
                    'kind': location['kind'], 'byte_length': byte_length}],
                'reasons': [{'code': 'query_lexical_invalid' if kind == 'text' else 'program_structure_invalid',
                             'facts': {'issue': 'unexpected_token' if kind == 'text' else 'wrong_type'}, 'location': location}],
                'requirements': [], 'coverage': {'limits': [], 'unresolved': []}}}


def reference(nonce='original'):
    return {'epoch': deepcopy(EPOCH), 'nonce': nonce}


def ready(request):
    return {'kind': 'recorded', 'attemptRef': request['attemptRef'], 'outcome': {
        'kind': 'ready', 'submissionRef': request['submissionRef'], 'intentCid': request['intentCid'], 'admission': deepcopy(ADMISSION)}}
