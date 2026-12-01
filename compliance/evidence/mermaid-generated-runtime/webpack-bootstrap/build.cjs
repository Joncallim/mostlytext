'use strict';
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const versions = {'2': require('webpack-2'), '5': require('webpack-5'), '5e': require('webpack-5-early')};
const rows = [
  {id:'layout-base-1.0.2',v:'2',library:'layoutBase'},
  {id:'layout-base-2.0.1',v:'2',library:'layoutBase'},
  {id:'cose-base-1.0.3',v:'2',library:'coseBase',external:['layout-base','layoutBase']},
  {id:'cytoscape-cose-bilkent-4.1.0',v:'2',library:'cytoscapeCoseBilkent',external:['cose-base','coseBase']},
  {id:'cose-base-2.2.0',v:'5',library:'coseBase',external:['layout-base','layoutBase']},
  {id:'cytoscape-fcose-2.2.0',v:'5',library:'cytoscapeFcose',external:['cose-base','coseBase']},
];
async function build(row) {
  const flavour = row.v === '5' && process.argv.includes('--early') ? '5e' : row.v;
  const root = path.join(__dirname,'fixtures' + (process.argv.includes('--early') ? '-early' : ''),row.id);
  fs.mkdirSync(root,{recursive:true});
  fs.writeFileSync(path.join(root,'entry.js'),
    (row.v==='5' ? '"use strict";\n' : '') + (row.external ? 'const dependency = require(' + JSON.stringify(row.external[0]) + ');\n' : '') +
    'const helper = require("./circular.js");\n' +
    'module.exports = function diagramFixture() { return [helper' + (row.external ? ', dependency' : '') + ']; };\n');
  fs.writeFileSync(path.join(root,'circular.js'),
    (row.v==='5' ? '"use strict";\n' : '') + 'module.exports = function circularReference() { return require("./entry.js"); };\n');
  const output={path:root,filename:'bundle.js',library:row.library,libraryTarget:'umd'};
  const config={context:root, entry:'./entry.js', output};
  if (row.v==='5') {
    config.mode='production';
    config.optimization={minimize:false};
    output.globalObject='this';
  }
  if (row.external) {
    const [name, browser] = row.external;
    config.externals={ [name]: { commonjs2:name, commonjs:name, amd:name, root:browser }};
  }
  await new Promise((resolve,reject) => {
    const compiler = versions[flavour](config);
    compiler.run((error,stats) => {
      if (error) return reject(error);
      if (stats.hasErrors()) return reject(new Error(stats.toString({errors:true})));
      if (compiler.close) compiler.close(e => e ? reject(e) : resolve());
      else resolve();
    });
  });
  assert(fs.statSync(path.join(root,'bundle.js')).size > 0);
  console.log(row.id, 'Webpack', row.v);
}
(async () => { for (const row of rows) await build(row); })()
  .catch(error => { console.error(error); process.exitCode = 1; });
