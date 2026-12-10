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
