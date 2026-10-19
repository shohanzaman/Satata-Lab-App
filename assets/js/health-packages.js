(() => {
  "use strict";
  const A=window.Satata,{ $,esc,money,state,client,showNotice,requireClient }=A;
  let catalog=[],packages=[],editingId=null,chosen=new Set();
  const priceOf=p=>Number(p.package_price||0);
  async function load(){
    requireClient();
    const [catRes,pkgRes]=await Promise.all([
      client.from("test_catalog").select("id,name,code,price,department,service_type,active").eq("active",true).order("name"),
      client.from("health_packages").select("id,name,code,package_price,active,notes,updated_at").order("name")
    ]);
    if(catRes.error)throw catRes.error;if(pkgRes.error)throw pkgRes.error;
    catalog=catRes.data||[];packages=pkgRes.data||[];
    render();
  }
  function render(){
    const root=$("#health-package-list");if(!root)return;
    root.innerHTML=packages.length?'<div class="table-wrap"><table><thead><tr><th>Package</th><th>Tests</th><th>Catalog Total</th><th>Package Price</th><th>Status</th><th>Actions</th></tr></thead><tbody>'+packages.map(p=>{
      const rows=p._tests||[];return '<tr><td><b>'+esc(p.name)+'</b><div class="muted">'+esc(p.code||"")+'</div></td><td>'+esc(String(p.test_count??"—"))+'</td><td>'+money(p.catalog_total||0)+'</td><td><b>'+money(priceOf(p))+'</b></td><td><span class="pill">'+(p.active?"Active":"Inactive")+'</span></td><td><button class="btn btn-secondary btn-small" data-package-edit="'+esc(p.id)+'">Edit</button> <button class="btn btn-secondary btn-small" data-package-toggle="'+esc(p.id)+'">'+(p.active?"Deactivate":"Activate")+'</button></td></tr>'
    }).join("")+'</tbody></table></div>':'<div class="empty-state">No health packages yet. Create your first package below.</div>';
  }
  function updateCalculation(){
    const total=catalog.filter(t=>chosen.has(t.id)).reduce((s,t)=>s+Number(t.price||0),0);
    const price=Math.max(0,Number($("#hp-price")?.value)||0);
    const discount=Math.max(0,total-price);
    if($("#hp-catalog-total"))$("#hp-catalog-total").textContent=money(total);
    if($("#hp-discount"))$("#hp-discount").textContent=money(discount);
    if($("#hp-final-total"))$("#hp-final-total").textContent=money(price);
  }
  function renderChooser(){
    const q=String($("#hp-test-search")?.value||"").trim().toLowerCase();
    const root=$("#hp-test-choices");if(!root)return;
    const rows=catalog.filter(t=>!q||[t.name,t.code,t.department].some(v=>String(v||"").toLowerCase().includes(q)));
    root.innerHTML=rows.map(t=>'<label class="hp-test-choice"><input type="checkbox" data-hp-test="'+esc(t.id)+'" '+(chosen.has(t.id)?"checked":"")+'> <span>'+esc(t.name)+' <small>'+esc(t.code||t.department||"")+'</small></span><b>'+money(t.price)+'</b></label>').join("")||'<div class="empty-state">No tests match your search.</div>';
    updateCalculation();
  }
  function resetForm(){editingId=null;chosen.clear();$("#health-package-form")?.reset();$("#hp-id").value="";$("#hp-active").checked=true;$("#hp-test-search").value="";renderChooser();$("#hp-save").textContent="Save Package";$("#hp-cancel").hidden=true;}
  async function edit(id){
    const p=packages.find(x=>x.id===id);if(!p)return;
    const {data,error}=await client.from("health_package_tests").select("test_id,quantity,catalog_price_snapshot").eq("package_id",id).order("sort_order");
    if(error)throw error;
    editingId=id;chosen=new Set((data||[]).map(x=>x.test_id));
    $("#hp-id").value=id;$("#hp-name").value=p.name;$("#hp-code").value=p.code||"";$("#hp-price").value=priceOf(p);$("#hp-notes").value=p.notes||"";$("#hp-active").checked=!!p.active;
    renderChooser();$("#hp-save").textContent="Update Package";$("#hp-cancel").hidden=false;
    $("#health-package-form").scrollIntoView({behavior:"smooth",block:"start"});
  }
  async function save(e){
    e.preventDefault();try{
      requireClient();const name=$("#hp-name").value.trim(),code=$("#hp-code").value.trim().toUpperCase()||null,price=Number($("#hp-price").value);
      if(!name)throw new Error("Enter a package name.");if(!chosen.size)throw new Error("Select at least one test.");if(!Number.isFinite(price)||price<0)throw new Error("Enter a valid package price.");
      const chosenRows=catalog.filter(t=>chosen.has(t.id)),catalogTotal=chosenRows.reduce((s,t)=>s+Number(t.price||0),0);
      if(price>catalogTotal)showNotice("Package price is higher than the selected tests' catalog total. Check before saving.","info");
      const payload={name,code,package_price:Math.round(price),active:$("#hp-active").checked,notes:$("#hp-notes").value.trim()||null,updated_at:new Date().toISOString()};
      let id=editingId;
      if(id){const {error}=await client.from("health_packages").update(payload).eq("id",id);if(error)throw error;const del=await client.from("health_package_tests").delete().eq("package_id",id);if(del.error)throw del.error;}
      else{const {data,error}=await client.from("health_packages").insert(payload).select("id").single();if(error)throw error;id=data.id;}
      const links=chosenRows.map((t,i)=>({package_id:id,test_id:t.id,quantity:1,catalog_price_snapshot:Number(t.price||0),sort_order:i}));
      const ins=await client.from("health_package_tests").insert(links);if(ins.error)throw ins.error;
      showNotice("Health package saved. Catalog total: "+money(catalogTotal)+"; package price: "+money(price)+".");
      resetForm();await load();
    }catch(err){showNotice(err.message||"Could not save health package.","error")}
  }
  async function toggle(id){try{requireClient();const p=packages.find(x=>x.id===id);if(!p)return;const {error}=await client.from("health_packages").update({active:!p.active,updated_at:new Date().toISOString()}).eq("id",id);if(error)throw error;await load();showNotice("Package status updated.");}catch(e){showNotice(e.message||"Could not update package.","error")}}
  function init(){
    $("#health-package-form")?.addEventListener("submit",save);
    $("#hp-test-search")?.addEventListener("input",renderChooser);
    $("#hp-price")?.addEventListener("input",updateCalculation);
    $("#hp-test-choices")?.addEventListener("change",e=>{const cb=e.target.closest("[data-hp-test]");if(!cb)return;cb.checked?chosen.add(cb.dataset.hpTest):chosen.delete(cb.dataset.hpTest);updateCalculation()});
    $("#health-package-list")?.addEventListener("click",e=>{const editBtn=e.target.closest("[data-package-edit]"),toggleBtn=e.target.closest("[data-package-toggle]");if(editBtn)edit(editBtn.dataset.packageEdit).catch(err=>showNotice(err.message,"error"));if(toggleBtn)toggle(toggleBtn.dataset.packageToggle)});
    $("#hp-cancel")?.addEventListener("click",resetForm);
    $("#refresh-health-packages")?.addEventListener("click",()=>load().catch(err=>showNotice(err.message||"Could not load packages.","error")));
    $("#hp-test-choices")&&(renderChooser());
    A.register("healthPackages",{init,load,render});
  }
  if(document.readyState==="loading")document.addEventListener("DOMContentLoaded",init,{once:true});else init();
})();