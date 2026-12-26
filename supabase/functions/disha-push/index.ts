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
    const claim = await fetch(Deno.env.get("SUPABASE_URL") + "/rest/v1/rpc/claim_shop_push", {
      method:"POST", headers:{apikey:key,Authorization:"Bearer "+key,"Content-Type":"application/json"},
      body:JSON.stringify({p_ticket:ticket}), signal:AbortSignal.timeout(4000),
    });
    if (!claim.ok) return new Response(null,{status:403});
    const rows:{device:string}[] = await claim.json();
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
    const results = await Promise.allSettled(rows.map(async ({device})=>{
      const sent = await fetch("https://fcm.googleapis.com/v1/projects/"+project+"/messages:send",{
        method:"POST",headers:{"Content-Type":"application/json",Authorization:"Bearer "+bearer},
        signal:AbortSignal.timeout(6000),
        body:JSON.stringify({message:{token:device,data:{kind:"shop_changed"},
          android:{priority:"HIGH",ttl:"120s",collapse_key:"disha_changes"}}}),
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
