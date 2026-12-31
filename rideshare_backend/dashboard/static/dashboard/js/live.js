// Map of every live ride. Positions are fetched every 5 seconds; markers glide
// to their new place. All text from users is set with textContent, never as HTML.
(() => {
  const root = document.getElementById('live');
  const list = document.getElementById('live-list');
  const summary = document.getElementById('live-summary');
  const COLORS = { sos: '#c62828', moving: '#006b58', waiting: '#d97706' };

  const map = L.map('map').setView([30.3753, 69.3451], 5); // Pakistan
  L.tileLayer('https://tile.openstreetmap.org/{z}/{x}/{y}.png', { attribution: '© OpenStreetMap', maxZoom: 19, referrerPolicy: 'origin' }).addTo(map);

  const markers = new Map(); // key -> marker
  let rides = [];
  let selected = Number(root.dataset.focus) || null;
  let route = null;
  let fitted = false;

  const state = (r) => (r.sos ? 'sos' : r.status === 'IN_PROGRESS' ? 'moving' : 'waiting');
  const isOld = (p) => !p.live || p.seconds_ago > 60;
  function ago(s) {
    if (s < 60) return 'now';
    if (s < 3600) return `${Math.floor(s / 60)} min ago`;
    return `${Math.floor(s / 3600)} h ago`;
  }
  const seen = (r) => (r.driver.live ? `Location: ${ago(r.driver.seconds_ago)}` : 'No location shared yet');

  function el(tag, className, text) {
    const node = document.createElement(tag);
    if (className) node.className = className;
    if (text !== undefined) node.textContent = text;
    return node;
  }

  function place(key, p, className, color, label, onClick) {
    let marker = markers.get(key);
    const html = el('span', `dot ${className}${isOld(p) ? ' old' : ''}`);
    html.style.setProperty('--dot', color);
    const icon = L.divIcon({ className: 'live-dot', html, iconSize: [26, 26] });
    if (!marker) {
      marker = L.marker([p.lat, p.lng], { icon, title: label }).addTo(map);
      marker.bindTooltip(el('span', '', label));
      if (onClick) marker.on('click', onClick);
      markers.set(key, marker);
    } else {
      marker.setLatLng([p.lat, p.lng]).setIcon(icon).setTooltipContent(el('span', '', label));
    }
  }

  function drawMarkers() {
    const used = new Set();
    rides.forEach((r) => {
      const key = `ride-${r.id}`;
      used.add(key);
      place(key, r.driver, r.sos ? 'sos' : '', COLORS[state(r)], `#${r.id} ${r.driver.name}, ${r.plate}`, () => select(r.id));
      r.passengers.forEach((p) => {
        const pk = `passenger-${r.id}-${p.id}`;
        used.add(pk);
        place(pk, p, 'small', '#1d4ed8', `${p.name} is waiting (ride #${r.id})`);
      });
    });
    markers.forEach((marker, key) => { if (!used.has(key)) { marker.remove(); markers.delete(key); } });
  }

  function drawList() {
    list.replaceChildren();
    if (!rides.length) {
      list.append(el('div', 'empty', 'No ride is running right now. Rides appear here 30 minutes before they leave.'));
      return;
    }
    rides.forEach((r) => {
      const item = el('button', `live-item${r.id === selected ? ' active' : ''}`);
      item.type = 'button';
      const dot = el('i'); dot.style.background = COLORS[state(r)];
      const text = el('span', 'who');
      text.append(el('b', '', `${r.driver.name}${r.sos ? ' (SOS)' : ''}`), el('span', 'small', r.route),
        el('span', 'small muted', `${r.on_board} on board, ${r.waiting} waiting · ${seen(r)}`));
      item.append(dot, text);
      item.onclick = () => select(r.id);
      list.append(item);
    });
  }

  async function select(id) {
    selected = id;
    drawList();
    route?.remove(); route = null;
    const ride = rides.find((r) => r.id === id);
    if (!ride) return;
    try {
      const res = await fetch(`${root.dataset.url}${id}/`);
      if (!res.ok || res.redirected || selected !== id) return;
      const data = await res.json();
      route = L.layerGroup([L.polyline(data.path, { color: '#006b58', weight: 5, opacity: 0.8 }),
        ...data.stops.map((s) => L.circleMarker([s.lat, s.lng], { radius: 6, color: '#fff', weight: 2, fillColor: '#6f7975', fillOpacity: 1 }).bindTooltip(el('span', '', s.name)))]).addTo(map);
      map.fitBounds(L.latLngBounds(data.path).extend([ride.driver.lat, ride.driver.lng]), { padding: [40, 40], maxZoom: 15 });
      const link = el('a', 'btn sm ghost', 'Ride details'); link.href = data.url;
      const popup = el('div'); popup.append(el('b', '', `#${ride.id} ${ride.route}`), el('br'), document.createTextNode(`${ride.driver.name}, ${ride.driver.phone || 'no phone'}`), el('br'), link);
      const marker = markers.get(`ride-${id}`);
      if (marker) { marker.unbindPopup(); marker.bindPopup(popup).openPopup(); }
    } catch (_) { /* offline: the next tick tries again */ }
  }

  async function refresh() {
    try {
      const res = await fetch(root.dataset.url);
      if (!res.ok || res.redirected) throw new Error('unavailable');
      rides = (await res.json()).rides;
      const moving = rides.filter((r) => r.status === 'IN_PROGRESS').length;
      summary.textContent = `${moving} on the way, ${rides.length - moving} before departure. Updates by itself.`;
      drawMarkers(); drawList();
      if (!fitted && rides.length) {
        fitted = true;
        if (selected && rides.some((r) => r.id === selected)) select(selected);
        else map.fitBounds(rides.map((r) => [r.driver.lat, r.driver.lng]), { padding: [60, 60], maxZoom: 14 });
      }
    } catch (_) { summary.textContent = 'Connection lost. Trying again…'; }
  }
  refresh();
  setInterval(refresh, 5000);
})();
