import test from 'node:test';
import assert from 'node:assert/strict';
import { createServer } from 'node:http';
import { readFile } from 'node:fs/promises';
import { createRequire } from 'node:module';
const { chromium } = createRequire(import.meta.url)('playwright');

test('shop browse, filter, cart and COD checkout on desktop and phone', async t=>{
  const server=createServer(async(req,res)=>{
    if (!['/','/config.js','/shop.js','/style.css'].includes(req.url)) return res.writeHead(404).end();
    res.setHeader('Content-Type',req.url==='/'?'text/html':req.url.endsWith('js')?'text/javascript':'text/css');
    res.end(req.url==='/config.js'?"export default {url:'https://example.invalid',key:'test'}":
      await readFile('dist'+(req.url==='/'?'/index.html':req.url)));
  });
  await new Promise(resolve=>server.listen(0,'127.0.0.1',resolve));
  t.after(()=>server.close());
  const browser=await chromium.launch({executablePath:process.env.CHROMIUM_PATH || undefined});
  t.after(()=>browser.close());
  for(const width of [1280,375]) {
    const page=await browser.newPage({viewport:{width,height:800}});
    page.setDefaultTimeout(3000);
    const errors=[];
    page.on('pageerror',e=>errors.push(e.message));
    let order;
    await page.route('https://example.invalid/**',route=>{
      const r=route.request();
      if(r.url().endsWith('create_order')) order=r.postDataJSON();
      const json=r.url().endsWith('shop_catalog')?
        [{name:'Pencil',id:'p',available:true,unit:'pcs',retail_price:2.75},
         {name:'Notebook',id:'n',available:false,unit:'pcs',retail_price:80}]:
        r.url().includes('/auth/')?{access_token:'test'}:42;
      return route.fulfill({json});
    });
    await page.goto('http://127.0.0.1:'+server.address().port);
    await page.getByText('Notebook').waitFor();
    assert.equal(await page.getByText('Out of stock').isDisabled(),true);
    await page.fill('#search','pen');
    assert.equal(await page.locator('article').count(),1);
    await page.getByText('Add to bag').click();
    await page.getByText('Add to bag').click();
    await page.locator('.line button').click();
    assert.match(await page.innerText('#total'),/2.75/);
    await page.fill('[name=phone]','+910000000000');
    await page.fill('[name=password]','test');
    await page.click('#login button');
    await page.fill('textarea','Sample street');
    await page.click('#submit');
    await page.getByText(/Order #42/).waitFor();
    assert.deepEqual(order.p_items,[{product_id:'p',qty:1,expected_price:2.75}]);
    assert.equal(await page.innerText('#count'),'0');
    assert.equal(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth),true);
    assert.deepEqual(errors,[]);
    await page.close();
  }
});
