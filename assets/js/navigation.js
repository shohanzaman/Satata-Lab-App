(() => {
  "use strict";
  const A=window.Satata;
  if(!A)return;
  const {$,$$}=A;
  const titles={dashboard:"Dashboard","new-invoice":"New Patient & Invoice",patients:"Patients & Invoices","test-catalog":"Test Catalog","health-packages":"Health Packages",doctors:"Doctors",referrers:"Local Referrers",results:"Result Entry",reports:"Lab Reports","ultrasound-reports":"Ultrasound Reports",reagents:"Reagent Inventory",accounts:"Accounts",hr:"Human Resources",settings:"Settings",analytics:"Analytics & Reports","user-management":"User Management"};
  let initialized=false;
  function closeSidebar(){
    const sidebar=$("#sidebar"),overlay=$("#sidebar-overlay"),menu=$("#mobile-menu");
    sidebar?.classList.remove("open");overlay?.classList.remove("open");document.body.classList.remove("sidebar-open");
    menu?.setAttribute("aria-expanded","false");
  }
  function openSidebar(){
    if(window.matchMedia("(min-width: 821px)").matches)return;
    $("#sidebar")?.classList.add("open");$("#sidebar-overlay")?.classList.add("open");document.body.classList.add("sidebar-open");
    $("#mobile-menu")?.setAttribute("aria-expanded","true");
  }
  function go(view,settingsPage,analyticsTab,accountsTab,userTab){
    const configSubpages=["configuration-layout","configuration-pad","configuration-machines","configuration-signature","configuration-footer"];
    const configSection=configSubpages.includes(settingsPage)?settingsPage.replace("configuration-",""):"layout";
    const settingsPanel=settingsPage&&settingsPage.startsWith("configuration-")?"configuration":settingsPage;
    const permissionMap={"dashboard":"dashboard.view","new-invoice":"invoice.create","patients":"patients.view","test-catalog":"catalog.view","health-packages":"catalog.view","results":"results.view","reports":"reports.view","ultrasound-reports":"ultrasound.view","analytics":"analytics.view","doctors":"directory.manage","referrers":"directory.manage","accounts":"accounts.view","reagents":"reagents.view","hr":"hr.view","settings":"settings.manage","user-management":"users.manage"};
    if(permissionMap[view]&&typeof A.can==="function"&&!A.can(permissionMap[view])){A.showNotice?.("You do not have permission to open this section.","error");return;}
    const analyticsPermission=analyticsTab?"analytics."+analyticsTab+".view":null;
    const accountsPermission=accountsTab?({transactions:"accounts.transactions.view",payments:"accounts.payments.view",collections:"accounts.collections.view","category-income":"accounts.category-income.view","doctor-income":"accounts.doctor-income.view","referrer-income":"accounts.referrer-income.view","date-income":"accounts.date-income.view","patient-due":"accounts.patient-due.view","referrer-due":"accounts.referrer-due.view","discount-summary":"accounts.discount-summary.view","discount-audit":"accounts.discount-audit.view",expenses:"expenses.manage","daily-cash":"accounts.daily-cash.view",financial:"accounts.financial.view","profit-loss":"accounts.profit-loss.view"}[accountsTab]||"accounts.view"):null;
    const settingsPermission=settingsPanel?({templates:"settings.templates.manage",configuration:"settings.configuration.manage",ultrasound:"settings.ultrasound.manage",application:"settings.application.manage",invoice:"settings.invoice.manage"}[settingsPanel]||"settings.manage"):null;
    if((analyticsPermission&&!A.can(analyticsPermission))||(accountsPermission&&!A.can(accountsPermission))||(settingsPermission&&!A.can(settingsPermission))){A.showNotice?.("You do not have permission to open this subsection.","error");return;}
    const target=$("#view-"+view);
    if(!target){A.showNotice?.("This section is not available in the current app version. Refresh the app and try again.","error");return;}
    $$(".view").forEach(v=>{v.hidden=true;});target.hidden=false;
    $$(".nav-item[data-view]").forEach(b=>{const isAnalyticsChild=b.dataset.view==="analytics"&&Boolean(b.dataset.analyticsTab);const active=b.dataset.view===view&&(view!=="settings"||b.dataset.settingsPage===(settingsPage||"templates"))&&(!isAnalyticsChild||b.dataset.analyticsTab===(analyticsTab||"tests"))&&(!analyticsTab||b.dataset.analyticsTab===analyticsTab||!isAnalyticsChild);b.classList.toggle("active",active);});
    if(view==="settings"){applySettingsPage(settingsPanel||"templates");if(settingsPanel==="configuration"){A.modules.reports?.setConfigSection?.(configSection);toggleReportConfigMenu(true);}}
    const heading=$("#page-title");if(heading)heading.textContent=view==="settings"?({templates:"Report Templates",configuration:"Report Configuration","configuration-layout":"Report Layout Settings","configuration-pad":"Pad / Letterhead Settings","configuration-machines":"Machine Name Settings","configuration-signature":"Signature Settings","configuration-footer":"Footer Settings",ultrasound:"Ultrasound Signatory",application:"Application Settings",invoice:"Invoice Settings"}[settingsPage||"templates"]||"Settings"):(titles[view]||"Dashboard");
    if(view==="analytics")toggleAnalyticsMenu(true);
    if(view==="accounts"){toggleAccountsMenu(true);A.modules.accountsReports?.setTab?.(accountsTab||"transactions");}
    if(view==="user-management"){toggleUserManagementMenu(true);A.modules.users?.setTab?.(userTab||"users");}
    closeSidebar();
    // Navigation must succeed even if a section's data refresh fails.
    try{
      const m=A.modules||{};
      if(view==="patients")m.patients?.load?.();
      else if(view==="test-catalog")m.catalog?.render?.();\n      else if(view==="health-packages")m.healthPackages?.load?.();\n      else if(view==="new-invoice")m.healthPackages?.refreshInvoicePackages?.();
      else if(view==="doctors")m.doctors?.render?.();
      else if(view==="referrers")m.referrers?.render?.();
      else if(view==="results")m.results?.load?.();
      else if(view==="reports"||view==="ultrasound-reports")m.reports?.load?.();
      else if(view==="analytics"){if(analyticsTab)m.analytics?.setTab?.(analyticsTab);m.analytics?.load?.();}
      else if(view==="reagents")m.reagents?.load?.();
      else if(view==="accounts"){m.accounts?.load?.();m.accountsReports?.load?.();}
      else if(view==="hr")m.accounts?.load?.();
      else if(view==="dashboard")m.dashboard?.render?.();
    }catch(err){console.error("Satata navigation section refresh failed:",err);A.showNotice?.("Section opened, but its data could not refresh. Check the connection and try Refresh.","error");}
  }
  function applySettingsPage(page){
    const allowed=["templates","configuration","ultrasound","application","invoice"];
    const selected=allowed.includes(page)?page:"templates";
    // Update every settings panel explicitly; do not couple submenu rendering to report-data loading.
    for(const name of allowed){const panel=$("#settings-page-"+name);if(panel)panel.hidden=(name!==selected);}
    const activePanel=$("#settings-page-"+selected);
    if(activePanel)activePanel.hidden=false;
    const labels={templates:"Report Templates",configuration:"Report Configuration",ultrasound:"Ultrasound Signatory",application:"Application Settings",invoice:"Invoice Settings"};
    const heading=$("#page-title");if(heading)heading.textContent=labels[selected]||"Settings";
  }
  function toggleReportConfigMenu(expand){
    const button=$('[data-config-toggle="true"]'),submenu=$("#report-config-submenu");
    if(!button||!submenu)return false;
    const next=typeof expand==="boolean"?expand:button.getAttribute("aria-expanded")!=="true";
    button.setAttribute("aria-expanded",String(next));submenu.hidden=!next;button.classList.toggle("submenu-open",next);
    const chevron=button.querySelector(".nav-chevron");if(chevron)chevron.textContent=next?"▾":"▸";return next;
  }
  function toggleAnalyticsMenu(expand){
    const button=$('[data-analytics-toggle="true"]'),submenu=$("#analytics-submenu");
    if(!button||!submenu)return false;
    const next=typeof expand==="boolean"?expand:button.getAttribute("aria-expanded")!=="true";
    button.setAttribute("aria-expanded",String(next));submenu.hidden=!next;
    button.classList.toggle("submenu-open",next);
    const chevron=button.querySelector(".nav-chevron");if(chevron)chevron.textContent=next?"▾":"▸";
    return next;
  }
  function toggleAccountsMenu(expand){
    const button=$('[data-accounts-toggle="true"]'),submenu=$("#accounts-submenu");
    if(!button||!submenu)return false;
    const next=typeof expand==="boolean"?expand:button.getAttribute("aria-expanded")!=="true";
    button.setAttribute("aria-expanded",String(next));submenu.hidden=!next;button.classList.toggle("submenu-open",next);
    const chevron=button.querySelector(".nav-chevron");if(chevron)chevron.textContent=next?"▾":"▸";
    return next;
  }
  function toggleUserManagementMenu(expand){
    const button=$('[data-user-toggle="true"]'),submenu=$("#user-management-submenu");
    if(!button||!submenu)return false;
    const next=typeof expand==="boolean"?expand:button.getAttribute("aria-expanded")!=="true";
    button.setAttribute("aria-expanded",String(next));submenu.hidden=!next;button.classList.toggle("submenu-open",next);
    const chevron=button.querySelector(".nav-chevron");if(chevron)chevron.textContent=next?"▾":"▸";
    return next;
  }
  function handleDocumentClick(e){
    const target=e.target instanceof Element?e.target:null;if(!target)return;
    const configToggle=target.closest('.nav-item[data-config-toggle="true"]');
    if(configToggle){e.preventDefault();toggleReportConfigMenu();return;}
    const analyticsToggle=target.closest('.nav-item[data-analytics-toggle="true"]');
    if(analyticsToggle){e.preventDefault();const expanded=toggleAnalyticsMenu();if(expanded)go("analytics",null,"tests");return;}
    const accountsToggle=target.closest('.nav-item[data-accounts-toggle="true"]');
    if(accountsToggle){e.preventDefault();const expanded=toggleAccountsMenu();if(expanded)go("accounts",null,null,"transactions");return;}
    const userToggle=target.closest('.nav-item[data-user-toggle="true"]');
    if(userToggle){e.preventDefault();const expanded=toggleUserManagementMenu();if(expanded)go("user-management",null,null,null,"users");return;}
    const item=target.closest(".nav-item[data-view]");
    if(item){
      e.preventDefault();
      // Read submenu targets explicitly and switch the report tab before refreshing data.
      const view=item.getAttribute("data-view");
      const analyticsTab=item.getAttribute("data-analytics-tab");
      const accountsTab=item.getAttribute("data-accounts-tab");
      const settingsPage=item.getAttribute("data-settings-page");
      const userTab=item.getAttribute("data-user-tab");
      go(view,settingsPage,analyticsTab,accountsTab,userTab);
      return;
    }
    const shortcut=target.closest("[data-go]");
    if(shortcut){e.preventDefault();go(shortcut.dataset.go);return;}
    const sidebar=$("#sidebar"),menu=$("#mobile-menu");
    if(sidebar?.classList.contains("open")&&!target.closest("#sidebar")&&!target.closest("#mobile-menu"))closeSidebar();
  }
  function init(){
    if(initialized)return;initialized=true;
    A.go=go;
    // Capture-phase delegation survives child handlers and works for touch-generated clicks.
    document.addEventListener("click",handleDocumentClick,true);
    $("#mobile-menu")?.addEventListener("click",e=>{e.preventDefault();$("#sidebar")?.classList.contains("open")?closeSidebar():openSidebar();});
    $("#sidebar-overlay")?.addEventListener("click",e=>{e.preventDefault();closeSidebar();});
    document.addEventListener("keydown",e=>{if(e.key==="Escape")closeSidebar();});
    window.addEventListener("resize",()=>{if(window.matchMedia("(min-width: 821px)").matches)closeSidebar();});
    const applyTheme=theme=>{document.body.classList.toggle("dark",theme==="dark");const toggle=$("#theme-toggle");if(toggle){toggle.setAttribute("aria-pressed",String(theme==="dark"));toggle.setAttribute("aria-label",theme==="dark"?"Switch to light mode":"Switch to dark mode");}try{localStorage.setItem("satata-theme",theme);}catch(_){}};$("#theme-toggle")?.addEventListener("click",()=>applyTheme(document.body.classList.contains("dark")?"light":"dark"));
    try{applyTheme(localStorage.getItem("satata-theme")==="dark"?"dark":"light");}catch(_){document.body.classList.remove("dark");}
  }
  A.register("navigation",{init,go});
  // Initialize independently of the main app boot sequence so a failure in another
  // module cannot silently leave every sidebar item inert.
  if(document.readyState==="loading")document.addEventListener("DOMContentLoaded",init,{once:true});else init();
})();