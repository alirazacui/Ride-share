// RideShare admin panel — small helpers (no framework needed).
(function () {
  // Live clock in Pakistan time.
  const clock = document.getElementById('pkt-clock');
  if (clock) {
    const fmt = new Intl.DateTimeFormat('en-PK', {
      timeZone: 'Asia/Karachi', hour: 'numeric', minute: '2-digit',
    });
    const tick = () => { clock.textContent = fmt.format(new Date()); };
    tick();
    setInterval(tick, 15000);
  }

  // Lightbox for document pictures: <a class="thumb" data-lightbox="caption" href="full.jpg">
  const box = document.createElement('div');
  box.className = 'lightbox';
  box.innerHTML = '<button class="close" aria-label="Close">&times;</button><img alt=""><div class="cap"></div>';
  document.body.appendChild(box);
  const close = () => box.classList.remove('open');
  box.addEventListener('click', (e) => { if (e.target === box || e.target.classList.contains('close')) close(); });
  document.addEventListener('keydown', (e) => { if (e.key === 'Escape') close(); });
  document.querySelectorAll('[data-lightbox]').forEach((a) => {
    a.addEventListener('click', (e) => {
      e.preventDefault();
      box.querySelector('img').src = a.getAttribute('href');
      box.querySelector('img').alt = a.dataset.lightbox;
      box.querySelector('.cap').textContent = a.dataset.lightbox;
      box.classList.add('open');
    });
  });

  // Reason dialog: <button data-reason-action="/url/" data-reason-title="Reject profile" data-danger>
  const dialog = document.getElementById('reason-dialog');
  if (dialog) {
    const form = dialog.querySelector('form');
    document.querySelectorAll('[data-reason-action]').forEach((btn) => {
      btn.addEventListener('click', () => {
        form.action = btn.dataset.reasonAction;
        dialog.querySelector('h3').textContent = btn.dataset.reasonTitle || 'Reason';
        dialog.querySelector('.hint').textContent = btn.dataset.reasonHint || '';
        const submit = form.querySelector('button[type=submit]');
        submit.textContent = btn.dataset.reasonConfirm || 'Confirm';
        submit.className = 'btn ' + ('danger' in btn.dataset ? 'danger' : '');
        form.reset();
        dialog.showModal();
        form.querySelector('textarea').focus();
      });
    });
    dialog.querySelector('[data-close]').addEventListener('click', () => dialog.close());
  }

  // Confirm before simple destructive POSTs: <form data-confirm="Are you sure?">
  document.querySelectorAll('form[data-confirm]').forEach((f) => {
    f.addEventListener('submit', (e) => { if (!confirm(f.dataset.confirm)) e.preventDefault(); });
  });
})();

// SOS alarm: every page asks for open emergencies, so an admin never has to refresh.
(() => {
  const alarm = document.getElementById('sos-alarm');
  if (!alarm) return;
  const count = document.getElementById('sos-count');
  const title = document.title;
  let latest = null;
  async function check() {
    try {
      const res = await fetch(alarm.dataset.poll, { headers: { Accept: 'application/json' } });
      if (!res.ok || res.redirected) return;
      const data = await res.json();
      alarm.style.display = data.open ? '' : 'none';
      count.hidden = !data.open;
      count.textContent = data.open;
      document.title = data.open ? `(${data.open}) SOS! ${title}` : title;
      // Show the new emergency itself when the admin is already on that page.
      const typing = document.querySelector('dialog[open]');
      if (latest !== null && data.latest > latest && !typing
          && location.pathname === alarm.pathname) location.reload();
      latest = Math.max(latest || 0, data.latest);
    } catch (_) { /* offline: try again next time */ }
  }
  check();
  setInterval(check, 10000);
})();

/* Email templates: a preview that follows the typing, and buttons that add values. */
document.querySelectorAll('form[data-mail-preview]').forEach((form) => {
  const frame = document.querySelector('.mail-preview iframe');
  let timer, last = 0;
  const show = async () => {
    const mine = ++last;
    const res = await fetch(form.dataset.mailPreview, { method: 'POST', body: new FormData(form) });
    const html = await res.text();
    if (res.ok && mine === last) frame.srcdoc = html;
  };
  const later = () => { clearTimeout(timer); timer = setTimeout(show, 300); };
  form.addEventListener('input', later);
  form.querySelectorAll('[data-insert]').forEach((button) => button.addEventListener('click', () => {
    const body = form.elements.body;
    body.setRangeText(button.dataset.insert, body.selectionStart, body.selectionEnd, 'end');
    body.focus();
    later();
  }));
  show();
});
