# CROWN CASINO — online demo starter

Node.js + Express + SQLite starter. Includes:
- Registration and login with bcrypt password hashing
- HttpOnly signed session cookie
- Basic rate limiting and security headers
- Unique referral codes and invited-user counts
- Existing CROWN CASINO frontend served from the same origin

## Run locally
1. Install Node.js 20+.
2. Copy `.env.example` to `.env` and set a long random `JWT_SECRET`.
3. Install dependencies: `npm install`
4. Export environment variables from `.env` (or use your hosting provider's environment settings).
5. Start: `npm start`
6. Open `http://localhost:3000`

Generate a secret with:
`node -e "console.log(require('crypto').randomBytes(48).toString('hex'))"`

## Deployment
Upload this folder to your Node.js host, run `npm install`, set `JWT_SECRET`, `NODE_ENV=production`, and `PORT` as required by the host, then run `npm start`. Use HTTPS. Persist the SQLite file on a durable volume and back it up. For multiple server instances, replace SQLite with a managed database and use a shared session/token strategy.

## Important scope
This is a demo foundation, not a finished production casino. Current game balances and outcomes in the browser are still local demo behavior; they are not yet authoritative server-side. The referral API tracks who registered with whose code but does not issue rewards. Do not use client-side game results to credit balances. Before any real-money or regulated gambling use, obtain jurisdiction-specific legal review, licensing, age/identity controls, AML controls, audited RNG, and compliant payments. This starter is intentionally virtual-token-only.
