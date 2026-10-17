(() => {
  "use strict";
  const $=(s,r=document)=>r.querySelector(s), $$=(s,r=document)=>[...r.querySelectorAll(s)];
  const esc=s=>String(s??"").replace(/[&<>"']/g,c=>({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;","'":"&#39;"}[c]));
  const money=n=>new Intl.NumberFormat("en-BD",{style:"currency",currency:"BDT",minimumFractionDigits:0,maximumFractionDigits:0}).format(Number(n)||0);
  const capitalizeWords=s=>String(s??"").split(/(\s+)/).map(part=>{if(!part.trim())return part;return part.split(/([-’'])/).map(token=>{if(!token||token==="-"||token==="’"||token==="'")return token;if(/[A-Z]/.test(token)&&token===token.toLocaleUpperCase("en"))return token;return token.toLocaleLowerCase("en").replace(/^([a-z])/,(m)=>m.toLocaleUpperCase("en"));}).join("");}).join("");
  const config=window.SATATA_CONFIG||{};
  const configured=!!(config.supabaseUrl&&config.supabaseAnonKey);
  const client=configured&&window.supabase?window.supabase.createClient(config.supabaseUrl,config.supabaseAnonKey):null;
  const state={session:null,tests:[],doctors:[],referrers:[],selected:new Map(),patients:[],invoices:[],directoryType:null};
  const showNotice=(message,type="success")=>{const el=$("#notice");if(!el)return;el.textContent=message;el.className="notice"+(type==="success"?"":" "+type);el.hidden=false;};
  const setBusy=(button,busy,label)=>{if(!button)return;button.disabled=busy;if(busy){button.dataset.label=button.textContent;button.textContent=label||"Please wait..."}else if(button.dataset.label){button.textContent=button.dataset.label;delete button.dataset.label}};
  const requireClient=()=>{if(!client)throw new Error("Supabase is not configured. Check assets/js/config.js.");if(!state.session)throw new Error("Please sign in first.");if(!navigator.onLine)throw new Error("Internet connection required. Nothing was saved.");};
  async function query(table,columns="*"){requireClient();const {data,error}=await client.from(table).select(columns);if(error)throw error;return data||[]}
  const A={$, $$, esc, money, capitalizeWords, client, configured, state, showNotice, setBusy, requireClient, query, modules:{}, register(name,mod){this.modules[name]=mod;}};
  window.__satataReportRuntimeErrors=window.__satataReportRuntimeErrors||[];
  window.addEventListener("error",e=>{const item={message:String(e.message||"Script error"),file:String(e.filename||"").split("/").pop(),line:e.lineno||0,column:e.colno||0};window.__satataReportRuntimeErrors.push(item);if(window.__satataReportRuntimeErrors.length>15)window.__satataReportRuntimeErrors.shift();});
  window.addEventListener("unhandledrejection",e=>{window.__satataReportRuntimeErrors=window.__satataReportRuntimeErrors||[];window.__satataReportRuntimeErrors.push({message:String(e.reason?.message||e.reason||"Unhandled rejection")});if(window.__satataReportRuntimeErrors.length>15)window.__satataReportRuntimeErrors.shift();});
  window.Satata=A;
  window.addEventListener("online",()=>showNotice("Internet connection restored. You can retry cloud actions."));
  window.addEventListener("offline",()=>{const b=$("#connection-banner");if(b)b.hidden=false;showNotice("You're offline. Cloud actions are disabled until the connection returns.","info");});
  const banner=$("#connection-banner");if(banner)banner.hidden=navigator.onLine;
  const today=$("#today-label");if(today)today.textContent=new Intl.DateTimeFormat("en",{dateStyle:"medium"}).format(new Date());
})();