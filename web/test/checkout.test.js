import test from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import vm from 'node:vm';

test('checkout sends the selected item at the displayed price and clears only on success',async()=>{
  const elements = {};
  function createElement(){
    return {children:[],value:'',append(...nodes){this.children.push(...nodes);},
      replaceChildren(){this.children=[];},reset(){},querySelector(){return {};},setAttribute(){}};
  }
  const html=await readFile('dist/index.html','utf8');
  for(const m of html.matchAll(/id="([^"]+)"/g)) elements[m[1]]=createElement();
  let fail=true, request;
  const ctx={
    document:{createElement,getElementById:id=>elements[id]},
    FormData:Map,
    fetch:async(url,options)=>{
      if(url.endsWith('shop_catalog'))return {ok:true,json:()=>[
        {name:'Pencil',id:'p',available:true,unit:'pcs',retail_price:2.75},
        {name:'Notebook',id:'n',available:false,unit:'pcs',retail_price:80}]};
      if(url.includes('/auth/'))return {ok:true,json:()=>({access_token:'sample'})};
      request=options;
      return {ok:!fail,json:()=>42};
    }
  };
  const js=await readFile('dist/shop.js','utf8');
  vm.runInNewContext(js.replace(/^import .*;/,"const config={url:'',key:'test'};"),ctx);
  await new Promise(r=>setImmediate(r));
  assert.equal(elements.products.children[1].children.at(-1).disabled,true);
  elements.search.value='pen';
  elements.search.oninput();
  assert.equal(elements.products.children.length,1);
  const add=elements.products.children[0].children.at(-1);
  add.onclick();add.onclick();
  elements.lines.children[0].children.at(-1).onclick();
  assert.match(elements.total.textContent,/2.75/);
  function event(form){
    return {preventDefault(){},target:Object.assign([['street','Sample street']],form)};
  }
  await elements.login.onsubmit(event(elements.login));
  await elements.order.onsubmit(event(elements.order));
  assert.equal(elements.count.textContent,1);
  fail=false;
  await elements.order.onsubmit(event(elements.order));
  assert.equal(request.headers.Authorization,'Bearer sample');
  assert.deepEqual(JSON.parse(request.body).p_items,[{product_id:'p',qty:1,expected_price:2.75}]);
  assert.equal(elements.count.textContent,0);
  assert.match(elements.feedback.textContent,/Order #42/);
});
