(() => {
  const A=window.Satata,{ $,client,state,setBusy,configured }=A;
  const authMessage=(message,type="info")=>{const el=$("#auth-helper");if(el){el.textContent=message;el.dataset.state=type;el.style.color=type==="error"?"#b42318":type==="success"?"#067647":""}};
  const verificationMessage=(message,type="info")=>{const el=$("#verification-status");if(el){el.textContent=message;el.dataset.state=type;el.style.color=type==="error"?"#b42318":type==="success"?"#067647":""}};
  const setAuthUI=session=>{
    state.session=session;
    document.body.classList.toggle("approval-pending",!!session);
    $("#auth-panel").hidden=!!session;
    $("#app-content").hidden=true;
    $("#verification-panel").hidden=true;
    $("#sign-out").hidden=!session;
    $("#verification-sign-out").hidden=!session;
    $("#auth-status").textContent=session?(session.user.email||"Signed in"):(client?"Not signed in":"Supabase not configured");
    $("#settings-db-status").textContent=client?(session?"Connected":"Waiting for sign-in"):"Not configured";
    if(!session)authMessage(configured&&client?"Supabase configuration loaded. Enter your email and password, then create the owner account.":"Supabase client did not initialize. Check config.js and the Supabase JS library.","info");
    if(!client){$("#auth-panel").hidden=false;$("#app-content").hidden=true;$("#verification-panel").hidden=true}
  };
  function showPending(session){
    $("#app-content").hidden=true;
    $("#verification-panel").hidden=false;
    $("#verification-email").textContent=session?.user?.email||"Your account";
    $("#verification-code").value="";
    verificationMessage("Your account is waiting for administrator approval. Enter the one-time code provided by the administrator.");
  }
  async function hashCode(code){
    if(!window.crypto?.subtle)throw new Error("Secure verification is unavailable in this browser. Open the app in an updated HTTPS browser.");
    const bytes=new TextEncoder().encode(String(code).trim());
    const digest=await crypto.subtle.digest("SHA-256",bytes);
    return Array.from(new Uint8Array(digest),b=>b.toString(16).padStart(2,"0")).join("");
  }
  let authRun=0;
  let activeUserId="";
  async function afterAuth(session){
    const run=++authRun;
    const userId=session?.user?.id||"";
    if(userId&&activeUserId===userId&&state.profile?.id===userId&&state.profile?.approved===true){
      setAuthUI(session);
      $("#verification-panel").hidden=true;
      document.body.classList.remove("approval-pending");
      $("#app-content").hidden=false;
      return;
    }
    activeUserId=userId;
    setAuthUI(session);
    if(!session)return;
    try {
      await A.loadPermissions?.();
      if(run!==authRun)return;
    } catch (err) {
      // A profile/permissions read failure is NOT proof that the account is pending.
      // Do not send an already-approved user to the PIN screen on a transient RLS/network error.
      console.error("Role permissions could not be loaded.", err);
      document.body.classList.remove("approval-pending");
      $("#app-content").hidden = true;
      $("#verification-panel").hidden = true;
      $("#auth-panel").hidden = false;
      authMessage("Could not verify your staff profile. Your session is preserved; check the connection and reload. Details: " + String(err?.message || err), "error");
      return;
    }
    if(run!==authRun)return;
    const profile=state.profile;
    if(!profile){
      document.body.classList.remove("approval-pending");
      $("#app-content").hidden = true;
      $("#verification-panel").hidden = true;
      $("#auth-panel").hidden = false;
      authMessage("Staff profile could not be found. Contact the administrator; no verification code was requested.", "error");
      return;
    }
    if(!profile.active){
      document.body.classList.remove("approval-pending");
      $("#app-content").hidden = true;
      $("#verification-panel").hidden = true;
      $("#auth-panel").hidden = false;
      authMessage("This account is inactive. Contact the administrator.", "error");
      return;
    }
    if(profile.approved!==true){showPending(session);return;}
    $("#verification-panel").hidden=true;
    document.body.classList.remove("approval-pending");
    $("#app-content").hidden=false;
    const tasks=[window.Satata.modules.app.loadAll(),window.Satata.modules.reports?.load?.(),window.Satata.modules.reagents?.load?.(),window.Satata.modules.accounts?.load?.()].filter(Boolean);
    const results=await Promise.allSettled(tasks);const failed=results.find(r=>r.status==="rejected");if(failed)console.error("One or more post-login sections failed to load:",failed.reason);
  }
  async function submitVerification(e){
    e.preventDefault();
    if(!client||!state.session){verificationMessage("Sign in before entering the verification code.","error");return}
    if(!navigator.onLine){verificationMessage("Internet connection required to verify this account.","error");return}
    const input=$("#verification-code"),button=$("#verify-account-code"),code=input.value.trim();
    if(!/^\d{8}$/.test(code)){verificationMessage("Enter the 8-digit code provided by the administrator.","error");return}
    setBusy(button,true,"Verifying...");
    try{
      const codeHash=await hashCode(code);
      const {data,error}=await client.rpc("verify_lab_user_code",{p_code_hash:codeHash});
      if(error)throw error;
      if(data!==true){verificationMessage("Code is invalid, expired, already used, or too many attempts were made. Ask the administrator to generate a new code.","error");return}
      verificationMessage("Code accepted. Loading your approved access...","success");
      await A.loadPermissions();
      if(state.profile?.approved===true){await afterAuth(state.session);}
      else verificationMessage("Approval could not be confirmed. Contact the administrator.","error");
    }catch(err){verificationMessage(err.message||"Verification failed. Confirm the admin approval migration has been applied.","error")}
    finally{setBusy(button,false)}
  }
  function init(){
    $("#auth-form").addEventListener("submit",async e=>{
      e.preventDefault();
      if(!client){authMessage("Supabase client is not initialized. Reload the app; if this persists, send a screenshot.","error");return}
      if(!navigator.onLine){authMessage("Internet connection required to sign in.","error");return}
      const btn=e.submitter||$("button[type=submit]",e.currentTarget);setBusy(btn,true,"Signing in...");
      try{const {data,error}=await client.auth.signInWithPassword({email:$("#auth-email").value.trim(),password:$("#auth-password").value});if(error)throw error;await afterAuth(data.session);if(state.profile?.approved===true)authMessage("Signed in successfully.","success");}
      catch(err){authMessage(err.message||"Sign-in failed.","error")}
      finally{setBusy(btn,false)}
    });
    $("#create-account").addEventListener("click",async()=>{
      if(!client){authMessage("Supabase client is not initialized. Check the app configuration.","error");return}
      if(!navigator.onLine){authMessage("Internet connection required to create an account.","error");return}
      const email=$("#auth-email").value.trim(),password=$("#auth-password").value;
      if(!email||password.length<6){authMessage("Enter a valid email address and a password of at least 6 characters.","error");return}
      const btn=$("#create-account");setBusy(btn,true,"Creating account...");
      try{const {data,error}=await client.auth.signUp({email,password});if(error)throw error;if(data.session){await afterAuth(data.session);if(state.profile?.approved!==true)verificationMessage("Account created. Wait for the administrator to generate your verification code.");}else authMessage("Account created. Check your email for a confirmation link, then return here to sign in.","success");}
      catch(err){authMessage(err.message||"Account creation failed.","error")}
      finally{setBusy(btn,false)}
    });
    $("#verification-form")?.addEventListener("submit",submitVerification);
    const signOut=async()=>{authRun++;activeUserId="";if(client)await client.auth.signOut();state.profile=null;setAuthUI(null)};
    $("#sign-out").addEventListener("click",signOut);
    $("#verification-sign-out")?.addEventListener("click",signOut);
    if(client){
      client.auth.getSession().then(({data,error})=>{if(error)authMessage(error.message,"error");return afterAuth(data.session)}).catch(err=>authMessage(err.message||"Could not read session.","error"));
      client.auth.onAuthStateChange((event,session)=>{
        if(event==="SIGNED_OUT"){authRun++;activeUserId="";state.profile=null;setAuthUI(null);return;}
        // Ignore token refresh / user-update events: they must not re-open staff approval.
        if(event==="INITIAL_SESSION"||event==="SIGNED_IN"){
          setAuthUI(session);
          if(session)window.setTimeout(()=>afterAuth(session),0);
        }
      });
    }else setAuthUI(null);
  }
  A.register("auth",{init,setAuthUI,afterAuth});
})();