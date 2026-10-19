(() => {
  "use strict";
  const A=window.Satata;
  if(!A)return;
  const {$,$$}=A;
  const ACTIONS=[
    {key:"dashboard.view",label:"Dashboard",group:"Workspace"},
    {key:"patients.view",label:"View patients",group:"Reception"},
    {key:"patients.create",label:"Register patient",group:"Reception"},
    {key:"patients.edit",label:"Edit patient",group:"Reception"},
    {key:"patients.delete",label:"Delete patient",group:"Reception"},
    {key:"invoice.view",label:"View invoices",group:"Reception"},
    {key:"invoice.create",label:"Create invoice",group:"Reception"},
    {key:"invoice.edit",label:"Edit invoice",group:"Reception"},
    {key:"invoice.delete",label:"Delete invoice",group:"Reception"},
    {key:"payment.receive",label:"Receive payment",group:"Accounts"},
    {key:"discount.apply",label:"Apply discount",group:"Accounts"},
    {key:"invoice.print",label:"Print invoice",group:"Reception"},
    {key:"catalog.view",label:"View test catalog",group:"Laboratory"},
    {key:"catalog.manage",label:"Manage test catalog and rates",group:"Laboratory"},
    {key:"results.view",label:"View result entry",group:"Laboratory"},
    {key:"results.create",label:"Enter results",group:"Laboratory"},
    {key:"results.edit",label:"Edit results",group:"Laboratory"},
    {key:"results.release",label:"Approve / release reports",group:"Laboratory"},
    {key:"reports.view",label:"View laboratory reports",group:"Laboratory"},
    {key:"reports.print",label:"Print laboratory reports",group:"Laboratory"},
    {key:"ultrasound.view",label:"View ultrasound reports",group:"Laboratory"},
    {key:"ultrasound.manage",label:"Create / edit ultrasound reports",group:"Laboratory"},
    {key:"analytics.view",label:"View analytics",group:"Reports & Finance"},
    {key:"accounts.view",label:"View accounts and financial reports",group:"Reports & Finance"},
    {key:"expenses.manage",label:"Manage expenses",group:"Reports & Finance"},
    {key:"directory.manage",label:"Manage doctors and referrers",group:"Workspace"},
    {key:"reagents.view",label:"View reagent inventory",group:"Laboratory"},
    {key:"reagents.manage",label:"Manage reagent inventory",group:"Laboratory"},
    {key:"hr.view",label:"View human resources",group:"Administration"},
    {key:"hr.manage",label:"Manage human resources",group:"Administration"},
    {key:"settings.manage",label:"Manage application settings",group:"Administration"},
    {key:"users.manage",label:"Manage users and permissions",group:"Administration"},
    {key:"analytics.tests.view",label:"Test-wise count",group:"Reports & Finance"},
    {key:"analytics.doctors.view",label:"Doctor-wise analytics",group:"Reports & Finance"},
    {key:"analytics.referrers.view",label:"Referrer-wise analytics",group:"Reports & Finance"},
    {key:"analytics.outstanding.view",label:"Outstanding analytics",group:"Reports & Finance"},
    {key:"accounts.transactions.view",label:"View transactions",group:"Reports & Finance"},
    {key:"accounts.payments.view",label:"Payment receive list",group:"Reports & Finance"},
    {key:"accounts.collections.view",label:"Collection history",group:"Reports & Finance"},
    {key:"accounts.category-income.view",label:"Category-wise income",group:"Reports & Finance"},
    {key:"accounts.doctor-income.view",label:"Doctor-wise income",group:"Reports & Finance"},
    {key:"accounts.referrer-income.view",label:"Referrer-wise income",group:"Reports & Finance"},
    {key:"accounts.date-income.view",label:"Date-to-date income",group:"Reports & Finance"},
    {key:"accounts.patient-due.view",label:"Patient due report",group:"Reports & Finance"},
    {key:"accounts.referrer-due.view",label:"Referrer due report",group:"Reports & Finance"},
    {key:"accounts.discount-summary.view",label:"Discount summary",group:"Reports & Finance"},
    {key:"accounts.discount-audit.view",label:"Extra discount audit",group:"Reports & Finance"},
    {key:"accounts.daily-cash.view",label:"Daily cash summary",group:"Reports & Finance"},
    {key:"accounts.financial.view",label:"Financial statement",group:"Reports & Finance"},
    {key:"accounts.profit-loss.view",label:"Profit / loss summary",group:"Reports & Finance"},
    {key:"settings.templates.manage",label:"Manage report templates",group:"Administration"},
    {key:"settings.configuration.manage",label:"Manage report configuration",group:"Administration"},
    {key:"settings.ultrasound.manage",label:"Manage ultrasound signatory",group:"Administration"},
    {key:"settings.application.manage",label:"Manage application settings",group:"Administration"},
    {key:"settings.invoice.manage",label:"Manage invoice settings",group:"Administration"},
    {key:"audit.view",label:"View activity log",group:"Administration"}
  ];
  const VIEW_PERMISSION={
    dashboard:"dashboard.view","new-invoice":"invoice.create",patients:"patients.view",
    "test-catalog":"catalog.view",results:"results.view",reports:"reports.view",
    "ultrasound-reports":"ultrasound.view",analytics:"analytics.view",doctors:"directory.manage",
    referrers:"directory.manage",accounts:"accounts.view",reagents:"reagents.view",hr:"hr.view",
    settings:"settings.manage","user-management":"users.manage"
  };
  let currentPermissions={},profiles=[],templates=[],selectedUserId="",editingTemplateKey="",permissionsReady=false;
  const isAdmin=()=>A.state.profile?.active!==false&&A.state.profile?.role==="admin"&&!A.state.profile?.custom_role;
  const can=key=>{
    if(isAdmin())return true;
    if(currentPermissions[key]===true)return true;
    if(key==="accounts.view")return Object.keys(currentPermissions).some(k=>k.startsWith("accounts.")&&currentPermissions[k]===true)||currentPermissions["expenses.manage"]===true;
    if(key==="analytics.view")return Object.keys(currentPermissions).some(k=>k.startsWith("analytics.")&&currentPermissions[k]===true);
    if(key==="settings.manage")return Object.keys(currentPermissions).some(k=>k.startsWith("settings.")&&currentPermissions[k]===true);
    return false;
  };
  A.can=can;
  A.permissionKeys=ACTIONS.map(a=>a.key);
  A.applyAccess=()=>{
    const admin=isAdmin();
    $$(".nav-item[data-view]").forEach(button=>{
      const view=button.dataset.view;
      const key=VIEW_PERMISSION[view];
      if(button.dataset.settingsPage)button.hidden=!admin&&!(can("settings.manage")||can(button.dataset.permission||""));
      else if(key)button.hidden=!admin&&!can(key);
    });
    const groups=[...new Set($$(".nav-label").map(el=>el))];
    groups.forEach(label=>{
      let next=label.nextElementSibling,visible=false;
      while(next&&!next.classList.contains("nav-label")&&!next.classList.contains("sidebar-footer")){
        if(next.matches(".nav-item")&&!next.hidden)visible=true;
        if(next.classList.contains("nav-submenu")&&!next.hidden&&[...next.querySelectorAll(".nav-item")].some(b=>!b.hidden))visible=true;
        next=next.nextElementSibling;
      }
      label.hidden=!visible;
    });
    $$('[data-view="user-management"]').forEach(el=>el.hidden=!admin&&!can("users.manage"));
    const userToggle=$('[data-user-toggle="true"]'),userSubmenu=$("#user-management-submenu");
    if(userToggle&&userSubmenu){userToggle.hidden=!admin&&!can("users.manage");userSubmenu.hidden=true;$$("[data-user-tab]").forEach(el=>el.hidden=!admin&&!can("users.manage"));}
    $$("[data-permission]").forEach(el=>{el.hidden=!can(el.dataset.permission);});
  };
  A.loadPermissions=async()=>{
    if(!A.client||!A.state.session)return;
    let result=await A.client.from("user_profiles").select("id,display_name,email,role,custom_role,active,approved,permissions_override").eq("id",A.state.session.user.id).maybeSingle();
    if(result.error){
      // Backward-compatible mode until the new additive migrations are applied.
      // Retry with approval status included. Do not infer pending status from a failed extended query.
      const legacy=await A.client.from("user_profiles").select("id,display_name,email,role,active,approved").eq("id",A.state.session.user.id).maybeSingle();
      if(legacy.error)throw legacy.error;
      A.state.profile=legacy.data||null;
      if(!legacy.data||!legacy.data.active){currentPermissions={};A.applyAccess();throw new Error("This account is inactive or its user profile is unavailable. Contact the administrator.");}
      permissionsReady=false;
      const role=legacy.data.role;
      currentPermissions=role==="admin"?{}:role==="technician"?{"dashboard.view":true,"patients.view":true,"invoice.view":true,"catalog.view":true,"results.view":true,"results.create":true,"results.edit":true,"reports.view":true,"reports.print":true,"reagents.view":true}:role==="accounts"?{"dashboard.view":true,"invoice.view":true,"payment.receive":true,"accounts.view":true,"expenses.manage":true,"analytics.view":true}:{"dashboard.view":true,"patients.view":true,"patients.create":true,"invoice.view":true,"invoice.create":true,"payment.receive":true,"invoice.print":true,"reports.view":true,"reports.print":true};
      A.applyAccess();return;
    }
    const data=result.data;
    A.state.profile=data||null;
    if(!data||!data.active){currentPermissions={};A.applyAccess();throw new Error("This account is inactive or its user profile is unavailable. Contact the administrator.");}
    if(data.role==="admin"&&!data.custom_role){currentPermissions={};permissionsReady=true;A.applyAccess();return;}
    let permissionSource=data.permissions_override;
    if(!permissionSource){
      const roleKey=data.custom_role||data.role;
      const template=await A.client.from("lab_role_templates").select("permissions").eq("role_key",roleKey).maybeSingle();
      if(template.error)throw template.error;
      permissionSource=template.data?.permissions||{};
    }
    currentPermissions=permissionSource||{};permissionsReady=true;A.applyAccess();
  };
  function permissionCheckboxes(permissions,prefix){
    const groups=[...new Set(ACTIONS.map(a=>a.group))];
    return groups.map(group=>{
      const items=ACTIONS.filter(a=>a.group===group);
      const all=items.every(a=>permissions[a.key]===true);
      return '<fieldset class="permission-group"><legend><label class="permission-group-toggle"><input type="checkbox" data-check-group="'+A.esc(prefix+group)+'" '+(all?'checked':'')+'> '+A.esc(group)+' — select all</label></legend><div class="permission-grid">'+items.map(a=>'<label class="permission-check"><input type="checkbox" data-permission-key="'+A.esc(a.key)+'" '+(permissions[a.key]===true?'checked':'')+'> <span>'+A.esc(a.label)+'</span></label>').join("")+'</div></fieldset>';
    }).join("");
  }
  function readPermissions(container){const out={};$$("[data-permission-key]",container).forEach(el=>out[el.dataset.permissionKey]=el.checked);return out;}
  function syncGroupChecks(container){$$("[data-check-group]",container).forEach(groupBox=>{const fieldset=groupBox.closest("fieldset");const children=$$("[data-permission-key]",fieldset);groupBox.checked=children.length>0&&children.every(c=>c.checked);groupBox.indeterminate=children.some(c=>c.checked)&&!groupBox.checked;});}
  function roleOptions(selected){return templates.map(t=>'<option value="'+A.esc(t.role_key)+'" '+(selected===t.role_key?'selected':'')+'>'+A.esc(t.label)+'</option>').join("");}
  async function loadData(){
    A.requireClient();
    const [p,t]=await Promise.all([
      A.client.from("user_profiles").select("id,display_name,email,role,custom_role,active,approved,permissions_override,created_at").order("created_at",{ascending:false}),
      A.client.from("lab_role_templates").select("role_key,label,description,permissions,is_system,updated_at").order("label")
    ]);
    if(p.error)throw p.error;if(t.error)throw t.error;
    profiles=p.data||[];templates=t.data||[];
    renderUsers();renderTemplates();
  }
  function renderUsers(){
    const target=$("#user-management-table");if(!target)return;
    if(!profiles.length){target.innerHTML='<div class="empty-state">No user profiles found.</div>';return;}
    target.innerHTML='<div class="table-wrap"><table class="data-table"><thead><tr><th>User</th><th>Role</th><th>Status</th><th>Permissions</th><th>Action</th></tr></thead><tbody>'+profiles.map(p=>{
      const role=p.custom_role||p.role,template=templates.find(t=>t.role_key===role);
      const status=p.active?'<span class="pill pill-success">Active</span>':'<span class="pill pill-danger">Inactive</span>';
      const approval=p.approved?'<span class="pill pill-success">Approved</span>':'<span class="pill pill-warning">Pending approval</span>';
      const codeButton=!p.approved&&p.active?'<button class="btn btn-primary btn-small" type="button" data-generate-code="'+A.esc(p.id)+'">Generate Code</button>':'';
      return '<tr><td><strong>'+A.esc(p.display_name||p.email||"Staff")+'</strong><small class="table-subtext">'+A.esc(p.email||"Email unavailable")+'</small>'+codeButton+'</td><td>'+A.esc(template?.label||role)+'</td><td>'+status+'<br>'+approval+'</td><td>'+(p.permissions_override?'<span class="pill">Custom</span>':'<span class="pill">Role template</span>')+'</td><td><button class="btn btn-secondary btn-small" type="button" data-edit-user="'+A.esc(p.id)+'">Edit access</button></td></tr>';
    }).join("")+'</tbody></table></div>';
  }
  function renderTemplates(){
    const target=$("#role-template-list");if(!target)return;
    target.innerHTML=templates.map(t=>'<button type="button" class="role-template-option '+(editingTemplateKey===t.role_key?'active':'')+'" data-edit-template="'+A.esc(t.role_key)+'"><strong>'+A.esc(t.label)+'</strong><small>'+A.esc(t.description||"Role template")+'</small><span>'+(Object.values(t.permissions||{}).filter(Boolean).length)+' permissions enabled</span></button>').join("");
    const select=$("#user-role-template");if(select){const prior=select.value;select.innerHTML=roleOptions(prior||"reception");}
  }
  function showUserEditor(user){
    selectedUserId=user.id;
    $("#user-editor-title").textContent="Edit access — "+(user.display_name||user.email||"Staff");
    $("#user-editor").hidden=false;
    $("#user-editor-id").value=user.id;
    $("#user-editor-name").textContent=(user.display_name||"Staff")+" · "+(user.email||"No email");
    $("#user-role-template").innerHTML=roleOptions(user.custom_role||user.role);
    $("#user-active").checked=!!user.active;
    $("#user-custom-permissions").checked=!!user.permissions_override;
    const effective=user.permissions_override||templates.find(t=>t.role_key===(user.custom_role||user.role))?.permissions||{};
    $("#user-permission-editor").innerHTML=permissionCheckboxes(effective,"user-");
    $("#user-permission-editor").hidden=!user.permissions_override;
    syncGroupChecks($("#user-permission-editor"));
  }
  function showTemplateEditor(template){
    editingTemplateKey=template?.role_key||"";
    $("#template-editor").hidden=false;
    $("#template-key").value=template?.role_key||"";
    $("#template-key").readOnly=!!template;
    $("#template-label").value=template?.label||"";
    $("#template-description").value=template?.description||"";
    $("#template-permission-editor").innerHTML=permissionCheckboxes(template?.permissions||{},"template-");
    $("#template-delete").hidden=!template||template.is_system;
    renderTemplates();
  }
  async function generateVerificationCode(userId){
    const user=profiles.find(p=>p.id===userId);
    if(!user||user.approved||!user.active){A.showNotice("Choose an active, pending staff account.","error");return}
    if(!window.crypto?.getRandomValues||!window.crypto?.subtle){A.showNotice("Secure code generation requires an updated HTTPS browser.","error");return}
    const button=$('[data-generate-code="'+CSS.escape(userId)+'"]');A.setBusy(button,true,"Generating...");
    try{
      const random=new Uint32Array(1);crypto.getRandomValues(random);
      const code=String(random[0]%100000000).padStart(8,"0");
      const digest=await crypto.subtle.digest("SHA-256",new TextEncoder().encode(code));
      const codeHash=Array.from(new Uint8Array(digest),b=>b.toString(16).padStart(2,"0")).join("");
      const {data,error}=await A.client.rpc("admin_generate_lab_user_code",{p_user_id:userId,p_code_hash:codeHash});
      if(error)throw error;
      $("#verification-code-recipient").textContent=user.email||"Staff account";
      $("#generated-verification-code").textContent=code;
      const expiry=data?new Date(data).toLocaleTimeString():"in 10 minutes";
      $("#verification-code-expiry").textContent="Expires at "+expiry+" (about 10 minutes). It can be used once.";
      const dialog=$("#verification-code-dialog");
      if(dialog?.showModal)dialog.showModal();else window.alert("One-time verification code for "+(user.email||"staff")+": "+code+" (expires in 10 minutes)");
      A.showNotice("One-time code generated. Share it privately with this staff member.");
    }catch(err){A.showNotice(err.message||"Could not generate verification code. Apply the admin approval migration first.","error")}
    finally{A.setBusy(button,false)}
  }
  async function saveUser(e){
    e.preventDefault();
    const button=$("#save-user-access");A.setBusy(button,true,"Saving access...");
    try{
      const id=$("#user-editor-id").value,roleKey=$("#user-role-template").value;
      const template=templates.find(t=>t.role_key===roleKey);if(!template)throw new Error("Choose a valid role template.");
      if(id===A.state.session.user.id&&(roleKey!=="admin"||!$("#user-active").checked))throw new Error("You cannot remove or deactivate your own administrator access.");
      const custom=$("#user-custom-permissions").checked;
      const updates={active:$("#user-active").checked,permissions_override:custom?readPermissions($("#user-permission-editor")):null,updated_at:new Date().toISOString()};
      const fixed=["admin","reception","technician","verifier","accounts"].includes(roleKey);
      updates.role=fixed?roleKey:"reception";
      updates.custom_role=fixed?null:roleKey;
      const {error}=await A.client.from("user_profiles").update(updates).eq("id",id);
      if(error)throw error;
      A.showNotice("User access updated. The user must sign in again to refresh permissions.");
      $("#user-editor").hidden=true;await loadData();
    }catch(err){A.showNotice(err.message||"Could not update user access.","error");}
    finally{A.setBusy(button,false);}
  }
  async function saveTemplate(e){
    e.preventDefault();const button=$("#save-role-template");A.setBusy(button,true,"Saving template...");
    try{
      const roleKey=$("#template-key").value.trim().toLowerCase().replace(/[^a-z0-9_-]/g,"-");
      const label=$("#template-label").value.trim();if(!roleKey||!label)throw new Error("Role key and role name are required.");
      if(roleKey==="admin"&&editingTemplateKey!=="admin")throw new Error("The reserved admin role cannot be created.");
      const payload={role_key:roleKey,label,description:$("#template-description").value.trim()||null,permissions:readPermissions($("#template-permission-editor")),is_system:templates.find(t=>t.role_key===roleKey)?.is_system||false,updated_by:A.state.session.user.id,updated_at:new Date().toISOString()};
      const result=editingTemplateKey?await A.client.from("lab_role_templates").update(payload).eq("role_key",editingTemplateKey):await A.client.from("lab_role_templates").insert(payload);
      if(result.error)throw result.error;
      editingTemplateKey=roleKey;await loadData();showTemplateEditor(templates.find(t=>t.role_key===roleKey));
      A.showNotice("Role template saved.");
    }catch(err){A.showNotice(err.message||"Could not save role template.","error");}
    finally{A.setBusy(button,false);}
  }
  async function deleteTemplate(){
    const t=templates.find(item=>item.role_key===editingTemplateKey);if(!t||t.is_system)return;
    if(profiles.some(p=>(p.custom_role||p.role)===t.role_key)){A.showNotice("This role is assigned to a user. Reassign those users before deleting it.","error");return;}
    if(!window.confirm("Delete role template '"+t.label+"'?"))return;
    const {error}=await A.client.from("lab_role_templates").delete().eq("role_key",t.role_key);
    if(error){A.showNotice(error.message,"error");return;}
    editingTemplateKey="";$("#template-editor").hidden=true;await loadData();A.showNotice("Role template deleted.");
  }
  function setTab(tab){
    const selected=["users","roles","permissions"].includes(tab)?tab:"users";
    for(const name of ["users","roles","permissions"]){const panel=$("#user-panel-"+name);if(panel)panel.hidden=name!==selected;}
    $$("[data-user-panel]").forEach(button=>button.classList.toggle("active",button.dataset.userPanel===selected));
    if(selected==="users"||selected==="roles")load();
    if(selected==="permissions"){const panel=$("#user-panel-permissions");if(panel)panel.hidden=false;}
  }
  async function load(){if(!can("users.manage")){A.showNotice("You do not have permission to manage users.","error");return;}try{await loadData();}catch(err){A.showNotice(err.message||"Could not load user management.","error");}}
  function init(){
    const formPermissions={
      "invoice-form":"invoice.create","group-form":"catalog.manage","subgroup-form":"catalog.manage","catalog-form":"catalog.manage",
      "result-form":"results.create","reagent-form":"reagents.manage","reagent-batch-form":"reagents.manage","reagent-recipe-form":"reagents.manage",
      "reagent-additional-usage-form":"reagents.manage","lab-report-form":"results.create","ultrasound-report-form":"ultrasound.manage",
      "expense-form":"expenses.manage","hr-employee-form":"hr.manage","hr-attendance-form":"hr.manage","hr-leave-form":"hr.manage","hr-payroll-form":"hr.manage",
      "directory-form":"directory.manage","pay-due-form":"payment.receive","invoice-settings-form":"settings.invoice.manage",
      "sonologist-settings-form":"settings.ultrasound.manage","report-layout-settings":"settings.configuration.manage","report-template-form":"settings.templates.manage"
    };
    Object.entries(formPermissions).forEach(([id,permission])=>{const form=$("#"+id);if(form)form.dataset.permission=permission;});
    const buttonPermissions={"print-invoice":"invoice.print","print-lab-report":"reports.print","print-hr-id-card":"hr.manage"};
    Object.entries(buttonPermissions).forEach(([id,permission])=>{const button=$("#"+id);if(button)button.dataset.permission=permission;});
    document.addEventListener("submit",event=>{
      const form=event.target instanceof HTMLFormElement?event.target:null;
      if(form?.dataset.permission&&!can(form.dataset.permission)){event.preventDefault();event.stopImmediatePropagation();A.showNotice("You do not have permission to perform this action.","error");}
    },true);
    document.addEventListener("click",event=>{
      const button=event.target instanceof Element?event.target.closest("[data-permission]"):null;
      if(button&&!can(button.dataset.permission)){event.preventDefault();event.stopImmediatePropagation();A.showNotice("You do not have permission to perform this action.","error");}
    },true);
    $("#close-verification-code")?.addEventListener("click",()=>$("#verification-code-dialog")?.close());
    $("#copy-verification-code")?.addEventListener("click",async()=>{try{await navigator.clipboard.writeText($("#generated-verification-code").textContent);A.showNotice("Verification code copied.");}catch(_){A.showNotice("Copy is unavailable. Select the code and copy it manually.","error");}});
    $("#user-access-form")?.addEventListener("submit",saveUser);
    $("#role-template-form")?.addEventListener("submit",saveTemplate);
    $("#new-role-template")?.addEventListener("click",()=>showTemplateEditor(null));
    $("#cancel-user-editor")?.addEventListener("click",()=>$("#user-editor").hidden=true);
    $("#cancel-template-editor")?.addEventListener("click",()=>$("#template-editor").hidden=true);
    $("#template-delete")?.addEventListener("click",deleteTemplate);
    $("#refresh-user-management")?.addEventListener("click",load);
    $("#user-custom-permissions")?.addEventListener("change",e=>{const panel=$("#user-permission-editor");panel.hidden=!e.target.checked;if(e.target.checked&& !panel.children.length){const role=templates.find(t=>t.role_key===$("#user-role-template").value);panel.innerHTML=permissionCheckboxes(role?.permissions||{},"user-");syncGroupChecks(panel);}});
    $("#user-role-template")?.addEventListener("change",e=>{if(!$("#user-custom-permissions").checked){const role=templates.find(t=>t.role_key===e.target.value);$("#user-permission-editor").innerHTML=permissionCheckboxes(role?.permissions||{},"user-");}});
    document.addEventListener("change",e=>{
      const target=e.target;if(!(target instanceof HTMLInputElement))return;
      if(target.matches("[data-check-group]")){const fieldset=target.closest("fieldset");$$("[data-permission-key]",fieldset).forEach(c=>c.checked=target.checked);target.indeterminate=false;}
      if(target.matches("[data-permission-key]"))syncGroupChecks(target.closest(".permission-editor")||target.closest("fieldset")?.parentElement||document);
    });
    document.addEventListener("click",e=>{
      const codeButton=e.target.closest("[data-generate-code]");if(codeButton){generateVerificationCode(codeButton.dataset.generateCode);return;}
      const userButton=e.target.closest("[data-edit-user]");if(userButton){const user=profiles.find(p=>p.id===userButton.dataset.editUser);if(user)showUserEditor(user);return;}
      const roleButton=e.target.closest("[data-edit-template]");if(roleButton){const template=templates.find(t=>t.role_key===roleButton.dataset.editTemplate);if(template)showTemplateEditor(template);}
    });
    $("#user-permission-editor")?.classList.add("permission-editor");
    $("#template-permission-editor")?.classList.add("permission-editor");
    $$("[data-user-panel]").forEach(button=>button.addEventListener("click",()=>setTab(button.dataset.userPanel)));
    $("#user-management-submenu")?.addEventListener("click",e=>{const item=e.target.closest("[data-user-tab]");if(item)setTab(item.dataset.userTab);});
  }
  A.register("users",{init,load,setTab,loadPermissions:()=>A.loadPermissions(),can});
})();