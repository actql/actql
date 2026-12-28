// A provider-neutral HTTPS fixture for tests that drive the real credential
// resource boundary: a TLS server under its own test CA, a route table, a
// request log that never records credential values, and the faults a
// provider must classify (a reply that never arrives, a rate-limit reply).
// It replaces no owner. Authorization, grants, the credential journal and
// the Effect Ledger stay the product's; the fixture only answers HTTPS.
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {mkdtemp, readFile, rm, writeFile} from 'node:fs/promises';
import type {IncomingHttpHeaders, ServerResponse} from 'node:http';
import {createServer} from 'node:https';
import type {AddressInfo} from 'node:net';
import {tmpdir} from 'node:os';
import {join} from 'node:path';
import type {TestContext} from 'node:test';

export type Exchange = Readonly<{
  method: string | undefined;
  path: string | undefined;
  pathname: string;
  query: Readonly<Record<string, string>>;
  headers: Readonly<IncomingHttpHeaders>;
  authorized: boolean;
  credentialHeaderNames: readonly string[];
  body: string;
}>;
type Match = {method?: string; pathname?: string | RegExp; bodyIncludes?: string};
type Reply = {status?: number; headers?: Record<string, string>; body?: unknown;
  rawBody?: Uint8Array; disconnectAfterBytes?: number};
type Route = Match & {handle: (exchange: Exchange) => Reply | PromiseLike<Reply>};
type Fault = Match & {kind: 'lose-reply' | 'reply' | 'apply-then-lose-reply'; times?: number; reply?: Reply};
type Credential = {name: string} & ({value: string} | {verify(value: string): boolean});

function openssl(root: string, ...arguments_: string[]) {
  execFileSync('openssl', arguments_, {cwd: root, stdio: 'ignore'});
}

// A one-day CA and resource certificate for the fixture's local TLS socket.
export async function fixtureCertificates(root: string, additionalDnsName?: string) {
  assert(additionalDnsName === undefined || /^[a-z0-9]+(?:[.-][a-z0-9]+)*$/u.test(additionalDnsName));
  openssl(root, 'genrsa', '-out', 'ca.key', '2048');
  openssl(root, 'req', '-x509', '-new', '-key', 'ca.key', '-out', 'ca.crt',
    '-subj', '/CN=ActQL Exchange Fixture CA', '-days', '1',
    '-addext', 'keyUsage=critical,keyCertSign,cRLSign');
  openssl(root, 'genrsa', '-out', 'resource.key', '2048');
  openssl(root, 'req', '-new', '-key', 'resource.key', '-out', 'resource.csr',
    '-subj', '/CN=localhost');
  await writeFile(join(root, 'resource.ext'),
    'subjectAltName=DNS:localhost,IP:127.0.0.1' +
    (additionalDnsName === undefined ? '' : `,DNS:${additionalDnsName}`) + '\n');
  openssl(root, 'x509', '-req', '-in', 'resource.csr', '-CA', 'ca.crt',
    '-CAkey', 'ca.key', '-CAcreateserial', '-out', 'resource.crt',
    '-days', '1', '-extfile', 'resource.ext');
  const [ca, cert, key] = await Promise.all(['ca.crt', 'resource.crt',
    'resource.key'].map(name => readFile(join(root, name))));
  return Object.freeze({ca, cert, key, caPath: join(root, 'ca.crt')});
}

const credentialHeaders = new Set(['authorization', 'proxy-authorization',
  'cookie', 'x-cybozu-api-token', 'x-cybozu-authorization']);

function matches({method, pathname, bodyIncludes}: Match, exchange: Exchange) {
  return (method === undefined || method === exchange.method) &&
    (pathname === undefined || (pathname instanceof RegExp
      ? pathname.test(exchange.pathname) : pathname === exchange.pathname)) &&
    (bodyIncludes === undefined || exchange.body.includes(bodyIncludes));
}

function send(response: ServerResponse, {status = 200, headers = {}, body = '', rawBody,
  disconnectAfterBytes}: Reply = {}) {
  const bytes = rawBody ?? Buffer.from(typeof body === 'string' ? body
    : JSON.stringify(body), 'utf8');
  response.writeHead(status, {'content-type': 'application/json', ...headers,
    'content-length': bytes.byteLength});
  if (disconnectAfterBytes === undefined) {
    response.end(bytes);
  } else {
    assert(Number.isInteger(disconnectAfterBytes) && disconnectAfterBytes > 0 && disconnectAfterBytes < bytes.byteLength);
    response.write(bytes.subarray(0, disconnectAfterBytes), () => response.destroy());
  }
}

