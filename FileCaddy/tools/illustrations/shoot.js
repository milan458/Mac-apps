const { chromium } = require('playwright');
const fs = require('fs');
(async () => {
  const ids = JSON.parse(fs.readFileSync(process.argv[3]));
  const b = await chromium.launch();
  const p = await b.newPage({ viewport: { width: 300, height: 200 }, deviceScaleFactor: 2 });
  await p.goto('file://' + process.argv[2]);
  fs.mkdirSync(process.argv[4], { recursive: true });
  for (const id of ids) { await p.locator('#' + id).screenshot({ path: process.argv[4] + '/' + id + '.png' }); }
  await b.close();
})();
