(() => {
  const A=window.Satata,{ $,client,state,showNotice,setBusy,configured }=A;
  const setAuthUI=session=>{
    state.session=session;
    $("#auth-panel").hidden=!!session;
    $("#app-content").hidden=!session;
    $("#sign-out").hidden=!session;
    $("#auth-status").textContent=session?(session.user.email||"Signed in"):(client?"Not signed in":"Supabase not configured");
    $("#settings-db-status").textContent=client?(session?"Connected":"Waiting for sign-in"):"Not configured";
    const helper=$("#auth-helper");
    if(helper)helper.textContent=configured&&client
      ?"Supabase configuration loaded. Sign in or create the owner account to continue."
      :"Supabase client did not initialize. Check config.js and the Supabase JS library.";
    if(!client){$("#auth-panel").hidden=false;$("#app-content").hidden=true;showNotice("Supabase client could not initialize. Check the configuration and reload.","error")}
  };
  async function afterAuth(session){setAuthUI(session);if(session)await window.Satata.modules.app.loadAll();}
  function init(){
    $("#auth-form").addEventListener("submit",async e=>{e.preventDefault();if(!client)return showNotice("Supabase client is not initialized. Reload the app and check the configuration.","error");if(!navigator.onLine)return showNotice("Internet connection required to sign in.","error");const btn=e.submitter||$("button[type=submit]",e.currentTarget);setBusy(btn,true,"Signing in...");try{const {data,error}=await client.auth.signInWithPassword({email:$("#auth-email").value.trim(),password:$("#auth-password").value});if(error)throw error;await afterAuth(data.session);showNotice("Signed in successfully")}catch(err){showNotice(err.message||"Sign-in failed.","error")}finally{setBusy(btn,false)}});
    $("#create-account").addEventListener("click",async()=>{if(!client)return showNotice("Supabase client is not initialized. Reload the app and check the configuration.","error");if(!navigator.onLine)return showNotice("Internet connection required to create an account.","error");const email=$("#auth-email").value.trim(),password=$("#auth-password").value;if(!email||password.length<6)return showNotice("Enter an email and a password of at least 6 characters.","error");try{const {data,error}=await client.auth.signUp({email,password});if(error)throw error;showNotice(data.session?"Account created.":"Account created. Check your email if confirmation is enabled.");if(data.session)await afterAuth(data.session)}catch(err){showNotice(err.message||"Account creation failed.","error")}});
    $("#sign-out").addEventListener("click",async()=>{if(client)await client.auth.signOut();setAuthUI(null)});
    if(client){client.auth.getSession().then(({data,error})=>{if(error)showNotice(error.message,"error");return afterAuth(data.session)}).catch(err=>showNotice(err.message||"Could not read session.","error"));client.auth.onAuthStateChange((_event,session)=>{setAuthUI(session);if(session)window.Satata.modules.app.loadAll()})}else setAuthUI(null);
  }
  A.register("auth",{init,setAuthUI});
})();