const CACHE_NAME = "satata-lab-shell-v288";
const SHELL = [
  "/", "/index.html", "/manifest.json", "/assets/css/style.css", "/assets/icons/satata-lab.svg",
  "/assets/js/config.js", "/assets/js/core.js", "/assets/js/vendor/qrcode.min.js", "/assets/js/auth.js", "/assets/js/users.js",
  "/assets/js/navigation.js", "/assets/js/dashboard.js", "/assets/js/invoice.js",
  "/assets/js/patients.js", "/assets/js/results.js", "/assets/js/reagents.js", "/assets/js/reports.js",
  "/assets/js/test-catalog.js", "/assets/js/health-packages.js", "/assets/js/doctors.js", "/assets/js/referrers.js", "/assets/js/analytics.js", "/assets/js/accounts-reports.js", "/assets/js/app.js"
];
self.addEventListener("install", event => {
  // One missing optional shell asset must not prevent the updated worker from activating.
  event.waitUntil(
    caches.open(CACHE_NAME)
      .then(cache => Promise.allSettled(SHELL.map(url => cache.add(url))))
      .then(() => self.skipWaiting())
  );
});
self.addEventListener("activate", event => {
  event.waitUntil(
    caches.keys()
      .then(keys => Promise.all(keys.filter(key => key.startsWith("satata-lab-shell-")).map(key => caches.delete(key))))
      .then(() => self.clients.claim())
  );
});
self.addEventListener("fetch", event => {
  const request = event.request;
  if (request.method !== "GET" || new URL(request.url).origin !== self.location.origin) return;
  event.respondWith(
    fetch(request).then(response => {
      if (response && response.ok) {
        const copy = response.clone();
        caches.open(CACHE_NAME).then(cache => cache.put(request, copy)).catch(() => {});
      }
      return response;
    }).catch(() => caches.match(request).then(cached => cached || (request.mode === "navigate" ? caches.match("/index.html") : Response.error())))
  );
});