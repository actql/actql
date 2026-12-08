import assert from 'node:assert/strict';
import {parse} from 'acorn';

type Node = {type?: string; start: number; end: number; id?: {name?: string};
  init?: {start: number; end: number; callee?: {name?: string}; arguments?: readonly {value?: unknown}[]}};

export function configuredPreparationOwner<Owner = (prepared: unknown) => boolean>(source: string, ports: object): Owner {
  const nodes: Node[] = [];
  function walk(node: unknown) {
    if (node === null || typeof node !== 'object') return;
    nodes.push(node as Node);
    for (const value of Object.values(node)) {
      if (Array.isArray(value)) value.forEach(walk);
      else walk(value);
    }
  }
  walk(parse(source, {ecmaVersion: 'latest', sourceType: 'module'}));
  const install = nodes.find(node => node.type === 'FunctionDeclaration' && node.id?.name === 'installPreparationOwner');
  const configured = nodes.filter(node => node.type === 'VariableDeclarator' && node.id?.name === 'localPreparationCustody' &&
    node.init?.callee?.name === 'installPreparationOwner' && node.init.arguments?.[1]?.value === 'configured');
  assert.equal(configured.length, 1);
  const init = configured[0].init;
  assert(install && init);
  const environment = {installLocalPreparationRegistry: (select: unknown) => select,
    releaseRequestDomainAliases() {}, releaseRequestModelAliases() {}, ...ports};
  return Function(...Object.keys(environment), 'let clientProgramPreparationReferences;\n'+
    source.slice(install.start, install.end) + '\nreturn ' + source.slice(init.start, init.end) + ';')(
    ...Object.values(environment));
}
