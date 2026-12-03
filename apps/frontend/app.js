const $ = (id) => document.getElementById(id);

async function load() {
  try {
    const res = await fetch('/api/products');
    const data = await res.json();
    $('api-version').textContent = data.version;
    $('count').textContent = `(${data.count})`;
    $('rows').innerHTML = data.items.map((p) =>
      `<tr><td>${p.id}</td><td>${escapeHtml(p.name)}</td><td>S/ ${p.price.toFixed(2)}</td>` +
      `<td>${new Date(p.created_at).toLocaleString('es-PE')}</td></tr>`).join('');
  } catch (e) {
    $('msg').textContent = 'No se pudo cargar el catálogo';
    $('msg').className = 'err';
  }
}

function escapeHtml(s) {
  return s.replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
}

$('form').addEventListener('submit', async (ev) => {
  ev.preventDefault();
  const res = await fetch('/api/products', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ name: $('name').value, price: $('price').value }),
  });
  const data = await res.json();
  $('msg').textContent = res.ok ? `Producto #${data.id} guardado` : (data.error || 'Error');
  $('msg').className = res.ok ? 'ok' : 'err';
  if (res.ok) { $('form').reset(); load(); }
});

load();
