(() => {
  const A=window.Satata,{ $,money,state }=A;
  function render(){const today=new Date().toDateString(),daily=state.invoices.filter(i=>new Date(i.created_at).toDateString()===today);$("#stat-patients").textContent=new Set(daily.map(i=>i.patient_id)).size;$("#stat-invoices").textContent=daily.length;$("#stat-collected").textContent=money(daily.reduce((s,i)=>s+Number(i.paid||0),0));$("#stat-due").textContent=money(state.invoices.reduce((s,i)=>s+Number(i.due||0),0));}
  A.register("dashboard",{render,init(){}});
})();