(() => {
  "use strict";
  const A=window.Satata,{ $,esc,money,state,client,showNotice,setBusy,requireClient }=A;
  let reagents=[],batches=[],recipes=[],tests=[],movements=[],bloodInvoiceItems=[];
  const unitLabel=u=>({piece:"piece",microliter:"mL",drop:"drop"}[u]||u||"—");
  const toStoredQty=(n,u)=>Number(n||0)*(u==="microliter"?1000:1);
  const fromStoredQty=(n,u)=>Number(n||0)/(u==="microliter"?1000:1);
  const qtyLabel=(n,u)=>fmtQty(fromStoredQty(n,u))+" "+unitLabel(u);
  const todayISO=()=>new Date().toISOString().slice(0,10);
  const daysUntil=date=>date?Math.ceil((new Date(date+"T00:00:00")-new Date(todayISO()+"T00:00:00"))/86400000):null;
  const fmtQty=n=>Number(n||0).toLocaleString("en-US",{maximumFractionDigits:3});
  const batchCostPerUnit=b=>Number(b.quantity_received)>0?Number(b.purchase_cost||0)/Number(b.quantity_received):0;
  const deptLabel=d=>({blood:"Haematology",biochemistry:"Biochemistry",serology:"Serology",hormone:"Hormone",other:"Other"}[d]||d||"—");
  const groupLabel=g=>({liquid:"Liquid Reagent",kits:"Test Kit",devices:"Rapid Device",strips:"Strip",blood:"Blood Consumable",urine:"Urine Consumable",other:"Other"}[g]||g||"—");
  const totalFor=id=>batches.filter(b=>b.reagent_id===id).reduce((n,b)=>n+Number(b.quantity_remaining||0),0);
  const availableFor=id=>batches.filter(b=>b.reagent_id===id&&(!b.expiry_date||b.expiry_date>=new Date().toISOString().slice(0,10))).reduce((n,b)=>n+Number(b.quantity_remaining||0),0);
  const reagentById=id=>reagents.find(r=>r.id===id)||{};
  const testById=id=>tests.find(t=>t.id===id)||{};
  function renderSelectors(){
    const batch=$("#batch-reagent"),recipeReagent=$("#recipe-reagent"),recipeTest=$("#recipe-test"),additional=$("#additional-usage-reagent");
    batch.innerHTML='<option value="">Select reagent</option>'+reagents.filter(r=>r.active).map(r=>'<option value="'+esc(r.id)+'">'+esc(r.name)+' · '+esc(unitLabel(r.unit))+'</option>').join("");
    recipeReagent.innerHTML='<option value="">Select reagent</option>'+reagents.filter(r=>r.active).map(r=>'<option value="'+esc(r.id)+'">'+esc(r.name)+' · '+esc(deptLabel(r.department))+' · '+esc(unitLabel(r.unit))+'</option>').join("");
    recipeTest.innerHTML='<option value="">Select diagnostic test</option>'+tests.filter(t=>t.active&&t.service_type==="lab_test").map(t=>'<option value="'+esc(t.id)+'">'+esc(t.name)+' · '+esc(deptLabel(t.department))+'</option>').join("");if(additional)additional.innerHTML='<option value="">Select reagent</option>'+reagents.filter(r=>r.active).map(r=>'<option value="'+esc(r.id)+'">'+esc(r.name)+' · '+esc(unitLabel(r.unit))+'</option>').join("");
  }
  function remainingTestsFor(reagent){
    const usable=availableFor(reagent.id);
    const applicable=recipes.filter(x=>x.active&&x.reagent_id===reagent.id&&Number(x.quantity_per_test)>0&&testById(x.test_id)?.active!==false);
    if(applicable.length){
      const possible=applicable.map(x=>Math.floor((usable+1e-9)/Number(x.quantity_per_test)));
      return {value:Math.min(...possible),label:fmtQty(Math.min(...possible))};
    }
    // Syringes are consumed once per qualifying blood invoice, not once per test parameter.
    if(/syringe/i.test(reagent.name||"")&&reagent.unit==="piece")return {value:Math.floor(usable+1e-9),label:fmtQty(Math.floor(usable+1e-9))+" invoices"};
    return {value:null,label:"Recipe not set"};
  }
  function renderStock(){
    const expiringBatches=batches.filter(b=>Number(b.quantity_remaining)>0&&b.expiry_date&&daysUntil(b.expiry_date)<=30);
    const alerts=expiringBatches.map(b=>{const d=daysUntil(b.expiry_date),r=reagentById(b.reagent_id);return '<li><b>'+esc(r.name||"Reagent")+'</b> · Batch '+esc(b.batch_no)+' · '+(d<0?'Expired '+Math.abs(d)+' day(s) ago':d===0?'Expires today':'Expires in '+d+' day(s)')+' ('+esc(b.expiry_date)+')</li>';});
    const stock=reagents.map(r=>{const total=totalFor(r.id),available=availableFor(r.id),low=available<=Number(r.low_stock_threshold||0),expiring=batches.some(b=>b.reagent_id===r.id&&Number(b.quantity_remaining)>0&&b.expiry_date&&daysUntil(b.expiry_date)<=30);return {...r,total,available,low,expiring,status:low?'Low stock':expiring?'Expiry alert':'In stock'};});
    const q=String($("#reagent-stock-search")?.value||"").trim().toLocaleLowerCase();
    const summary=$("#reagent-stock-summary");
    if(summary)summary.innerHTML='<div class="reagent-stock-stat"><span>Inventory Items</span><b>'+fmtQty(reagents.length)+'</b></div><div class="reagent-stock-stat"><span>Low Stock Items</span><b>'+fmtQty(stock.filter(r=>r.low).length)+'</b></div><div class="reagent-stock-stat"><span>Expiring Batches · 30 days</span><b>'+fmtQty(expiringBatches.length)+'</b></div>';
    const filtered=stock.filter(r=>(r.name+" "+groupLabel(r.main_group)+" "+deptLabel(r.department)+" "+(r.notes||"")).toLocaleLowerCase().includes(q));
    const groupOrder=["blood","urine","liquid","kits","devices","strips","other"];
    const grouped={};
    filtered.forEach(r=>{const key=groupOrder.includes(r.main_group)?r.main_group:"other";(grouped[key]||(grouped[key]=[])).push(r);});
    const groupDescriptions={blood:"Tubes, syringes and blood collection consumables",urine:"Urine pots and urine collection consumables",liquid:"Liquid reagents tracked by mL or drops",kits:"Reagent kits and hormone test kits",devices:"Rapid diagnostic devices",strips:"Rapid strips and urine strips",other:"Other inventory items"};
    const groupHtml=groupOrder.filter(key=>grouped[key]?.length).map(key=>{
      const groupCards=grouped[key].map(r=>{const remaining=remainingTestsFor(r);return '<article class="reagent-item-card '+(r.low?'is-low-stock':r.expiring?'is-expiring':'')+'"><div class="reagent-item-card-top"><span class="reagent-group-chip group-'+esc(r.main_group)+'">'+esc(groupLabel(r.main_group))+'</span><span class="pill '+(r.low?'warning':r.expiring?'info':'success')+'">'+esc(r.status)+'</span></div><div class="reagent-card-title-row"><h4>'+esc(r.name)+'</h4><div class="remaining-tests-badge" title="Estimated number of tests possible from usable, non-expired stock"><small>Remaining tests</small><strong>'+esc(remaining.label)+'</strong></div></div><p class="reagent-item-department">'+esc(deptLabel(r.department))+' · '+esc(unitLabel(r.unit))+'</p><div class="reagent-card-actions"><button type="button" class="btn btn-secondary btn-small reagent-details-toggle" aria-expanded="false" aria-controls="reagent-detail-'+esc(r.id)+'" data-reagent-details="'+esc(r.id)+'">Details +</button>'+(isInventoryAdmin()?'<button type="button" class="btn btn-secondary btn-small" data-edit-reagent-threshold="'+esc(r.id)+'">Edit</button>':'')+'</div><div class="reagent-item-details" id="reagent-detail-'+esc(r.id)+'" hidden><div class="reagent-item-balance"><div><small>Current stock</small><strong>'+esc(fmtQty(fromStoredQty(r.total,r.unit)))+' <em>'+esc(unitLabel(r.unit))+'</em></strong></div><div><small>Usable stock</small><strong>'+esc(fmtQty(fromStoredQty(r.available,r.unit)))+' <em>'+esc(unitLabel(r.unit))+'</em></strong></div></div><div class="reagent-item-card-foot"><span>Low-stock level</span><b>'+esc(fmtQty(fromStoredQty(r.low_stock_threshold,r.unit)))+' '+esc(unitLabel(r.unit))+'</b></div>'+(r.notes?'<p class="reagent-item-notes">'+esc(r.notes)+'</p>':'')+'</div></article>';}).join("");
      return '<section class="reagent-group-section"><div class="reagent-group-heading"><div><h4>'+esc(groupLabel(key))+'</h4><p>'+esc(groupDescriptions[key]||"Inventory items")+'</p></div><span class="reagent-group-count">'+grouped[key].length+' items</span></div><div class="reagent-item-card-grid">'+groupCards+'</div></section>';
    }).join("");
    const alertHtml=alerts.length?'<div class="notice '+(expiringBatches.some(b=>daysUntil(b.expiry_date)<0)?'error':'info')+'"><b>Expiry alerts · 30-day window</b><ul>'+alerts.slice(0,8).join("")+(alerts.length>8?'<li>+'+(alerts.length-8)+' more expiring batches. Open Reagents &amp; Batches for the full register.</li>':'')+'</ul></div>':'';
    $("#reagent-stock-table").innerHTML=alertHtml+(groupHtml||'<div class="empty-state">'+(q?'No inventory items match your search.':'No inventory items yet. Add your first item under Reagents & Batches.')+'</div>');
    renderBatchCosts();
  }
  function isInventoryAdmin(){return state.profile?.role==="admin"&&!state.profile?.custom_role;}
  async function editReagentThreshold(id){
    if(!isInventoryAdmin()){showNotice("Only an administrator can edit inventory settings.","error");return;}
    const r=reagents.find(x=>x.id===id);if(!r)return;
    const current=fromStoredQty(r.low_stock_threshold,r.unit);
    const raw=window.prompt("Low-stock alert threshold ("+unitLabel(r.unit)+")",String(current));
    if(raw===null)return;
    const value=Number(raw);
    if(!Number.isFinite(value)||value<0){showNotice("Enter a valid threshold of zero or greater.","error");return;}
    try{requireClient();const q=await client.from("reagents").update({low_stock_threshold:toStoredQty(value,r.unit)}).eq("id",id);if(q.error)throw q.error;await load();showNotice("Low-stock alert threshold updated. Stock quantity and ledger were not changed.");}
    catch(err){showNotice(err.message||"Could not update low-stock threshold.","error");}
  }
  async function editBatch(id){
    if(!isInventoryAdmin()){showNotice("Only an administrator can edit inventory batches.","error");return;}
    const b=batches.find(x=>x.id===id);if(!b)return;
    const reagent=reagentById(b.reagent_id);
    const batchNo=window.prompt("Batch / Lot Number",b.batch_no||"");if(batchNo===null)return;
    const receivedDate=window.prompt("Received Date (YYYY-MM-DD)",b.received_date||"");if(receivedDate===null)return;
    const expiryDate=window.prompt("Expiry Date (YYYY-MM-DD; leave blank if none)",b.expiry_date||"");if(expiryDate===null)return;
    const costText=window.prompt("Total Purchase Cost (৳)",String(b.purchase_cost??0));if(costText===null)return;
    const supplier=window.prompt("Supplier",b.supplier||"");if(supplier===null)return;
    const notes=window.prompt("Batch Notes",b.notes||"");if(notes===null)return;
    const cost=Number(costText),expiry=expiryDate.trim()||null;
    if(!batchNo.trim())throw new Error("Batch number cannot be empty.");
    if(!Number.isFinite(cost)||cost<0)throw new Error("Purchase cost must be zero or greater.");
    if(!/^\\d{4}-\\d{2}-\\d{2}$/.test(receivedDate)||Number.isNaN(Date.parse(receivedDate)))throw new Error("Enter received date as YYYY-MM-DD.");
    if(expiry&&(!/^\\d{4}-\\d{2}-\\d{2}$/.test(expiry)||Number.isNaN(Date.parse(expiry))))throw new Error("Enter expiry date as YYYY-MM-DD or leave it blank.");
    if(expiry&&expiry<receivedDate)throw new Error("Expiry date cannot be before received date.");
    try{
      requireClient();
      const q=await client.from("reagent_batches").update({batch_no:batchNo.trim(),received_date:receivedDate,expiry_date:expiry,purchase_cost:cost,supplier:supplier.trim()||null,notes:notes.trim()||null}).eq("id",id);
      if(q.error)throw q.error;
      await load();showNotice("Batch details updated. Quantity and stock ledger were not changed.");
    }catch(err){showNotice(err.message||"Could not edit batch.","error");}
  }
  async function deleteBatch(id){
    if(!isInventoryAdmin()){showNotice("Only an administrator can delete inventory batches.","error");return;}
    const b=batches.find(x=>x.id===id);if(!b)return;
    if(!window.confirm("Delete batch "+(b.batch_no||"")+"? This is allowed only if no stock movement references this batch. This cannot be undone."))return;
    try{
      requireClient();
      const q=await client.from("reagent_stock_movements").select("id").eq("batch_id",id).limit(1);
      if(q.error)throw q.error;
      if((q.data||[]).length)throw new Error("This batch has stock movements. It cannot be deleted because that would break the audit trail. Correct the batch details instead.");
      if(Math.abs(Number(b.quantity_received||0)-Number(b.quantity_remaining||0))>0.000001)throw new Error("Received and remaining quantities do not match. This batch cannot be deleted safely.");
      const d=await client.from("reagent_batches").delete().eq("id",id);
      if(d.error)throw d.error;
      await load();showNotice("Unused batch deleted.");
    }catch(err){showNotice(err.message||"Could not delete batch.","error");}
  }
  function renderBatchCosts(){
    const rows=batches.filter(b=>Number(b.quantity_received)>0).slice(0,100).map(b=>{
      const r=reagentById(b.reagent_id),d=daysUntil(b.expiry_date),status=!b.expiry_date?'No expiry date':d<0?'Expired':d<=30?'Expiry alert':'OK';
      const admin=isInventoryAdmin();
      return '<tr><td>'+esc(r.name||"Reagent")+'</td><td>'+esc(b.batch_no)+'</td><td>'+esc(fmtQty(fromStoredQty(b.quantity_received,r.unit)))+' '+esc(unitLabel(r.unit))+'</td><td>৳ '+esc(Number(b.purchase_cost||0).toFixed(2))+'</td><td>৳ '+esc((batchCostPerUnit(b)*(r.unit==="microliter"?1000:1)).toFixed(4))+' / '+esc(unitLabel(r.unit))+'</td><td>'+esc(b.expiry_date||"—")+'</td><td>'+esc(status)+'</td><td>'+(admin?'<div class="inventory-row-actions"><button type="button" class="btn btn-secondary btn-small" data-edit-batch="'+esc(b.id)+'">Edit</button><button type="button" class="btn btn-danger btn-small" data-delete-batch="'+esc(b.id)+'">Delete</button></div>':'<span class="helper">Admin only</span>')+'</td></tr>';
    }).join("");
    const el=$("#reagent-batch-cost-table");if(el)el.innerHTML=rows?'<table class="data-table"><thead><tr><th>Reagent</th><th>Batch</th><th>Received</th><th>Purchase Total</th><th>Cost per unit (calculated)</th><th>Expiry</th><th>Status</th><th>Admin Actions</th></tr></thead><tbody>'+rows+'</tbody></table>':'<div class="empty-state">No received batches yet.</div>';
  }
  function reagentCostPerUnit(reagentId){
    const bs=batches.filter(b=>b.reagent_id===reagentId&&Number(b.quantity_received)>0);
    const qty=bs.reduce((n,b)=>n+Number(b.quantity_received),0);
    return qty>0?bs.reduce((n,b)=>n+Number(b.purchase_cost||0),0)/qty:0;
  }
  function renderRecipes(){
    const list=$("#reagent-recipes-table"),toggle=$("#toggle-reagent-recipes"),count=$("#reagent-recipe-count");
    if(count)count.textContent=recipes.length+" consumption recipe"+(recipes.length===1?"":"s");
    const rows=recipes.map(r=>{
      const t=testById(r.test_id),g=reagentById(r.reagent_id),use=Number(r.quantity_per_test)||0;
      const unitCost=reagentCostPerUnit(r.reagent_id),cost=unitCost*use,available=availableFor(r.reagent_id);
      const possible=use>0?Math.floor((available+1e-9)/use):0,stockQty=fromStoredQty(available,g.unit),useQty=fromStoredQty(use,g.unit);
      const percent=available>0&&use>0?Math.min(100,Math.max(0,possible*use/available*100)):0;
      return '<article class="reagent-recipe-card '+(!r.active?'is-inactive':'')+'"><div class="recipe-card-top"><div><span class="recipe-card-kicker">'+esc(deptLabel(t.department))+'</span><h4>'+esc(t.name||"Unknown test")+'</h4></div><span class="recipe-status '+(r.active?'active':'inactive')+'">'+(r.active?'Active':'Inactive')+'</span></div><div class="recipe-reagent-name"><span class="recipe-flask">⚗</span><div><small>Reagent</small><b>'+esc(g.name||"Unknown reagent")+'</b></div></div><div class="recipe-metrics"><div><small>Per test</small><strong>'+esc(fmtQty(useQty))+' <small>'+esc(unitLabel(g.unit))+'</small></strong></div><div><small>Usable stock</small><strong>'+esc(fmtQty(stockQty))+' <small>'+esc(unitLabel(g.unit))+'</small></strong></div><div><small>Tests possible</small><strong class="recipe-test-count">'+esc(fmtQty(possible))+'</strong></div></div><div class="recipe-progress"><span style="width:'+percent+'%"></span></div><div class="recipe-card-bottom"><span>Est. reagent cost / test <b>৳ '+esc(cost.toFixed(2))+'</b></span><button class="btn btn-secondary btn-small" type="button" data-disable-recipe="'+esc(r.id)+'" '+(!r.active?'disabled':'')+'>'+(r.active?'Disable':'Disabled')+'</button></div>'+(r.notes?'<p class="recipe-note">'+esc(r.notes)+'</p>':'')+'</article>';
    }).join("");
    list.innerHTML=rows||'<div class="empty-state">No consumption recipes configured yet. Select a test and reagent above to create the first recipe card.</div>';
    const expanded=toggle?.getAttribute("aria-expanded")==="true";
    list.hidden=!expanded;
    if(toggle){toggle.hidden=recipes.length===0;toggle.textContent=expanded?"Hide recipes":"Show recipes";toggle.setAttribute("aria-expanded",String(expanded));}
  }
  function renderMovements(){
    const rows=movements.map(m=>{const r=reagentById(m.reagent_id);return '<tr><td>'+esc(new Date(m.created_at).toLocaleString("en-GB"))+'</td><td>'+esc(r.name||"Reagent")+'</td><td>'+esc(m.movement_type)+'</td><td>'+esc(fmtQty(fromStoredQty(m.quantity_delta,m.unit)))+' '+esc(unitLabel(m.unit))+'</td><td>'+esc(m.batch_id?batches.find(b=>b.id===m.batch_id)?.batch_no||"—":"—")+'</td><td>'+esc(m.note||"")+'</td></tr>'}).join("");
    $("#reagent-movements-table").innerHTML=rows?'<table class="data-table"><thead><tr><th>Date</th><th>Reagent</th><th>Movement</th><th>Quantity</th><th>Batch</th><th>Reference / Note</th></tr></thead><tbody>'+rows+'</tbody></table>':'<div class="empty-state">No stock movements recorded.</div>';
  }
  async function load(){
    if(!client||!state.session)return;
    try{
      requireClient();
      const qs=await Promise.all([
        client.from("reagents").select("id,name,main_group,department,unit,low_stock_threshold,active,notes,created_at").order("name"),
        client.from("reagent_batches").select("id,reagent_id,batch_no,received_date,expiry_date,quantity_received,quantity_remaining,purchase_cost,supplier,created_at").order("expiry_date",{ascending:true}),
        client.from("reagent_test_recipes").select("id,test_id,reagent_id,quantity_per_test,active,notes").order("created_at",{ascending:false}),
        client.from("test_catalog").select("id,name,code,department,service_type,active").eq("active",true).order("name"),
        client.from("reagent_stock_movements").select("id,reagent_id,batch_id,movement_type,quantity_delta,unit,reference_table,reference_id,note,created_at").order("created_at",{ascending:false}).limit(200),
        client.from("invoice_items").select("invoice_id,department,service_type,category").eq("department","blood").limit(10000)
      ]);
      for(const q of qs)if(q.error)throw q.error;
      [reagents,batches,recipes,tests,movements,bloodInvoiceItems]=qs.map(q=>q.data||[]);
      renderSelectors();renderStock();renderRecipes();renderMovements();await loadHistory();
    }catch(err){
      const msg=err.message||"Could not load reagent inventory.";
      ["#reagent-stock-table","#reagent-recipes-table","#reagent-movements-table"].forEach(sel=>$(sel).innerHTML='<div class="empty-state">Inventory is not ready: '+esc(msg)+'. Run the reagent migration once, then refresh.</div>');
      showNotice(msg,"error");
    }
  }
  async function saveReagent(e){
    e.preventDefault();const form=e.currentTarget,btn=$("#save-reagent");
    try{
      requireClient();const f=new FormData(form),main_group=String(f.get("main_group")||"reagents"),department=String(f.get("department")),unit=String(f.get("unit"));
      const allowedUnits=["piece","microliter","drop"];
      if(!allowedUnits.includes(unit))throw new Error("Choose Piece / Kit, Milliliter (mL), or Drop as the stock unit.");
      const name=A.capitalizeWords(String(f.get("name")||"").trim());if(!name)throw new Error("Reagent name is required.");
      const groupUnitRules={liquid:["microliter","drop"],kits:["piece"],devices:["piece"],strips:["piece"],blood:["piece"],urine:["piece"]};if(groupUnitRules[main_group]&&!groupUnitRules[main_group].includes(unit))throw new Error("The selected Main Group and Stock Unit do not match. Check the entry preview before saving.");
      if(name.toLowerCase()==="syringe"&&(main_group!=="blood"||unit!=="piece"))throw new Error("Syringe must be Blood Consumables and Piece / Kit.");
      setBusy(btn,true,"Saving…");
      const q=await client.from("reagents").insert({user_id:state.session.user.id,name,main_group,department,unit,low_stock_threshold:toStoredQty(Number(f.get("low_stock_threshold")||0),unit),notes:String(f.get("notes")||"").trim()||null,active:true});
      if(q.error)throw q.error;form.reset();form.elements.low_stock_threshold.value="0";await load();showNotice("Reagent added.");
    }catch(err){showNotice(err.message||"Could not save reagent.","error")}finally{setBusy(btn,false)}
  }
  async function receiveBatch(e){
    e.preventDefault();const form=e.currentTarget,btn=$("#save-reagent-batch");
    try{
      requireClient();const f=new FormData(form),reagentId=String(f.get("reagent_id")||"");if(!reagentById(reagentId).id)throw new Error("Select a valid reagent.");
      const quantity=Number(f.get("quantity_received")),cost=Number(f.get("purchase_cost")||0);if(!Number.isFinite(quantity)||quantity<=0)throw new Error("Quantity must be greater than zero.");if(!Number.isFinite(cost)||cost<0)throw new Error("Purchase cost cannot be negative.");if(!Number.isFinite(cost)||cost<0)throw new Error("Purchase cost cannot be negative.");
      const expiry=String(f.get("expiry_date")||"")||null;if(expiry&&expiry<String(f.get("received_date")||new Date().toISOString().slice(0,10)))throw new Error("Expiry date cannot be earlier than received date.");
      setBusy(btn,true,"Receiving stock…");
      const q=await client.rpc("receive_reagent_batch",{p_reagent_id:reagentId,p_batch_no:String(f.get("batch_no")||"").trim(),p_received_date:String(f.get("received_date")||"")||null,p_expiry_date:expiry,p_quantity:toStoredQty(quantity,reagentById(reagentId).unit),p_purchase_cost:cost,p_supplier:String(f.get("supplier")||"").trim()||null,p_notes:String(f.get("notes")||"").trim()||null});
      if(q.error)throw q.error;form.reset();form.elements.received_date.value=new Date().toISOString().slice(0,10);form.elements.purchase_cost.value="0";await load();showNotice("Stock batch received and movement ledger updated.");
    }catch(err){showNotice(err.message||"Could not receive stock.","error")}finally{setBusy(btn,false)}
  }
  async function saveRecipe(e){
    e.preventDefault();const form=e.currentTarget,btn=$("#save-reagent-recipe");
    try{
      requireClient();const f=new FormData(form),testId=String(f.get("test_id")||""),reagentId=String(f.get("reagent_id")||""),quantity=Number(f.get("quantity_per_test"));
      const test=testById(testId),reagent=reagentById(reagentId);if(!test.id||!reagent.id)throw new Error("Select both a test and reagent.");
      if(reagent.department!=="other"&&test.department!==reagent.department)throw new Error("Test and reagent departments must match. Set the reagent department to Other if the item is shared across departments.");
      if(!Number.isFinite(quantity)||quantity<=0)throw new Error("Usage quantity must be greater than zero.");
      setBusy(btn,true,"Saving recipe…");
      const q=await client.from("reagent_test_recipes").upsert({user_id:state.session.user.id,test_id:testId,reagent_id:reagentId,quantity_per_test:toStoredQty(quantity,reagent.unit),active:true,notes:String(f.get("notes")||"").trim()||null},{onConflict:"user_id,test_id,reagent_id"});
      if(q.error)throw q.error;form.reset();await load();showNotice("Recipe saved. Stock will be deducted when this test is invoiced; result entry will not deduct it again.");
    }catch(err){showNotice(err.message||"Could not save recipe.","error")}finally{setBusy(btn,false)}
  }
  async function disableRecipe(id){
    try{requireClient();const r=recipes.find(x=>x.id===id);if(!r)return;if(!confirm("Disable this consumption recipe? Historical stock movements will remain unchanged."))return;const q=await client.from("reagent_test_recipes").update({active:false}).eq("id",id);if(q.error)throw q.error;await load();showNotice("Recipe disabled; stock history retained.")}catch(err){showNotice(err.message||"Could not disable recipe.","error")}
  }
  
  async function saveAdditionalUsage(e){
    e.preventDefault();const form=e.currentTarget,btn=$("#save-additional-usage");
    try{
      requireClient();const f=new FormData(form),testName=String(f.get("test_name")||"").trim(),reagentId=String(f.get("reagent_id")||""),quantity=Number(f.get("quantity")),override=$("#additional-usage-override").checked;
      if(!testName||!reagentId||!Number.isFinite(quantity)||quantity<=0)throw new Error("Enter test name, reagent and a positive quantity.");
      setBusy(btn,true,"Recording usage…");
      const q=await client.rpc("record_reagent_additional_usage",{p_usage_date:String(f.get("usage_date")||new Date().toISOString().slice(0,10)),p_test_name:testName,p_patient_or_reference:String(f.get("patient_or_reference")||"").trim()||null,p_reagent_id:reagentId,p_quantity:toStoredQty(quantity,reagentById(reagentId).unit),p_stock_override:override,p_notes:String(f.get("notes")||"").trim()||null});
      if(q.error){if(/LOW STOCK|needs .* more unit/i.test(q.error.message||""))$("#additional-usage-override-wrap").hidden=false;throw q.error;}
      form.reset();form.elements.usage_date.value=new Date().toISOString().slice(0,10);$("#additional-usage-override-wrap").hidden=true;$("#additional-usage-override").checked=false;await load();showNotice("Additional/outside test usage recorded and stock ledger updated.");
    }catch(err){showNotice(err.message||"Could not record additional usage.","error")}finally{setBusy(btn,false)}
  }
  async function loadHistory(){
    if(!client||!state.session)return;
    const from=$("#reagent-history-from").value,to=$("#reagent-history-to").value,search=($("#reagent-history-search").value||"").trim().toLowerCase();
    try{
      const [u,m]=await Promise.all([
        client.from("reagent_additional_usage").select("id,usage_date,test_name,patient_or_reference,reagent_id,quantity,unit,stock_override,notes,created_at").order("usage_date",{ascending:false}).limit(500),
        client.from("reagent_stock_movements").select("id,reagent_id,batch_id,movement_type,quantity_delta,unit,reference_table,reference_id,note,created_at").order("created_at",{ascending:false}).limit(500)
      ]);
      if(u.error)throw u.error;if(m.error)throw m.error;
      const usage=(u.data||[]).filter(x=>(!from||x.usage_date>=from)&&(!to||x.usage_date<=to)&&(!search||[x.test_name,x.patient_or_reference,x.notes].join(" ").toLowerCase().includes(search))).map(x=>({date:x.usage_date,name:x.test_name,ref:x.patient_or_reference||"—",reagent:reagentById(x.reagent_id).name||"Reagent",qty:x.quantity,unit:x.unit,source:"Additional / Outside Test",note:(x.stock_override?"Stock shortage acknowledged. ":"")+(x.notes||"")}));
      const movement=(m.data||[]).filter(x=>x.reference_table!=="reagent_additional_usage"&&(!from||x.created_at.slice(0,10)>=from)&&(!to||x.created_at.slice(0,10)<=to)&&(!search||[x.note,x.reference_id,x.reference_table].join(" ").toLowerCase().includes(search))).map(x=>({date:x.created_at.slice(0,10),name:x.note||x.reference_table||x.movement_type,ref:x.reference_id||"—",reagent:reagentById(x.reagent_id).name||"Reagent",qty:x.quantity_delta,unit:x.unit,source:x.reference_table==="lab_results"?"Regular Test":"Stock Ledger",note:x.movement_type}));
      const rows=[...usage,...movement].sort((a,b)=>b.date.localeCompare(a.date));
      $("#reagent-history-table").innerHTML=rows.length?'<table class="data-table"><thead><tr><th>Date</th><th>Test / Activity</th><th>Patient / Reference</th><th>Reagent</th><th>Quantity (+/-)</th><th>Source</th><th>Notes</th></tr></thead><tbody>'+rows.map(x=>'<tr><td>'+esc(x.date)+'</td><td>'+esc(x.name)+'</td><td>'+esc(x.ref)+'</td><td>'+esc(x.reagent)+'</td><td>'+esc(fmtQty(fromStoredQty(x.qty,x.unit)))+' '+esc(unitLabel(x.unit))+'</td><td>'+esc(x.source)+'</td><td>'+esc(x.note||"—")+'</td></tr>').join("")+'</tbody></table>':'<div class="empty-state">No reagent/test history found for this date range.</div>';
    }catch(err){$("#reagent-history-table").innerHTML='<div class="empty-state">Could not load history: '+esc(err.message||"Unknown error")+'. Apply the additional usage migration, then refresh.</div>'}
  }

  function init(){
    document.querySelectorAll("[data-inventory-tab]").forEach(btn=>btn.addEventListener("click",()=>{const key=btn.dataset.inventoryTab;document.querySelectorAll("[data-inventory-tab]").forEach(b=>b.classList.toggle("active",b===btn));document.querySelectorAll("[data-inventory-panel]").forEach(panel=>panel.hidden=panel.dataset.inventoryPanel!==key);}));
    const template=$("#reagent-template");
    const templates={
      "Glucose": ["liquid","biochemistry","microliter"],
      "Creatinine": ["liquid","biochemistry","microliter"],
      "Uric Acid": ["liquid","biochemistry","microliter"],
      "Blood Group Reagent": ["liquid","serology","drop"],
      "Total Cholesterol": ["liquid","biochemistry","microliter"],
      "TG": ["liquid","biochemistry","microliter"],"HDL": ["liquid","biochemistry","microliter"],
      "Bilirubin": ["liquid","biochemistry","microliter"],"SGPT": ["liquid","biochemistry","microliter"],
      "SGOT": ["liquid","biochemistry","microliter"],"Widal Reagent": ["liquid","serology","drop"],
      "ASO Reagent": ["liquid","serology","drop"],"CRP Reagent": ["liquid","serology","drop"],
      "RA Reagent": ["liquid","serology","drop"],"Haemoglobin Reagent": ["liquid","blood","microliter"],
      "CBC Reagent": ["liquid","blood","microliter"],"Calcium": ["liquid","biochemistry","microliter"],
      "Hormone Test Kit": ["kits","hormone","piece"],"TSH Kit": ["kits","hormone","piece"],
      "FT4 Kit": ["kits","hormone","piece"],"FT3 Kit": ["kits","hormone","piece"],
      "HIV Device": ["devices","serology","piece"],"Anti-HCV Device": ["devices","serology","piece"],
      "H. pylori Device": ["devices","serology","piece"],"Dengue IgG/IgM Combo Device": ["devices","serology","piece"],
      "Dengue NS1 Device": ["devices","serology","piece"],"HBsAg Strip": ["strips","serology","piece"],
      "Pregnancy Test Strip": ["strips","other","piece"],"Syphilis Strip": ["strips","serology","piece"],
      "VDRL Strip": ["strips","serology","piece"],"Urine Auto Strip": ["strips","other","piece"],
      "Syringe": ["blood","blood","piece"],"EDTA Tube": ["blood","blood","piece"],
      "RED Tube": ["blood","blood","piece"],"ESR Tube": ["blood","blood","piece"],
      "Urine Pot": ["urine","other","piece"]
    };
    template?.addEventListener("change",()=>{const v=template.value;if(!v||!templates[v])return;const [group,dept,unit]=templates[v],form=$("#reagent-form");form.elements.name.value=v;form.elements.main_group.value=group;form.elements.department.value=dept;form.elements.unit.value=unit;updateReagentPreview();});
    const reagentForm=$("#reagent-form");
    const groupNames={liquid:"Liquid Reagents",kits:"Test Kits",devices:"Rapid Test Devices",strips:"Strips",blood:"Blood Consumables",urine:"Urine Consumables",other:"Other"};
    const departmentNames={hormone:"Hormone",biochemistry:"Biochemistry",serology:"Serology",blood:"Haematology / Blood",other:"Other / Shared"};
    const unitNames={piece:"Piece / Kit",microliter:"Milliliter (mL)",drop:"Drop"};
    const updateReagentPreview=()=>{
      const f=reagentForm.elements,group=f.main_group.value,dept=f.department.value,unit=f.unit.value,name=String(f.name.value||"").trim();
      $("#reagent-preview-group").textContent=groupNames[group]||group;
      $("#reagent-preview-department").textContent=departmentNames[dept]||dept;
      $("#reagent-preview-unit").textContent=unitNames[unit]||unit;
      const note=name.toLowerCase()==="syringe"?"Syringe: one piece should be deducted once per invoice with one or more billable Blood lab tests—not once per test parameter.":unit==="microliter"?"Stock is entered and consumed in mL; batch cost is used to calculate cost per mL.":unit==="drop"?"Stock is entered and consumed in drops; batch cost is used to calculate cost per drop.":"Stock is entered in pieces/kits; batch cost is used to calculate cost per item.";
      $("#reagent-preview-note").textContent=note;
      const preview=$("#reagent-entry-preview");preview.classList.toggle("reagent-preview-warning",name.toLowerCase()==="syringe"&&group!=="blood");
    };
    [reagentForm.elements.name,reagentForm.elements.main_group,reagentForm.elements.department,reagentForm.elements.unit].forEach(el=>el.addEventListener("input",updateReagentPreview));
    [reagentForm.elements.main_group,reagentForm.elements.department,reagentForm.elements.unit].forEach(el=>el.addEventListener("change",updateReagentPreview));

    const today=new Date().toISOString().slice(0,10);$("#reagent-batch-form").elements.received_date.value=today;$("#additional-usage-date").value=today;$("#reagent-history-from").value=today;$("#reagent-history-to").value=today;
    updateReagentPreview();
    const batchForm=$("#reagent-batch-form");
    const updateBatchEstimate=()=>{const q=Number(batchForm.elements.quantity_received.value),cost=Number(batchForm.elements.purchase_cost.value),r=reagentById(batchForm.elements.reagent_id.value),el=$("#batch-cost-estimate"),quantityLabel=batchForm.elements.quantity_received.closest("label");if(quantityLabel){const small=quantityLabel.querySelector("small");quantityLabel.firstChild.textContent="Quantity Received ("+(r.unit?unitLabel(r.unit):"select reagent first")+") *";batchForm.elements.quantity_received.placeholder=r.unit==="microliter"?"e.g. 250 (mL)":r.unit==="drop"?"e.g. 100 (drops)":"e.g. 150 (pcs / kits)";if(small)small.textContent="Enter the quantity in "+(r.unit?unitLabel(r.unit):"the selected reagent unit")+". "}if(el)el.textContent=q>0&&cost>=0&&r.unit?"Estimated cost per "+unitLabel(r.unit)+": ৳ "+(cost/q).toFixed(4):"Select a reagent, then enter quantity in its stock unit and the total purchase cost.";};
    ["quantity_received","purchase_cost","reagent_id"].forEach(n=>batchForm.elements[n].addEventListener("input",updateBatchEstimate));
    batchForm.elements.reagent_id.addEventListener("change",updateBatchEstimate);
    $("#reagent-stock-search")?.addEventListener("input",renderStock);$("#reagent-form").addEventListener("submit",saveReagent);$("#reagent-batch-form").addEventListener("submit",receiveBatch);$("#reagent-recipe-form").addEventListener("submit",saveRecipe);$("#refresh-reagents").addEventListener("click",load);
    $("#toggle-reagent-recipes")?.addEventListener("click",()=>{const list=$("#reagent-recipes-table"),btn=$("#toggle-reagent-recipes"),expanded=btn.getAttribute("aria-expanded")==="true";btn.setAttribute("aria-expanded",String(!expanded));btn.textContent=expanded?"Show recipes":"Hide recipes";list.hidden=expanded;});
    $("#reagent-recipes-table").addEventListener("click",e=>{const b=e.target.closest("[data-disable-recipe]");if(b)disableRecipe(b.dataset.disableRecipe)});
    $("#reagent-batch-cost-table").addEventListener("click",e=>{const edit=e.target.closest("[data-edit-batch]"),del=e.target.closest("[data-delete-batch]");if(edit)editBatch(edit.dataset.editBatch).catch(err=>showNotice(err.message||"Could not edit batch.","error"));if(del)deleteBatch(del.dataset.deleteBatch);});
    $("#reagent-stock-table").addEventListener("click",e=>{const edit=e.target.closest("[data-edit-reagent-threshold]");if(edit){editReagentThreshold(edit.dataset.editReagentThreshold);return;}const btn=e.target.closest("[data-reagent-details]");if(!btn)return;const id=btn.dataset.reagentDetails,detail=$("#reagent-detail-"+CSS.escape(id));if(!detail)return;const open=btn.getAttribute("aria-expanded")==="true";btn.setAttribute("aria-expanded",String(!open));btn.textContent=open?"Details +":"Hide details −";detail.hidden=open;});

    $("#reagent-additional-usage-form").addEventListener("submit",saveAdditionalUsage);$("#refresh-reagent-history").addEventListener("click",loadHistory);$("#reagent-history-from").addEventListener("change",loadHistory);$("#reagent-history-to").addEventListener("change",loadHistory);$("#reagent-history-search").addEventListener("input",()=>{clearTimeout(window.__satataReagentHistoryTimer);window.__satataReagentHistoryTimer=setTimeout(loadHistory,250)});$("#additional-usage-date").value=today;

  }
  A.register("reagents",{init,load});
})();