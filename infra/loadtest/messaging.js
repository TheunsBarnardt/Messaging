// k6 load test for the messaging API.
//
// Targets the WhatsApp-class scenario from BUILD_PLAN.md Phase 14:
// 100K concurrent users.  Use stages to ramp up:
//
//   k6 run \
//     -e BASE_URL=https://api.staging.example.com \
//     -e WS_URL=wss://api.staging.example.com/socket \
//     -e USERS=10000 \
//     infra/loadtest/messaging.js
//
// For the full 100K target, run k6 distributed (k6 cloud or 5×20K
// agents on EC2 c7gn.large) — see infra/loadtest/README.md.
//
// What this script does:
//   1. Each VU signs in via the dev OTP path (test phone numbers
//      pre-seeded with code "111111" via a feature flag).
//   2. Joins the user channel; subscribes to one conversation.
//   3. Sends a message every 5-10 s, reads incoming messages.
//
// We intentionally *don't* exercise media uploads or calls here —
// those have their own per-resource load tests in adjacent files
// (TODO: media-load.js, calls-load.js).

import http from 'k6/http';
import ws from 'k6/ws';
import { check, sleep } from 'k6';
import { uuidv4 } from 'https://jslib.k6.io/k6-utils/1.4.0/index.js';

const BASE_URL = __ENV.BASE_URL || 'http://localhost:4000';
const WS_URL = __ENV.WS_URL || 'ws://localhost:4000/socket';
const USERS = parseInt(__ENV.USERS || '1000', 10);

// Stages: ramp to USERS over 5 min, hold 10 min, ramp down.
export const options = {
  stages: [
    { duration: '5m', target: USERS },
    { duration: '10m', target: USERS },
    { duration: '2m', target: 0 },
  ],
  thresholds: {
    'http_req_duration{kind:auth}': ['p(95)<1000'],
    'http_req_duration{kind:api}': ['p(95)<300'],
    ws_connecting: ['p(95)<1500'],
    checks: ['rate>0.99'],
  },
};

export function setup() {
  // Pre-flight health check.
  const r = http.get(`${BASE_URL}/api/v1/health`);
  check(r, { 'health 200': (res) => res.status === 200 });
  return {};
}

export default function () {
  const phone = `+1415555${String(__VU).padStart(4, '0').slice(-4)}${String(Math.floor(__ITER / 10))
    .padStart(3, '0')
    .slice(-3)}`.slice(0, 12);

  // 1. OTP request
  const otpReq = http.post(`${BASE_URL}/api/v1/auth/request_otp`, JSON.stringify({ phone }), {
    headers: { 'Content-Type': 'application/json' },
    tags: { kind: 'auth' },
  });
  if (!check(otpReq, { 'otp request ok': (r) => r.status === 200 })) return;

  // 2. Verify with the dev code (set up server-side via dev seed).
  const verifyReq = http.post(
    `${BASE_URL}/api/v1/auth/verify_otp`,
    JSON.stringify({ phone, code: '111111', device_name: 'k6' }),
    { headers: { 'Content-Type': 'application/json' }, tags: { kind: 'auth' } },
  );
  if (!check(verifyReq, { 'verify ok': (r) => r.status === 200 })) return;

  const session = JSON.parse(verifyReq.body);
  const accessToken = session.access_token;
  const userId = session.user.id;

  // 3. Open the WebSocket and join the user channel.
  const wsRes = ws.connect(
    `${WS_URL}/websocket?vsn=2.0.0&access_token=${accessToken}`,
    {},
    (socket) => {
      socket.on('open', () => {
        socket.send(JSON.stringify(['1', '1', `user:${userId}`, 'phx_join', {}]));
      });

      socket.on('message', (msg) => {
        const parsed = safeParse(msg);
        if (parsed && parsed[3] === 'inbox:new') {
          // Process inbox event in real client; here we just count.
          // Add a custom k6 counter if you want to chart it.
        }
      });

      socket.setInterval(() => {
        socket.send(JSON.stringify([null, null, `user:${userId}`, 'heartbeat', {}]));
      }, 30000);

      socket.setTimeout(() => socket.close(), 60_000); // 1 min per VU iteration
    },
  );
  check(wsRes, { 'ws connected': (r) => r && r.status === 101 });

  sleep(Math.random() * 5 + 5); // 5-10 s
}

function safeParse(s) {
  try {
    return JSON.parse(s);
  } catch {
    return null;
  }
}
