// 通用小工具：POST JSON + 统一提示
async function postJSON(url, data) {
  const r = await fetch(url, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify(data || {})
  });
  const j = await r.json().catch(() => ({ ok: false, msg: '返回不是 JSON' }));
  return j;
}

function toast(msg, ok = true) {
  const d = document.createElement('div');
  d.className = 'flash ' + (ok ? 'ok' : 'err');
  d.textContent = msg;
  d.style.position = 'fixed';
  d.style.right = '24px';
  d.style.bottom = '24px';
  d.style.zIndex = 999;
  d.style.boxShadow = '0 6px 20px rgba(0,0,0,.15)';
  document.body.appendChild(d);
  setTimeout(() => d.remove(), 4200);
}

// 处方状态文案与颜色
const STATUS_CLASS = {
  '待审': 'wait', '已审': 'audit', '已调剂': 'done',
  '已煎': 'done', '已发货': 'ship', '已退': 'back'
};
