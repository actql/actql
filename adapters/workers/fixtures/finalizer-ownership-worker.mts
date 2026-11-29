import {finalizerCase} from '../../host-node/finalizer-fixture.mjs';

export default {
  async fetch(request: Request) {
    const {kind, scoped} = await request.json() as {kind: string; scoped: boolean};
    return Response.json(await finalizerCase(kind, scoped));
  },
};
