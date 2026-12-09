import http from 'http';
import fs from 'fs';
import path from 'path';
import { chromium } from 'playwright';

const dir = process.cwd();
const types = {'.html':'text/html','.js':'text/javascript','.glb':'model/gltf-binary','.map':'application/json'};
const server = http.createServer((req,res)=>{
  const u = decodeURIComponent(req.url.split('?')[0]);
  const f = path.join(dir, u);
  fs.readFile(f,(e,d)=>{ if(e){res.statusCode=404;res.end();return;}
    res.setHeader('Content-Type', types[path.extname(f)]||'application/octet-stream'); res.end(d); });
});
await new Promise(r=>server.listen(0,r));
const port = server.address().port;

const models = fs.readdirSync('glb').filter(f=>f.endsWith('.glb'))
  .filter(f=>!/debris|cone|box/.test(f)).map(f=>f.replace('.glb',''));

const browser = await chromium.launch();
const page = await browser.newPage({ viewport:{width:384,height:384}, deviceScaleFactor:2 });
for (const m of models){
  await page.goto(`http://localhost:${port}/viewer.html?src=glb/${m}.glb`);
  try {
    await page.waitForFunction(()=>{ const v=document.getElementById('mv'); return v && v.loaded; }, {timeout:15000});
  } catch(e){ console.log('TIMEOUT', m); continue; }
  await page.waitForTimeout(400);
  const el = await page.$('#mv');
  await el.screenshot({ path:`out/${m}.png`, omitBackground:true });
  console.log('baked', m);
}
await browser.close(); server.close();
console.log('DONE', models.length);