// Open the fixture for one test. `routes` are `{method?, pathname?, handle}`
// tried in order; `handle(exchange)` returns `{status?, headers?, body?}`
// or a Promise of that reply (an object body is sent as JSON). `faults` are consumed `times` (default
// once) before the routes: `{kind: 'lose-reply'}` destroys the connection
// after reading the request, `{kind: 'apply-then-lose-reply'}` lets the
// route apply the request and then destroys the connection instead of
// answering, `{kind: 'reply', reply}` answers with a fixed reply such as a
// 429 or 403 rate limit. A fault or route may also require `bodyIncludes`. `seen()` returns every request the
// server observed, with credential headers reduced to `authorized`.
// An expected credential enforces its exact header and value before faults or routes run.
export async function openHttpsExchangeFixture(t: Pick<TestContext, 'after'> | undefined, {routes = [],
  faults = [], additionalDnsName, credential}: {routes?: readonly Route[]; faults?: readonly Fault[];
    additionalDnsName?: string; credential?: Credential} = {}) {
  assert(credential === undefined || credentialHeaders.has(credential.name));
  const preserveScratch = process.env.ACTQL_TEST_PRESERVE_SCRATCH === '1';
  const root = await mkdtemp(join(tmpdir(), 'actql-https-exchange-'));
  const {ca, cert, key, caPath} = await fixtureCertificates(root, additionalDnsName);
  const seen: Exchange[] = [];
  const pending = faults.map(fault => ({...fault, times: fault.times ?? 1}));
  const server = createServer({cert, key}, (request, response) => {
    const chunks: Buffer[] = [];
    request.on('data', chunk => chunks.push(chunk));
    request.once('end', () => {
      const url = new URL(request.url!, 'https://fixture.invalid');
      const headers: IncomingHttpHeaders = {};
      const credentialHeaderNames: string[] = [];
      for (const [name, value] of Object.entries(request.headers)) {
        if (!credentialHeaders.has(name)) headers[name] = value;
        else if (typeof value === 'string') credentialHeaderNames.push(name);
      }
      const supplied = credential === undefined ? undefined : request.headers[credential.name];
      const authorized = credential === undefined
        ? ['authorization', 'x-cybozu-api-token', 'x-cybozu-authorization'].some(name =>
          credentialHeaderNames.includes(name))
        : typeof supplied === 'string' && ('value' in credential
          ? supplied === credential.value : credential.verify(supplied));
      const exchange = Object.freeze({
        method: request.method, path: request.url, pathname: url.pathname,
        query: Object.freeze(Object.fromEntries(url.searchParams)),
        headers: Object.freeze(headers),
        authorized,
        credentialHeaderNames: Object.freeze(credentialHeaderNames.sort()),
        body: Buffer.concat(chunks).toString('utf8'),
      });
      seen.push(exchange);
      if (credential !== undefined && !exchange.authorized) {
        send(response, {status: 401});
        return;
      }
      const fault = pending.find(entry => entry.times > 0 &&
        matches(entry, exchange));
      if (fault !== undefined) {
        fault.times--;
        if (fault.kind === 'lose-reply') {
          request.socket.destroy();
          return;
        }
        if (fault.kind === 'reply') {
          send(response, fault.reply);
          return;
        }
        if (fault.kind === 'apply-then-lose-reply') {
          const applied = routes.find(entry => matches(entry, exchange));
          Promise.resolve().then(() => applied?.handle(exchange)).then(
            () => request.socket.destroy(), () => request.socket.destroy());
          return;
        }
        throw new TypeError('InvalidHttpsExchangeFault');
      }
      const route = routes.find(entry => matches(entry, exchange));
      Promise.resolve().then(() => route === undefined
        ? {status: 404, body: ''} : route.handle(exchange)).then(
        reply => { if (!response.destroyed) send(response, reply); },
        () => request.socket.destroy());
    });
  });
  await new Promise<void>((resolve, reject) => {
    server.once('error', reject);
    server.listen(0, '127.0.0.1', resolve);
  });
  const origin = `https://127.0.0.1:${(server.address() as AddressInfo).port}`;
  const close = async () => {
    await new Promise<void>(resolve => server.close(resolve as (error?: Error) => void));
    if (!preserveScratch) await rm(root, {recursive: true, force: true});
  };
  t?.after(close);
  return Object.freeze({origin, ca, caPath, close,
    seen: () => Object.freeze([...seen]),
    remainingFaults: () => pending.reduce((sum, fault) => sum + fault.times, 0),
  });
}

// An RFC 8288 `Link` header value from `{rel: target}` relations.
export function linkHeader(relations: Readonly<Record<string, string>>) {
  return Object.entries(relations)
    .map(([rel, target]) => `<${target}>; rel="${rel}"`).join(', ');
}

// A paged listing route in the common REST shape: `size`/`page` query
// parameters (defaults `per_page`/`page`), a bounded page size, and `Link`
// relations `next`, `prev`, `first`, `last`; the last page carries no `next`.
export function pagedListing({items, origin, pathname, defaultSize = 30,
  maxSize = 100, sizeParameter = 'per_page', pageParameter = 'page',
  query = {}}: {items: readonly unknown[]; origin: string; pathname: string; defaultSize?: number;
    maxSize?: number; sizeParameter?: string; pageParameter?: string; query?: Record<string, string>}) {
  const matchesFixed = (exchange: Exchange) => Object.entries(query).every(([name,
    value]) => exchange.query[name] === value);
  return Object.freeze({method: 'GET', pathname, handle(exchange: Exchange): Reply {
    if (!matchesFixed(exchange)) return {status: 404, body: ''};
    const size = Math.min(maxSize,
      Number(exchange.query[sizeParameter] ?? defaultSize));
    const page = Number(exchange.query[pageParameter] ?? 1);
    if (!Number.isInteger(size) || size < 1 || !Number.isInteger(page) ||
        page < 1) {
      return {status: 422, body: {message: 'Validation Failed'}};
    }
    const last = Math.max(1, Math.ceil(items.length / size));
    const target = (number: number) => {
      const parameters = new URLSearchParams({...query,
        [sizeParameter]: String(size), [pageParameter]: String(number)});
      return `${origin}${pathname}?${parameters}`;
    };
    const relations: Record<string, string> = {};
    if (page < last) {
      relations.next = target(page + 1);
      relations.last = target(last);
    }
    if (page > 1) {
      relations.prev = target(page - 1);
      relations.first = target(1);
    }
    return {status: 200,
      headers: Object.keys(relations).length === 0 ? {}
        : {link: linkHeader(relations)},
      body: items.slice((page - 1) * size, page * size)};
  }});
}
