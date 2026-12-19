import { mkdirSync, writeFileSync, copyFileSync } from 'node:fs';
const { VITE_SUPABASE_URL:url, VITE_SUPABASE_ANON_KEY:key } = process.env;
if (!url || new URL(url).protocol !== 'https:' || !key ||
    !(key.startsWith('sb_publishable_') || (key.startsWith('eyJ') &&
      JSON.parse(Buffer.from(key.split('.')[1], 'base64url')).role === 'anon'))) {
  throw Error('Set the HTTPS project URL and a public Supabase key');
}
mkdirSync('dist',{recursive:true});
for (const f of ['index.html','shop.js','style.css','disha.png']) copyFileSync(f,'dist/'+f);
writeFileSync('dist/config.js','export default '+JSON.stringify({url:new URL(url).origin,key})+';');
