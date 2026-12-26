// The bearer token authorizes one read-only, expiring balance lookup.
// No account credentials, customer details or payment callbacks are accepted.
import QRCode from "npm:qrcode@1.5.4";

const headers = {
  "Cache-Control": "private, no-store, max-age=0",
  "X-Content-Type-Options": "nosniff",
  "Referrer-Policy": "no-referrer",
  "X-Robots-Tag": "noindex, nofollow",
  "Content-Security-Policy": "default-src 'none'; sandbox",
};
const plain = (text:string,status=200) => new Response(text,{status,headers});
const escape = (s:string) => s.replace(/[\u0000-\u001f]/g," ").replaceAll("&","&amp;").replaceAll("<","&lt;").replaceAll(">","&gt;");

Deno.serve(async request=>{
  if(request.method!=="GET")return plain("GET only",405);
  const token=new URL(request.url).searchParams.get("t");
  if(!token||!/^[0-9a-f]{64}$/.test(token))return plain("Invalid link.",404);
  try {
    const key=Deno.env.get("SUPABASE_ANON_KEY")!;
    const r=await fetch(Deno.env.get("SUPABASE_URL")+"/rest/v1/rpc/read_bill_link",{
      method:"POST",headers:{apikey:key,Authorization:"Bearer "+key,"Content-Type":"application/json"},
      body:JSON.stringify({p_token:token}),
    });
    if(!r.ok)return plain("Cannot verify the amount. Contact the shop.",503);
    const data=await r.json();
    if(!data)return plain("Link expired or unavailable. Ask the shop for a fresh bill.",404);
    if(data.status==="closed")return plain("No payment due. Do not pay again.");
    if(data.status!=="open"||!Number.isFinite(data.amount)||data.amount<=0)throw Error();
    const amount=data.amount.toFixed(2);
    const params=new URLSearchParams({pa:data.payee,pn:data.shop,tn:"Bill "+data.no,am:amount,cu:"INR"});
    const code=QRCode.create("upi://pay?"+params.toString().replaceAll("+","%20"),{errorCorrectionLevel:"M"});
    const n=code.modules.size;
    let path="";
    for(let y=0;y<n;y++)for(let x=0;x<n;x++)if(code.modules.get(y,x))path+="M"+x+" "+y+"h1v1h-1z";
    const body='<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 400 610"><rect fill="white" width="400" height="610"/>'+
      '<g text-anchor="middle" font-family="sans-serif" fill="#102344">'+
      '<text x="200" y="38" font-size="17">'+escape(data.shop.slice(0,32))+'</text>'+
      '<text x="200" y="76" font-size="16">Bill '+escape(data.no)+'</text>'+
      '<text x="200" y="126" font-size="34" font-weight="bold">₹'+amount+'</text>'+
      '<svg x="36" y="149" width="328" height="328" viewBox="-4 -4 '+(n+8)+' '+(n+8)+'"><path fill="black" shape-rendering="crispEdges" d="'+path+'"/></svg>'+
      '<text x="200" y="501" font-size="'+Math.min(17,535/data.payee.length)+'">'+escape(data.payee)+'</text>'+
      '<text x="200" y="546" font-size="14">Verify merchant and amount in your UPI app.</text>'+
      '<text x="200" y="576" font-size="14">Already paid? Contact the shop. Do not pay twice.</text></g></svg>';
    return new Response(body,{headers:{...headers,"Content-Type":"image/svg+xml; charset=utf-8"}});
  } catch {return plain("Unable to confirm balance. Contact the shop.",503);}
});
