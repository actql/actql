import {maxHeaderSize} from 'node:http';
import {credentialHttpBearerPrefix} from '@actql/client-wire';

// Node's physical header bound and the response reader's quantum are sizing
// inputs for the existing transport, independent of credential authorization.
export const httpsCredentialResponseHeaderByteLimit = maxHeaderSize;
export const httpsCredentialResponseReadQuantum = 16_384;
export const httpsCredentialAuthorizationPrefix = credentialHttpBearerPrefix();
