(() => {
  const A=window.Satata,{ $,client,state,setBusy,configured }=A;
  const authMessage=(message,type="info")=>{const el=$("#auth-helper");if(el){el.textContent=message;el.dataset.state=type;el.style.color=type==="error"?"#b42318":type==="success"?"#067647":""}};
  const setAuthUI=session=>{
    state.session=session;
    $("#auth-panel").hidden=!!session;
    $("#app-content").hidden=!session;
    $("#sign-out").hidden=!session;
    $("#auth-status").textContent=session?(session.user.email||"Signed in"):(client?"Not signed in":"Supabase not configured");
    $("#settings-db-status").textContent=client?(session?"Connected":"Waiting for sign-in"):"Not configured";
    if(!session)authMessage(configured&&client?"Supabase configuration loaded. Enter your email and password, then create the owner account.":"Supabase client did not initialize. Check config.js and the Supabase JS library.","info");
    if(!client){$("#auth-panel").hidden=false;$("#app-content").hidden=true}
  };
  async function afterAuth(session){
    setAuthUI(session);
    if(session){
      try{await window.Satata.loadPermissions?.();}
      catch(err){
        console.warn("Role permissions could not be loaded. Apply the role-permissions migration before enabling user management.",err);
        if(/inactive/i.test(String(err.message||""))){authMessage("This account is inactive. Contact the administrator.","error");await client.auth.signOut();setAuthUI(null);return;}
      }
      const tasks=[window.Satata.modules.app.loadAll(),window.Satata.modules.reports?.load?.(),window.Satata.modules.reagents?.load?.(),window.Satata.modules.accounts?.load?.()].filter(Boolean);
      const results=await Promise.allSettled(tasks);const failed=results.find(r=>r.status==="rejected");if(failed)console.error("One or more post-login sections failed to load:",failed.reason);
    }
  }
  function init(){
    $("#auth-form").addEventListener("submit",async e=>{
      e.preventDefault();
      if(!client){authMessage("Supabase client is not initialized. Reload the app; if this persists, send a screenshot.","error");return}
      if(!navigator.onLine){authMessage("Internet connection required to sign in.","error");return}
      const btn=e.submitter||$("button[type=submit]",e.currentTarget);
      setBusy(btn,true,"Signing in...");
      try{
        const {data,error}=await client.auth.signInWithPassword({email:$("#auth-email").value.trim(),password:$("#auth-password").value});
        if(error)throw error;
        await afterAuth(data.session);
        authMessage("Signed in successfully.","success");
      }catch(err){authMessage(err.message||"Sign-in failed.","error")}
      finally{setBusy(btn,false)}
    });
    $("#create-account").addEventListener("click",async()=>{
      if(!client){authMessage("Supabase client is not initialized. The browser may have cached an old app version or failed to load the Supabase library.","error");return}
      if(!navigator.onLine){authMessage("Internet connection required to create an account.","error");return}
      const email=$("#auth-email").value.trim(),password=$("#auth-password").value;
      if(!email||password.length<6){authMessage("Enter a valid email address and a password of at least 6 characters.","error");return}
      const btn=$("#create-account");setBusy(btn,true,"Creating account...");
      try{
        const {data,error}=await client.auth.signUp({email,password});
        if(error)throw error;
        if(data.session){await afterAuth(data.session);authMessage("Account created and signed in.","success")}
        else authMessage("Account created. Check your email for a confirmation link, then return here to sign in.","success");
      }catch(err){authMessage(err.message||"Account creation failed.","error")}
      finally{setBusy(btn,false)}
    });
    $("#sign-out").addEventListener("click",async()=>{if(client)await client.auth.signOut();setAuthUI(null)});
    if(client){
      client.auth.getSession().then(({data,error})=>{if(error)authMessage(error.message,"error");return afterAuth(data.session)}).catch(err=>authMessage(err.message||"Could not read session.","error"));
      // Do not make Supabase data requests inside onAuthStateChange: the auth lock can
      // block those requests. Update UI synchronously, then refresh data after the callback returns.
      client.auth.onAuthStateChange((_event,session)=>{
        // Update UI synchronously; schedule data loading after the Supabase auth callback
        // returns so queries do not run while the auth lock is held.
        setAuthUI(session);
        if(session){
          // Refresh data after Supabase releases its auth lock. A stale app state must not
          // leave report templates/search empty even when the same user session is restored.
          window.setTimeout(()=>afterAuth(session),0);
        }
      });
    }else setAuthUI(null);
  }
  A.register("auth",{init,setAuthUI});
})();