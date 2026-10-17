(() => {
  "use strict";
  const A=window.Satata,{ $,esc,money,state,client,showNotice,requireClient,setBusy }=A;
  const labels={
    transactions:["View Transactions","Invoice ledger by invoice date; billed value is not treated as cash collected."],
    payments:["Payment Receive List","Actual receipts recorded in invoice_payments."],
    collections:["Collection History","Actual payment receipts grouped by receipt date."],
    "category-income":["Daily Test Category-wise Report","Billable diagnostic items grouped by category and department; consumables are excluded."],
    "doctor-income":["Doctor-wise Test Income","Invoice item value grouped by referring doctor. This is not a doctor commission report."],
    "referrer-income":["Referrer-wise Income","Invoice item value grouped by assigned referrer. This is not a referrer commission report."],
    "date-income":["Date-to-date Income Report","Daily invoice value, received payments, expenses and outstanding balance."],
    "patient-due":["Patient Due Report","Only invoices whose payment responsibility is Patient."],
    "referrer-due":["Referrer Due Report","Only invoices whose payment responsibility is Local Referrer."],
    "discount-summary":["Discount Summary","Invoice discount is counted once; extra_discount is displayed as a breakdown."],
    "discount-audit":["Extra Discount Audit","Audited due-discount records with reason and approver ID; older invoice-entry discounts may lack a stored reason."],
    expenses:["Expense Entry & Summary","Use the existing expense form and view date-filtered expense records."],
    "daily-cash":["Daily Cash Summary","Actual payment receipts less recorded expenses, grouped by date."],
    financial:["Financial Statement","Invoice value, actual collections and current receivables; department values are allocated proportionally."],
    "profit-loss":["Profit/Loss Summary","Indicative operating result from net invoice value, audited due discounts and recorded expenses."]
  };
  const tabs=Object.keys(labels);
  let activeTab="transactions",loaded=false,busy=false;
  let data={invoices:[],invoiceMap:new Map(),items:[],payments:[],paymentsByInvoice:new Map(),discounts:[],expenses:[],patients:new Map(),doctors:new Map(),referrers:new Map()};
  const today=()=>{const d=new Date();return [d.getFullYear(),String(d.getMonth()+1).padStart(2,"0"),String(d.getDate()).padStart(2,"0")].join("-")};
  const monthStart=()=>today().slice(0,7)+"-01";
  const n=v=>Number(v)||0;
  const sum=(arr,fn)=>arr.reduce((s,x)=>s+fn(x),0);
  const fmtDate=v=>v?new Date(v).toLocaleDateString("en-GB",{timeZone:"Asia/Dhaka"}):"—";
  function dateKey(v){
    if(!v)return "";
    if(/^\d{4}-\d{2}-\d{2}$/.test(String(v)))return String(v);
    const d=new Date(v);if(Number.isNaN(d.getTime()))return String(v).slice(0,10);
    const parts=new Intl.DateTimeFormat("en-CA",{timeZone:"Asia/Dhaka",year:"numeric",month:"2-digit",day:"2-digit"}).formatToParts(d);
    const get=t=>parts.find(x=>x.type===t)?.value||"";
    return get("year")+"-"+get("month")+"-"+get("day");
  }
  function filters(){return {from:$("#accounts-date-from")?.value||monthStart(),to:$("#accounts-date-to")?.value||today(),department:$("#accounts-department-filter")?.value||"all"}}
  function inRange(v,r){const d=dateKey(v);return d>=r.from&&d<=r.to}
  function deptKey(v){return v==="xray_invoice"?"xray":v==="ecg_invoice"?"ecg":(["blood","urine"].includes(v)?"lab":"other")}
  function deptName(v){return ({lab:"Lab",xray:"X-Ray",ecg:"ECG",other:"Other"})[deptKey(v)]}
  function deptMatch(v,r){return r.department==="all"||deptKey(v)===r.department}
  function diagnostic(i){return String(i.category||"").toLowerCase()!=="consumables"&&!/^(consumable|supplies)$/i.test(i.category||"")}
  async function fetchAll(table,columns,order){
    const out=[];
    for(let start=0;start<1000000;start+=1000){
      let q=client.from(table).select(columns);if(order)q=q.order(order,{ascending:false});q=q.range(start,start+999);
      const {data:batch,error}=await q;if(error)throw new Error(table+": "+error.message);
      out.push(...(batch||[]));if(!batch||batch.length<1000)return out;
    }
    throw new Error("Too many "+table+" rows to load safely; narrow the date range and retry.");
  }
  async function fetchItems(ids){
    const out=[];
    for(let i=0;i<ids.length;i+=200){
      const {data:batch,error}=await client.from("invoice_items").select("id,invoice_id,test_id,item_name,item_code,category,service_type,department,quantity,rate,amount,created_at").in("invoice_id",ids.slice(i,i+200));
      if(error)throw new Error("invoice_items: "+error.message);out.push(...(batch||[]));
    }
    return out;
  }
  function inv(id){return data.invoiceMap.get(id)||{}}
  function patient(i){return data.patients.get(i.patient_id)||{}}
  function doctor(i){const p=patient(i);return p.doctor_id?(data.doctors.get(p.doctor_id)||"Doctor record unavailable"):"No Doctor Assigned"}
  function referrer(i){const p=patient(i);return p.referrer_id?(data.referrers.get(p.referrer_id)||"Referrer record unavailable"):"No Referrer Assigned"}
  function paymentsFor(id){return data.paymentsByInvoice.get(id)||[]}
  function paidFor(id){return sum(paymentsFor(id),p=>n(p.amount))}
  function paymentShare(p,r){if(r.department==="all")return n(p.amount);const invoice=inv(p.invoice_id),items=data.items.filter(i=>i.invoice_id===p.invoice_id&&deptMatch(i.department,r)),subtotal=n(invoice.subtotal);return subtotal>0?n(p.amount)*sum(items,i=>n(i.amount))/subtotal:0}
  function paymentMatches(p,r){return r.department==="all"||data.items.some(i=>i.invoice_id===p.invoice_id&&deptMatch(i.department,r))}
  function invoiceDeptShare(invoice,r){if(r.department==="all")return 1;const subtotal=n(invoice.subtotal),gross=sum(data.items.filter(i=>i.invoice_id===invoice.id&&deptMatch(i.department,r)),i=>n(i.amount));return subtotal>0?gross/subtotal:0}
  function dueDiscountShare(d,r){return n(d.amount)*invoiceDeptShare(inv(d.invoice_id),r)}
  function allocation(item,invoice){
    const gross=n(item.amount??n(item.rate)*n(item.quantity||1)),subtotal=n(invoice.subtotal),total=n(invoice.total);
    const net=subtotal>0?gross*total/subtotal:0;
    const paid=total>0?net*Math.min(1,paidFor(invoice.id)/total):0;
    const due=subtotal>0?n(invoice.due)*gross/subtotal:0;
    return {gross,net,paid,due};
  }
  function table(headers,rows){
    // Renderers pass either an array of row fragments or a pre-joined HTML string.
    // Normalize both forms here so every Accounts submenu can render safely.
    const body=Array.isArray(rows)?rows.join(""):String(rows??"");
    if(!body.trim())return '<div class="accounts-report-empty">No records found for the selected filters.</div>';
    return '<div class="accounts-report-content-wrap"><table class="accounts-report-table"><thead><tr>'+headers.map(h=>'<th'+(h.numeric?' class="numeric"':'')+'>'+esc(h.label||h)+'</th>').join("")+'</tr></thead><tbody>'+body+'</tbody></table></div>';
  }
  function row(cells){return '<tr>'+cells.map(c=>typeof c==="object"&&c.html!==undefined?'<td'+(c.numeric?' class="numeric"':'')+'>'+c.html+'</td>':'<td>'+esc(c??"—")+'</td>').join("")+'</tr>'}
  function kpi(label,value){return '<article class="stat-card"><span class="stat-label">'+esc(label)+'</span><strong>'+value+'</strong></article>'}
  function summary(items){$("#accounts-report-summary").innerHTML=items.map(x=>kpi(x[0],x[1])).join("")}
  function visibleInvoices(r){return data.invoices.filter(i=>inRange(i.created_at,r))}
  function visiblePayments(r){return data.payments.filter(p=>inRange(p.received_at,r))}
  function visibleExpenses(r){return data.expenses.filter(e=>inRange(e.expense_date,r))}
  function setPanel(){
    const expense=activeTab==="expenses";$("#accounts-report-panel").hidden=false;
    document.querySelectorAll(".accounts-expenses-panel").forEach(el=>el.hidden=!expense);
    $("#accounts-report-title").textContent=labels[activeTab][0];$("#accounts-report-description").textContent=labels[activeTab][1];
    document.querySelectorAll(".accounts-submenu [data-accounts-tab]").forEach(b=>{const on=b.dataset.accountsTab===activeTab;b.classList.toggle("active",on);b.setAttribute("aria-current",on?"page":"false")});
  }
  function renderTransactions(r){
    const invoices=visibleInvoices(r).sort((a,b)=>String(b.created_at).localeCompare(String(a.created_at)));
    const selected=invoices.filter(i=>r.department==="all"||data.items.some(x=>x.invoice_id===i.id&&deptMatch(x.department,r)));
    summary([["Invoices",selected.length],["Invoice Value",money(sum(selected,i=>n(i.total)))],["Actual Receipts",money(sum(selected,i=>paidFor(i.id)))],["Outstanding Due",money(sum(selected,i=>n(i.due)))]]);
    $("#accounts-report-content").innerHTML=table(["Invoice","Date","Patient","Department","Payer",{label:"Subtotal (allocated)",numeric:true},{label:"Discount (allocated)",numeric:true},{label:"Total (allocated)",numeric:true},{label:"Paid (allocated)",numeric:true},{label:"Due (allocated)",numeric:true}],selected.map(i=>{
      const p=patient(i),items=data.items.filter(x=>x.invoice_id===i.id),departments=[...new Set(items.map(x=>deptName(x.department)))].join(", ")||"—",share=invoiceDeptShare(i,r);
      return row([{html:"<b>"+esc(i.invoice_no||"—")+"</b>"},fmtDate(i.created_at),p.patient_name||"Unknown patient",departments,i.payer_responsibility==="referrer"?"Referrer":"Patient",{html:money(n(i.subtotal)*share),numeric:true},{html:money(n(i.discount)*share),numeric:true},{html:money(n(i.total)*share),numeric:true},{html:money(paidFor(i.id)*share),numeric:true},{html:"<b>"+money(n(i.due)*share)+"</b>",numeric:true}]);
    }).join(""));
  }
  function renderPayments(r){
    const rows=visiblePayments(r).filter(p=>paymentMatches(p,r)).sort((a,b)=>String(b.received_at).localeCompare(String(a.received_at)));
    summary([["Receipts",rows.length],["Total Collected",money(sum(rows,p=>paymentShare(p,r)))],["Cash",money(sum(rows,p=>p.payment_method==="cash"?paymentShare(p,r):0))],["Non-cash",money(sum(rows,p=>p.payment_method!=="cash"?paymentShare(p,r):0))]]);
    $("#accounts-report-content").innerHTML=table(["Received","Invoice","Patient","Payer","Method",{label:"Amount",numeric:true},"Reference","Notes"],rows.map(p=>{const i=inv(p.invoice_id),pt=patient(i);return row([fmtDate(p.received_at),i.invoice_no||"—",pt.patient_name||"Unknown patient",p.payer_responsibility==="referrer"?"Referrer":"Patient",p.payment_method,{html:money(paymentShare(p,r)),numeric:true},p.reference||"—",p.notes||"—"])}).join(""));
  }
  function renderCollections(r){
    const map=new Map();
    for(const p of visiblePayments(r).filter(p=>paymentMatches(p,r))){const amount=paymentShare(p,r),d=dateKey(p.received_at);if(!map.has(d))map.set(d,{date:d,count:0,total:0,cash:0,noncash:0,patient:0,referrer:0});const x=map.get(d);x.count++;x.total+=amount;if(p.payment_method==="cash")x.cash+=amount;else x.noncash+=amount;if(p.payer_responsibility==="referrer")x.referrer+=amount;else x.patient+=amount}
    const rows=[...map.values()].sort((a,b)=>b.date.localeCompare(a.date));
    summary([["Collection Days",rows.length],["Actual Collections",money(sum(rows,x=>x.total))],["Patient Receipts",money(sum(rows,x=>x.patient))],["Referrer Receipts",money(sum(rows,x=>x.referrer))]]);
    $("#accounts-report-content").innerHTML=table(["Date",{label:"Receipts",numeric:true},{label:"Cash",numeric:true},{label:"Non-cash",numeric:true},{label:"Patient",numeric:true},{label:"Referrer",numeric:true},{label:"Total",numeric:true}],rows.map(x=>row([fmtDate(x.date),{html:String(x.count),numeric:true},{html:money(x.cash),numeric:true},{html:money(x.noncash),numeric:true},{html:money(x.patient),numeric:true},{html:money(x.referrer),numeric:true},{html:"<b>"+money(x.total)+"</b>",numeric:true}])).join(""));
  }
  function renderCategory(r){
    const map=new Map();
    for(const item of data.items){const invoice=inv(item.invoice_id);if(!inRange(invoice.created_at,r)||!deptMatch(item.department,r)||!diagnostic(item))continue;const key=deptName(item.department)+"|"+(item.category||"Uncategorized");if(!map.has(key))map.set(key,{department:deptName(item.department),category:item.category||"Uncategorized",count:0,gross:0,net:0,paid:0,due:0});const x=map.get(key),a=allocation(item,invoice);x.count+=n(item.quantity||1);x.gross+=a.gross;x.net+=a.net;x.paid+=a.paid;x.due+=a.due}
    const rows=[...map.values()].sort((a,b)=>a.department.localeCompare(b.department)||a.category.localeCompare(b.category));
    summary([["Categories",rows.length],["Gross Item Value",money(sum(rows,x=>x.gross))],["Net Billed Allocation",money(sum(rows,x=>x.net))],["Allocated Collection",money(sum(rows,x=>x.paid))]]);
    $("#accounts-report-content").innerHTML=table(["Department","Category",{label:"Item Count",numeric:true},{label:"Gross Value",numeric:true},{label:"Net Billed",numeric:true},{label:"Collected Allocation",numeric:true},{label:"Due Allocation",numeric:true}],rows.map(x=>row([x.department,x.category,{html:String(x.count),numeric:true},{html:money(x.gross),numeric:true},{html:money(x.net),numeric:true},{html:money(x.paid),numeric:true},{html:money(x.due),numeric:true}])).join(""));
  }
  function renderPeople(r,kind){
    const map=new Map();
    for(const item of data.items){const invoice=inv(item.invoice_id);if(!inRange(invoice.created_at,r)||!deptMatch(item.department,r)||!diagnostic(item))continue;const name=kind==="doctor"?doctor(invoice):referrer(invoice);if(!map.has(name))map.set(name,{name,count:0,invoices:new Set(),gross:0,net:0,paid:0,due:0});const x=map.get(name),a=allocation(item,invoice);x.count+=n(item.quantity||1);x.invoices.add(invoice.id);x.gross+=a.gross;x.net+=a.net;x.paid+=a.paid;x.due+=a.due}
    const rows=[...map.values()].sort((a,b)=>b.net-a.net||a.name.localeCompare(b.name));
    summary([[kind==="doctor"?"Doctors":"Referrers",rows.length],["Net Billed",money(sum(rows,x=>x.net))],["Allocated Collection",money(sum(rows,x=>x.paid))],["Allocated Due",money(sum(rows,x=>x.due))]]);
    $("#accounts-report-content").innerHTML=table([kind==="doctor"?"Doctor":"Referrer",{label:"Item Count",numeric:true},{label:"Invoices",numeric:true},{label:"Gross Value",numeric:true},{label:"Net Billed",numeric:true},{label:"Allocated Collection",numeric:true},{label:"Allocated Due",numeric:true}],rows.map(x=>row([x.name,{html:String(x.count),numeric:true},{html:String(x.invoices.size),numeric:true},{html:money(x.gross),numeric:true},{html:money(x.net),numeric:true},{html:money(x.paid),numeric:true},{html:money(x.due),numeric:true}])).join(""));
  }
  function renderDateIncome(r){
    const map=new Map();const ensure=d=>{if(!map.has(d))map.set(d,{date:d,invoices:0,billed:0,discount:0,collection:0,expenses:0,due:0});return map.get(d)};
    for(const i of visibleInvoices(r)){const share=invoiceDeptShare(i,r);if(!share)continue;const x=ensure(dateKey(i.created_at));x.invoices++;x.billed+=n(i.total)*share;x.discount+=n(i.discount)*share;x.due+=n(i.due)*share}
    for(const p of visiblePayments(r).filter(p=>paymentMatches(p,r)))ensure(dateKey(p.received_at)).collection+=paymentShare(p,r);
    const reportExpenses=r.department==="all"?visibleExpenses(r):[];for(const e of reportExpenses)ensure(dateKey(e.expense_date)).expenses+=n(e.amount);
    const rows=[...map.values()].sort((a,b)=>b.date.localeCompare(a.date));
    summary([["Invoice Value",money(sum(rows,x=>x.billed))],["Payments Received",money(sum(rows,x=>x.collection))],["Outstanding Due",money(sum(rows,x=>x.due))],["Expenses",r.department==="all"?money(sum(rows,x=>x.expenses)):"Not department-tagged"]]);
    $("#accounts-report-content").innerHTML=table(["Date",{label:"Invoices",numeric:true},{label:"Net Invoice Value",numeric:true},{label:"Discount",numeric:true},{label:"Payments Received",numeric:true},{label:"Expenses",numeric:true},{label:"Current Due",numeric:true}],rows.map(x=>row([fmtDate(x.date),{html:String(x.invoices),numeric:true},{html:money(x.billed),numeric:true},{html:money(x.discount),numeric:true},{html:money(x.collection),numeric:true},{html:money(x.expenses),numeric:true},{html:money(x.due),numeric:true}])).join(""))+(r.department==="all"?"":'<p class="helper">Expenses are not assigned to a department in the current database, so they are excluded from this department-filtered report.</p>');
  }
  function renderDue(r,kind){
    const payer=kind==="referrer"?"referrer":"patient",rows=data.invoices.filter(i=>n(i.due)>0&&i.payer_responsibility===payer&&inRange(i.created_at,r)&&invoiceDeptShare(i,r)>0).sort((a,b)=>n(b.due)-n(a.due));
    summary([[kind==="referrer"?"Referrer Due Invoices":"Patient Due Invoices",rows.length],["Total Outstanding",money(sum(rows,i=>n(i.due)*invoiceDeptShare(i,r)))],["Invoice Value",money(sum(rows,i=>n(i.total)*invoiceDeptShare(i,r)))],["Actual Receipts",money(sum(rows,i=>paidFor(i.id)*invoiceDeptShare(i,r)))]]);
    $("#accounts-report-content").innerHTML=table(["Invoice","Date","Patient",kind==="referrer"?"Assigned Referrer":"Doctor","Payment Method",{label:"Total (allocated)",numeric:true},{label:"Paid (allocated)",numeric:true},{label:"Due (allocated)",numeric:true}],rows.map(i=>{const p=patient(i),share=invoiceDeptShare(i,r);return row([{html:"<b>"+esc(i.invoice_no||"—")+"</b>"},fmtDate(i.created_at),p.patient_name||"Unknown patient",kind==="referrer"?referrer(i):doctor(i),i.payment_method,{html:money(n(i.total)*share),numeric:true},{html:money(paidFor(i.id)*share),numeric:true},{html:"<b>"+money(n(i.due)*share)+"</b>",numeric:true}])}).join(""));
  }
  function renderDiscountSummary(r){
    const invoices=visibleInvoices(r).filter(i=>invoiceDeptShare(i,r)>0),discounts=data.discounts.filter(d=>inRange(d.created_at,r));
    summary([["Invoices",invoices.length],["Invoice Discounts",money(sum(invoices,i=>n(i.discount)*invoiceDeptShare(i,r)))],["Extra Discount Breakdown",money(sum(invoices,i=>n(i.extra_discount)*invoiceDeptShare(i,r)))],["Extra Due Discounts",money(sum(discounts,d=>r.department==="all"?n(d.amount):dueDiscountShare(d,r)))]]);
    $("#accounts-report-content").innerHTML=table(["Date","Invoice","Patient",{label:"Invoice Discount (allocated)",numeric:true},{label:"Extra Discount (allocated)",numeric:true},{label:"Extra Due Discount (allocated)",numeric:true},"Due Discount Reason"],invoices.map(i=>{const p=patient(i),dd=discounts.filter(d=>d.invoice_id===i.id),share=invoiceDeptShare(i,r);return row([fmtDate(i.created_at),i.invoice_no||"—",p.patient_name||"Unknown patient",{html:money(n(i.discount)*share),numeric:true},{html:money(n(i.extra_discount)*share),numeric:true},{html:money(sum(dd,d=>r.department==="all"?n(d.amount):dueDiscountShare(d,r))),numeric:true},dd.map(d=>d.reason).filter(Boolean).join("; ")||"—"])}).join(""));
  }
  function renderDiscountAudit(r){
    const dueRows=data.discounts.filter(d=>inRange(d.created_at,r)&&invoiceDeptShare(inv(d.invoice_id),r)>0).map(d=>({date:d.created_at,invoice_id:d.invoice_id,amount:r.department==="all"?n(d.amount):dueDiscountShare(d,r),reason:d.reason||"Missing reason",approved_by:d.approved_by||"—",notes:d.notes||"—",source:"Due collection"}));
    const invoiceRows=data.invoices.filter(i=>inRange(i.created_at,r)&&n(i.extra_discount)>0&&invoiceDeptShare(i,r)>0).map(i=>({date:i.created_at,invoice_id:i.id,amount:n(i.extra_discount)*invoiceDeptShare(i,r),reason:"Reason not stored for invoice-entry extra discount",approved_by:"—",notes:"Current schema does not capture an invoice-entry reason or approver.",source:"Invoice entry"}));
    const rows=[...dueRows,...invoiceRows].sort((a,b)=>String(b.date).localeCompare(String(a.date)));
    summary([["Extra Discount Records",rows.length],["Audited Due Discounts",money(sum(dueRows,d=>d.amount))],["Invoice-entry Extra Discounts",money(sum(invoiceRows,d=>d.amount))],["Records With Recorded Reason",dueRows.filter(d=>String(d.reason||"").trim()&&d.reason!=="Missing reason").length]]);
    $("#accounts-report-content").innerHTML=table(["Date","Source","Invoice","Patient",{label:"Discount (allocated)",numeric:true},"Reason","Approved By (User ID)","Notes"],rows.map(d=>{const i=inv(d.invoice_id),p=patient(i);return row([fmtDate(d.date),d.source,i.invoice_no||"—",p.patient_name||"Unknown patient",{html:money(d.amount),numeric:true},d.reason,d.approved_by,d.notes])}).join(""))+'<p class="helper">The current database records reasons and approver IDs for extra discounts applied while collecting a due. For extra discounts entered at invoice creation, the existing schema has no reason/approver fields; those rows are marked as an audit gap rather than inventing details.</p>';
  }
  function renderExpenses(r){
    const rows=visibleExpenses(r).sort((a,b)=>String(b.expense_date).localeCompare(String(a.expense_date))),groups=new Map();
    rows.forEach(e=>groups.set(e.category||"Other",(groups.get(e.category||"Other")||0)+n(e.amount)));
    summary([["Expense Entries",rows.length],["Total Expenses",money(sum(rows,e=>n(e.amount)))],["Categories",groups.size],["Largest Category",groups.size?[...groups.entries()].sort((a,b)=>b[1]-a[1])[0][0]:"—"]]);
    $("#accounts-report-content").innerHTML=table(["Date","Category","Description","Payment Method",{label:"Amount",numeric:true}],rows.map(e=>row([fmtDate(e.expense_date),e.category,e.description||"—",e.payment_method,{html:money(e.amount),numeric:true}])).join(""));
  }
  function renderFinancial(r){
    const invoices=visibleInvoices(r).filter(i=>invoiceDeptShare(i,r)>0),payments=visiblePayments(r).filter(p=>paymentMatches(p,r)),expenses=r.department==="all"?visibleExpenses(r):[],discounts=data.discounts.filter(d=>inRange(d.created_at,r));
    const billed=sum(invoices,i=>n(i.total)*invoiceDeptShare(i,r)),collected=sum(payments,p=>paymentShare(p,r)),expense=sum(expenses,e=>n(e.amount)),due=sum(invoices,i=>n(i.due)*invoiceDeptShare(i,r)),dueDiscount=sum(discounts,d=>r.department==="all"?n(d.amount):dueDiscountShare(d,r));
    summary([["Net Invoices",money(billed)],["Cash Movement (Receipts − Expenses)",money(collected-expense)],["Outstanding Due",money(due)],["Indicative P/L",money(billed-dueDiscount-expense)]]);
    const days=new Map(),ensure=d=>{if(!days.has(d))days.set(d,{date:d,billed:0,paid:0,expense:0});return days.get(d)};
    invoices.forEach(i=>ensure(dateKey(i.created_at)).billed+=n(i.total)*invoiceDeptShare(i,r));payments.forEach(p=>ensure(dateKey(p.received_at)).paid+=paymentShare(p,r));expenses.forEach(e=>ensure(dateKey(e.expense_date)).expense+=n(e.amount));
    const rows=[...days.values()].sort((a,b)=>b.date.localeCompare(a.date));
    $("#accounts-report-content").innerHTML=table(["Date",{label:"Net Invoices",numeric:true},{label:"Payments Received",numeric:true},{label:"Expenses",numeric:true},{label:"Net Cash Movement",numeric:true}],rows.map(x=>row([fmtDate(x.date),{html:money(x.billed),numeric:true},{html:money(x.paid),numeric:true},{html:money(x.expense),numeric:true},{html:money(x.paid-x.expense),numeric:true}])).join(""))+'<p class="helper">Operational summary only, not a statutory balance sheet. Indicative P/L = net invoice value − audited extra due discounts − recorded expenses. If staff salaries are also entered as expenses, do not subtract payroll a second time.'+(r.department==="all"?"":" Department-filtered expenses are excluded because expenses have no department field in the current database.")+'</p>';
  }
  function renderDailyCash(r){
    const payments=visiblePayments(r).filter(p=>paymentMatches(p,r)),expenses=r.department==="all"?visibleExpenses(r):[],days=new Map();
    const ensure=d=>{if(!days.has(d))days.set(d,{date:d,cash:0,noncash:0,expense:0});return days.get(d)};
    payments.forEach(p=>{const x=ensure(dateKey(p.received_at)),amount=paymentShare(p,r);if(p.payment_method==="cash")x.cash+=amount;else x.noncash+=amount});
    expenses.forEach(e=>ensure(dateKey(e.expense_date)).expense+=n(e.amount));
    const rows=[...days.values()].sort((a,b)=>b.date.localeCompare(a.date)),cash=sum(rows,x=>x.cash),noncash=sum(rows,x=>x.noncash),expense=sum(rows,x=>x.expense);
    summary([["Cash Receipts",money(cash)],["Non-cash Receipts",money(noncash)],["Expenses",r.department==="all"?money(expense):"Not department-tagged"],["Net Cash Movement",money(cash+noncash-expense)]]);
    $("#accounts-report-content").innerHTML=table(["Date",{label:"Cash",numeric:true},{label:"Non-cash",numeric:true},{label:"Total Receipts",numeric:true},{label:"Expenses",numeric:true},{label:"Net Movement",numeric:true}],rows.map(x=>row([fmtDate(x.date),{html:money(x.cash),numeric:true},{html:money(x.noncash),numeric:true},{html:money(x.cash+x.noncash),numeric:true},{html:money(x.expense),numeric:true},{html:money(x.cash+x.noncash-x.expense),numeric:true}])).join(""))+(r.department==="all"?"":'<p class="helper">Expenses are not department-tagged in the current schema and are excluded from department-filtered cash summaries.</p>');
  }
  function renderProfitLoss(r){
    const invoices=visibleInvoices(r).filter(i=>invoiceDeptShare(i,r)>0),discounts=data.discounts.filter(d=>inRange(d.created_at,r)),expenses=r.department==="all"?visibleExpenses(r):[];
    const revenue=sum(invoices,i=>n(i.total)*invoiceDeptShare(i,r)),dueDiscount=sum(discounts,d=>r.department==="all"?n(d.amount):dueDiscountShare(d,r)),expense=sum(expenses,e=>n(e.amount));
    summary([["Net Invoice Revenue",money(revenue)],["Extra Due Discounts",money(dueDiscount)],["Recorded Expenses",r.department==="all"?money(expense):"Not department-tagged"],["Indicative Profit/Loss",money(revenue-dueDiscount-expense)]]);
    const days=new Map(),ensure=d=>{if(!days.has(d))days.set(d,{date:d,revenue:0,discount:0,expense:0});return days.get(d)};
    invoices.forEach(i=>ensure(dateKey(i.created_at)).revenue+=n(i.total)*invoiceDeptShare(i,r));
    discounts.forEach(d=>ensure(dateKey(d.created_at)).discount+=r.department==="all"?n(d.amount):dueDiscountShare(d,r));
    expenses.forEach(e=>ensure(dateKey(e.expense_date)).expense+=n(e.amount));
    const rows=[...days.values()].sort((a,b)=>b.date.localeCompare(a.date));
    $("#accounts-report-content").innerHTML=table(["Date",{label:"Net Invoice Revenue",numeric:true},{label:"Extra Due Discount",numeric:true},{label:"Expenses",numeric:true},{label:"Indicative Result",numeric:true}],rows.map(x=>row([fmtDate(x.date),{html:money(x.revenue),numeric:true},{html:money(x.discount),numeric:true},{html:money(x.expense),numeric:true},{html:money(x.revenue-x.discount-x.expense),numeric:true}])).join(""))+'<p class="helper">Operational estimate, not a statutory P/L statement. Invoice-entry extra_discount is already included in invoice total/discount and is not subtracted again. If salaries are also entered as expenses, avoid double-counting payroll.'+(r.department==="all"?"":" Department-filtered expenses are excluded because expenses have no department field in the current schema.")+'</p>';
  }
  function render(){
    const r=filters();if(!r.from||!r.to||r.from>r.to)throw new Error("Select a valid date range.");
    if(activeTab==="transactions")renderTransactions(r);else if(activeTab==="payments")renderPayments(r);else if(activeTab==="collections")renderCollections(r);else if(activeTab==="category-income")renderCategory(r);else if(activeTab==="doctor-income")renderPeople(r,"doctor");else if(activeTab==="referrer-income")renderPeople(r,"referrer");else if(activeTab==="date-income")renderDateIncome(r);else if(activeTab==="patient-due")renderDue(r,"patient");else if(activeTab==="referrer-due")renderDue(r,"referrer");else if(activeTab==="discount-summary")renderDiscountSummary(r);else if(activeTab==="discount-audit")renderDiscountAudit(r);else if(activeTab==="expenses")renderExpenses(r);else if(activeTab==="daily-cash")renderDailyCash(r);else if(activeTab==="profit-loss")renderProfitLoss(r);else renderFinancial(r);
  }
  function setTab(tab){activeTab=tabs.includes(tab)?tab:"transactions";setPanel();if(loaded){try{render()}catch(e){$("#accounts-report-content").innerHTML='<div class="accounts-report-empty">'+esc(e.message||"Could not render report.")+'</div>'}}}
  async function load(){
    if(!client||!state.session||busy)return;busy=true;const btn=$("#accounts-report-run");
    try{
      requireClient();setBusy(btn,true,"Loading financial data…");
      const [invoices,payments,discounts,expenses,patients,doctors,referrers]=await Promise.all([
        fetchAll("invoices","id,invoice_no,patient_id,subtotal,discount,discount_percent,extra_discount,total,paid,due,payment_method,payer_responsibility,status,created_at","created_at"),
        fetchAll("invoice_payments","id,invoice_id,amount,payment_method,payer_responsibility,reference,notes,received_at,received_by,created_at","received_at"),
        fetchAll("invoice_due_discounts","id,invoice_id,amount,reason,notes,approved_by,created_at","created_at"),
        fetchAll("expenses","id,expense_date,category,description,amount,payment_method,created_at","expense_date"),
        fetchAll("patients","id,patient_name,patient_no,doctor_id,referrer_id","patient_name"),
        fetchAll("doctors","id,name","name"),
        fetchAll("local_referrers","id,name","name")
      ]);
      data.invoices=invoices;data.invoiceMap=new Map(invoices.map(i=>[i.id,i]));data.payments=payments;data.paymentsByInvoice=new Map();
      payments.forEach(p=>{if(!data.paymentsByInvoice.has(p.invoice_id))data.paymentsByInvoice.set(p.invoice_id,[]);data.paymentsByInvoice.get(p.invoice_id).push(p)});
      data.discounts=discounts;data.expenses=expenses;data.patients=new Map(patients.map(p=>[p.id,p.patient_name? p: p]));data.doctors=new Map(doctors.map(d=>[d.id,d.name]));data.referrers=new Map(referrers.map(x=>[x.id,x.name]));
      const r=filters(),idsSet=new Set(invoices.filter(i=>inRange(i.created_at,r)).map(i=>i.id));payments.filter(p=>inRange(p.received_at,r)).forEach(p=>idsSet.add(p.invoice_id));data.items=await fetchItems([...idsSet]);
      $("#accounts-collected").textContent=money(sum(payments,p=>n(p.amount)));$("#accounts-due").textContent=money(sum(invoices,i=>n(i.due)));$("#accounts-expenses").textContent=money(sum(expenses,e=>n(e.amount)));
      loaded=true;setPanel();render();
    }catch(err){
      loaded=false;$("#accounts-report-content").innerHTML='<div class="accounts-report-empty">Could not load Accounts reports: '+esc(err.message||"Unknown error")+'. Confirm the invoice-payment and due-discount migrations are applied and this account can read the records.</div>';
      showNotice(err.message||"Could not load Accounts reports.","error");console.error("Accounts reports load failed",err);
    }finally{busy=false;setBusy(btn,false)}
  }
  function exportCsv(){
    const el=$("#accounts-report-content")?.querySelector("table");if(!el)return showNotice("Generate a report before exporting.","error");
    const lines=[...el.rows].map(tr=>[...tr.cells].map(td=>'"'+td.innerText.replace(/"/g,'""').replace(/\s+/g," ").trim()+'"').join(",")).join("\r\n");
    const blob=new Blob(["\ufeff"+lines],{type:"text/csv;charset=utf-8;"}),url=URL.createObjectURL(blob),a=document.createElement("a"),r=filters();
    a.href=url;a.download="satata-accounts-"+activeTab+"-"+r.from+"-to-"+r.to+".csv";a.click();URL.revokeObjectURL(url);
  }
  function init(){
    const from=$("#accounts-date-from"),to=$("#accounts-date-to");if(from&&!from.value)from.value=monthStart();if(to&&!to.value)to.value=today();
    $("#accounts-report-run")?.addEventListener("click",load);$("#accounts-report-export")?.addEventListener("click",exportCsv);
    $("#accounts-report-today")?.addEventListener("click",()=>{from.value=today();to.value=today();load()});
    $("#accounts-report-month")?.addEventListener("click",()=>{from.value=monthStart();to.value=today();load()});
    $("#accounts-department-filter")?.addEventListener("change",()=>{if(loaded)render()});
  }
  A.register("accountsReports",{init,load,setTab});
  if(document.readyState==="loading")document.addEventListener("DOMContentLoaded",init,{once:true});else init();
})();