(() => {
  const A=window.Satata,{ $, $$ }=A;
  const titles={dashboard:"Dashboard","new-invoice":"New Patient & Invoice",patients:"Patients & Invoices","test-catalog":"Test Catalog",doctors:"Doctors",referrers:"Local Referrers",results:"Result Entry",reports:"Lab Reports",reagents:"Reagent Inventory",accounts:"Accounts",settings:"Settings"};
  function closeSidebar(){$("#sidebar").classList.remove("open");$("#sidebar-overlay").classList.remove("open");document.body.classList.remove("sidebar-open");$("#mobile-menu").setAttribute("aria-expanded","false");}
  function openSidebar(){if(window.matchMedia("(min-width: 821px)").matches)return;$("#sidebar").classList.add("open");$("#sidebar-overlay").classList.add("open");document.body.classList.add("sidebar-open");$("#mobile-menu").setAttribute("aria-expanded","true");}
  function go(view){$(".view").forEach(v=>v.hidden=v.id!=="view-"+view);$(".nav-item").forEach(b=>b.classList.toggle("active",b.dataset.view===view));$("#page-title").textContent=titles[view]||"Dashboard";closeSidebar();const m=A.modules;if(view==="patients")m.patients.load();if(view==="test-catalog")m.catalog.render();if(view==="doctors")m.doctors.render();if(view==="referrers")m.referrers.render();if(view==="results")m.results.load();if(view==="reports")m.reports.load();if(view==="reagents")m.reagents.load();}
  function init(){
    A.go=go;
    const sidebar=$("#sidebar"), menu=$("#mobile-menu"), overlay=$("#sidebar-overlay");
    sidebar.addEventListener("click",e=>{
      const item=e.target.closest(".nav-item[data-view]");
      if(!item)return;
      e.preventDefault();
      go(item.dataset.view);
    });
    document.addEventListener("click",e=>{
      const shortcut=e.target.closest("[data-go]");
      if(shortcut){e.preventDefault();go(shortcut.dataset.go);return;}
      if(sidebar.classList.contains("open")&&!e.target.closest("#sidebar")&&!e.target.closest("#mobile-menu"))closeSidebar();
    });
    menu.addEventListener("click",e=>{e.preventDefault();sidebar.classList.contains("open")?closeSidebar():openSidebar();});
    overlay.addEventListener("click",e=>{e.preventDefault();closeSidebar();});
    document.addEventListener("keydown",e=>{if(e.key==="Escape")closeSidebar();});
    window.addEventListener("resize",()=>{if(window.matchMedia("(min-width: 821px)").matches)closeSidebar();});
    $("#theme-toggle").addEventListener("click",()=>{document.body.classList.toggle("dark");localStorage.setItem("satata-theme",document.body.classList.contains("dark")?"dark":"light");});
    if(localStorage.getItem("satata-theme")==="dark")document.body.classList.add("dark");
  }
  A.register("navigation",{init,go});
})();