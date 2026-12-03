// Fase 7 · Prueba de carga contra /api (≥ 3 minutos).
// Uso: k6 run -e BASE_URL=http://<alb-dns> load-test/k6-api.js
import http from 'k6/http';
import { check, sleep } from 'k6';

const BASE = __ENV.BASE_URL || 'http://localhost:8080';

export const options = {
  stages: [
    { duration: '30s', target: 20 },  // calentamiento
    { duration: '3m',  target: 60 },  // carga sostenida (≥ 3 min)
    { duration: '10s', target: 0 },   // fin: se observa el descenso de réplicas
  ],
  thresholds: {
    http_req_failed: ['rate<0.02'],
    http_req_duration: ['p(95)<1500'],
  },
};

export default function () {
  const r = http.get(`${BASE}/api/burn?ms=40`);
  check(r, { 'status 200': (x) => x.status === 200 });
  const l = http.get(`${BASE}/api/products`);
  check(l, { 'lista 200': (x) => x.status === 200 });
  sleep(0.1);
}
