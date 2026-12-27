import config from './config.js';
const el = id => document.getElementById(id);
const money = n => new Intl.NumberFormat('en-IN',{style:'currency',currency:'INR'}).format(n);
const cart = new Map();
let products = [], token = '', busy = false;
function node(tag, text) {
  const n = document.createElement(tag);
  n.textContent = text;
  return n;
}
async function post(path, body) {
  const headers = {'Content-Type':'application/json',apikey:config.key};
  if (token) headers.Authorization = 'Bearer '+token;
  const res = await fetch(config.url+path,{method:'POST',headers,body:JSON.stringify(body)});
  if (res.status === 401) signOut();
  if (!res.ok) throw Error(res.status === 401 ? 'Please sign in again.' : 'Request rejected. Check your account, address and available stock.');
  return res.json();
}
function render() {
  const q = el('search').value.trim().toLowerCase();
  el('products').replaceChildren();
  for (const p of products) {
    if (![p.name,p.brand,p.category].join(' ').toLowerCase().includes(q)) continue;
    const card = node('article','');
    const add = node('button',p.available?'Add to bag':'Out of stock');
    add.disabled = !p.available || busy;
    add.onclick = () => {cart.set(p,(cart.get(p)||0)+1); bag();};
    card.append(node('small',p.category || 'Stationery'),node('h3',[p.brand,p.name].filter(Boolean).join(' ')),
      node('p',money(p.retail_price)+' / '+p.unit),add);
    el('products').append(card);
  }
  el('notice').textContent = !products.length?'Store closed or no products available.':
    el('products').children.length?'':'No matching products.';
  bag();
}
function bag() {
  const lines = el('lines');
  lines.replaceChildren();
  let sum = 0, count = 0;
  for (const [p,n] of cart) {
    const row = node('div','');
    row.className = 'line';
    const minus = node('button','−');
    minus.setAttribute('aria-label','Remove one '+p.name);
    minus.disabled = busy;
    minus.onclick = () => {if (n===1) cart.delete(p); else cart.set(p,n-1); bag();};
    const subtotal = Math.round(p.retail_price*100)*n;
    row.append(node('span',n+' × '+p.name),node('strong',money(subtotal/100)),minus);
    lines.append(row);
    sum+=subtotal;
    count+=n;
  }
  el('count').textContent = count;
  el('total').textContent = count?'Total '+money(sum/100):'Your bag is empty';
  el('submit').disabled = !count || busy;
  el('logout').disabled = busy;
}
function signOut() {
  token='';
  el('login').hidden=false;
  el('order').hidden=true;
  el('order').reset();
  el('feedback').textContent='';
}
el('logout').onclick=signOut;
el('search').oninput=render;
el('login').onsubmit=async e=>{
  e.preventDefault();
  const form=e.target;
  const button=form.querySelector('button');
  button.disabled=true;
  try {
    const result=await post('/auth/v1/token?grant_type=password',Object.fromEntries(new FormData(form)));
    token=result.access_token;
    form.hidden=true;
    el('order').hidden=false;
    el('feedback').textContent='';
  } catch {el('feedback').textContent='Sign-in failed. Check your registered phone and password.';}
  finally {form.reset(); button.disabled=false;}
};
el('order').onsubmit=async e=>{
  e.preventDefault();
  if (!cart.size || busy || !token) return;
  busy=true;
  render();
  el('feedback').textContent='Submitting…';
  try {
    const id=await post('/rest/v1/rpc/create_order',{
      p_address:{...Object.fromEntries(['street','landmark','city','pin'].map(k=>[k,String(new FormData(e.target).get(k)||'').trim()])),state:'Gujarat'},p_payment:'cash',
      p_items:[...cart].map(([p,qty])=>({product_id:p.id,qty,expected_price:p.retail_price}))
    });
    cart.clear();
    el('feedback').textContent='Order #'+id+' received. Pay on delivery.';
    e.target.reset();
    await load();
  } catch(err) {
    el('feedback').textContent=err instanceof TypeError?'Network interrupted. Confirm with the shop before retrying.':err.message;
  } finally {busy=false;render();}
};
async function load(){
  try {products=await post('/rest/v1/rpc/shop_catalog',{}); render();}
  catch {el('notice').textContent='Cannot load catalogue. Refresh to retry.';}
}
load();
