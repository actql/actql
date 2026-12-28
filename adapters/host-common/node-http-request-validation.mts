import {maxHeaderSize} from 'node:http';

// Node's physical header bound is a sizing input for the transport.
export const httpsCredentialResponseHeaderByteLimit = maxHeaderSize;
