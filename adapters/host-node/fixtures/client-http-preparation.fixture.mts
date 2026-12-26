import {createClientHttpHandler} from '../client-http.mjs';

type Installation = Parameters<typeof createClientHttpHandler>[0];
type Operation = Parameters<Installation['beforeBody']>[0];
type Body = Awaited<ReturnType<Installation['beforeBody']>>;

export function createFixtureClientHttpHandler({prepareRequest, ...options}: Omit<Installation, 'beforeBody'> & {
  prepareRequest(operation: Operation, request: Parameters<Body['prepareRequest']>[0]):
    ReturnType<Body['prepareRequest']>;
}) {
  return createClientHttpHandler({...options,
    beforeBody(operation) {
      return {
        beforeRead() {},
        beforeJson() {},
        prepareRequest(request) {return prepareRequest(operation, request);},
        finish() {},
      };
    },
  });
}
