import { JWT } from "npm:google-auth-library@9.15.1";

const project = "disha-stationary";
let client: JWT | undefined;
async function authorization() {
  if (!client) {
    const credentials = JSON.parse(Deno.env.get("FCM_SERVICE_ACCOUNT") || "{}");
    if (credentials.project_id !== project || !credentials.private_key ||
        !credentials.client_email?.endsWith("@" + project + ".iam.gserviceaccount.com")) {
      throw new Error("Missing FCM credentials");
    }
    client = new JWT({
      email: credentials.client_email, key: credentials.private_key,
      scopes: ["https://www.googleapis.com/auth/firebase.messaging"],
    });
  }
  const auth = await client.getAccessToken();
  if (!auth.token) throw new Error("Authorization unavailable");
  return auth.token;
}

// Generic wording only: names and amounts stay inside the app.
type Row = {device:string;uid:string;lang:string|null;kind:string|null;total:number};
const titles:Record<string,[string,string,string]> = {
  orders:["New orders","नए ऑर्डर","નવા ઓર્ડર"],
  sale:["Payment at checkout","बिल का भुगतान मिला","બિલની ચુકવણી મળી"],
  payment:["Credit payment received","उधार की रकम मिली","ઉધારની રકમ મળી"],
  stock:["Stock added","स्टॉक जोड़ा गया","સ્ટોક ઉમેરાયો"],
  low:["Low stock","कम स्टॉक","ઓછો સ્ટોક"],
  approval:["Pending approvals","मंज़ूरी बाकी है","મંજૂરી બાકી છે"],
};
function message({device,uid,lang,kind,total}:Row) {
  if (!kind || !titles[kind]) {
    return {token:device,data:{kind:"shop_changed"},
      android:{priority:"HIGH",ttl:"120s",collapse_key:"disha_changes"}};
  }
  const at = lang === "gu" ? 2 : lang === "hi" ? 1 : 0;
  const open = ["Open Disha to view","देखने के लिए Disha खोलें","જોવા માટે Disha ખોલો"][at];
  return {token:device,
    notification:{title:titles[kind][at],body:total+" · "+open},
    data:{kind:"shop_alert",id:kind,uid},
    android:{priority:"HIGH",ttl:"86400s",notification:{
      channel_id:"disha_"+kind,tag:"disha_"+kind,icon:"ic_shop_alert",visibility:"PRIVATE"}}};
}

Deno.serve(async (req) => {
  if (req.method !== "POST") return new Response(null, {status:405});
  const body = await req.json().catch(()=>null);
  const ticket = body?.ticket;
  if (typeof ticket !== "string" || !/^[a-f0-9-]{36}$/.test(ticket)) {
    return new Response(null, {status:403});
  }
  try {
    const key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
    // Atomically authenticate the database webhook before contacting FCM.
    const claim = await fetch(Deno.env.get("SUPABASE_URL") + "/rest/v1/rpc/claim_shop_push_v2", {
      method:"POST", headers:{apikey:key,Authorization:"Bearer "+key,"Content-Type":"application/json"},
      body:JSON.stringify({p_ticket:ticket}), signal:AbortSignal.timeout(4000),
    });
    if (!claim.ok) return new Response(null,{status:403});
    const rows:Row[] = await claim.json();
    if (body?.validate_only === true) {
      const bearer = await authorization();
      const check = await fetch("https://fcm.googleapis.com/v1/projects/"+project+"/messages:send", {
        method:"POST",headers:{"Content-Type":"application/json",Authorization:"Bearer "+bearer},
        signal:AbortSignal.timeout(6000),
        body:JSON.stringify({validate_only:true,message:{topic:"disha_probe",data:{kind:"probe"}}}),
      });
      await check.body?.cancel();
      return new Response(null,{status:check.ok?204:502});
    }
    if (!rows.length) return new Response(null,{status:204});
    const bearer = await authorization();
    const results = await Promise.allSettled(rows.map(async (row)=>{
      const sent = await fetch("https://fcm.googleapis.com/v1/projects/"+project+"/messages:send",{
        method:"POST",headers:{"Content-Type":"application/json",Authorization:"Bearer "+bearer},
        signal:AbortSignal.timeout(6000),
        body:JSON.stringify({message:message(row)}),
      });
      await sent.body?.cancel();
      if (!sent.ok) throw new Error("FCM delivery failure");
    }));
    const failed=results.filter(r=>r.status==="rejected").length;
    if(failed) console.warn("FCM requests not accepted",failed);
    return new Response(null,{status:failed?502:204});
  } catch {
    console.warn("Check push credentials and service availability");
    return new Response(null,{status:503});
  }
});
