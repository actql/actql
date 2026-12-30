import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {mkdirSync, readFileSync, writeFileSync} from 'node:fs';
import {createRequire} from 'node:module';
import {dirname, join, resolve} from 'node:path';

const [candidateRoot, compilerRoot, output] = process.argv.slice(2).map(arg => resolve(arg));
const require = createRequire(join(compilerRoot, 'package.json'));
const ts = require('typescript');
assert.equal(ts.version, '5.9.3');
const paths = ['scripts/fixtures/committed-effect-approval.fixture.mts',
  'scripts/fixtures/packed-cli-model-approval.mts', 'scripts/test-packed-salesforce-source.mts'];
const options = {target: ts.ScriptTarget.ES2022, module: ts.ModuleKind.NodeNext, verbatimModuleSyntax: true};
for (const path of paths) {
  const source = readFileSync(join(candidateRoot, path), 'utf8');
  const result = ts.transpileModule(source, {fileName: path, compilerOptions: options, reportDiagnostics: true});
  assert.deepEqual(result.diagnostics, []);
  const destination = join(output, path.replace(/\.mts$/u, '.mjs'));
  mkdirSync(dirname(destination), {recursive: true});
  writeFileSync(destination, result.outputText, {flag: 'wx'});
  execFileSync(process.execPath, ['--check', destination], {stdio: 'inherit'});
  if (path === 'scripts/test-packed-salesforce-source.mts') {
    const ast = ts.createSourceFile(path, source, ts.ScriptTarget.ES2022, true);
    let child;
    const visit = node => {
      if (ts.isCallExpression(node) && node.expression.getText(ast) === 'writeFile' &&
        node.arguments[0]?.getText(ast) === "join(root, 'effect-run.mjs')") child = node.arguments[1];
      ts.forEachChild(node, visit);
    };
    visit(ast);
    assert(ts.isTemplateExpression(child));
    const fixture = child.head.text + child.templateSpans.map(span => {
      assert.match(span.expression.getText(ast), /^JSON\.stringify\(/u);
      return '"fixture-syntax-check"' + span.literal.text;
    }).join('');
    const childCheck = join(output, 'effect-run-syntax.mjs');
    writeFileSync(childCheck, fixture, {flag: 'wx'});
    execFileSync(process.execPath, ['--check', childCheck], {stdio: 'inherit'});
  }
}
