/* Les Petits Détails de l'Art — service worker (owner PWA).
   Push notifications for new orders. No caching of the page itself:
   the site must always show the fresh menu, so the worker only
   handles push + notification clicks. */
self.addEventListener("push", function (e) {
  var data = {};
  try { data = e.data ? e.data.json() : {}; } catch (_) { data = {}; }
  var title = data.title || "طلبية جديدة — Les Petits Détails";
  var body = data.body || "وصلاتك طلبية جديدة في الموقع — افتحي لوحة المالكة باش تشوفيها.";
  e.waitUntil(
    self.registration.showNotification(title, {
      body: body,
      icon: "icon-192.png",
      badge: "icon-192.png",
      tag: "lpd-order",
      renotify: true,
      vibrate: [200, 100, 200],
      data: { url: "owner.html" }
    })
  );
});

self.addEventListener("notificationclick", function (e) {
  e.notification.close();
  var url = (e.notification.data && e.notification.data.url) || "owner.html";
  e.waitUntil(
    clients.matchAll({ type: "window", includeUncontrolled: true }).then(function (list) {
      for (var i = 0; i < list.length; i++) {
        if ("focus" in list[i]) return list[i].focus();
      }
      if (clients.openWindow) return clients.openWindow(url);
    })
  );
});
