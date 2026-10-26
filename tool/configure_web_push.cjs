// Firebase client configuration is public. Never write server credentials here.
const fs = require('node:fs');
const path = require('node:path');
const root = path.resolve(__dirname, '..');
const env = Object.fromEntries(fs.readFileSync(path.join(root, '.env'), 'utf8').split(/\r?\n/)
  .filter(line => line.trim() && !line.trim().startsWith('#'))
  .map(line => {
    const index = line.indexOf('=');
    return [line.slice(0, index).trim(), line.slice(index + 1).trim().replace(/^(['"])(.*)\1$/, '$2')];
  }));
const fields = { apiKey: 'FIREBASE_WEB_API_KEY', appId: 'FIREBASE_WEB_APP_ID',
  projectId: 'FIREBASE_PROJECT_ID', messagingSenderId: 'FIREBASE_MESSAGING_SENDER_ID',
  authDomain: 'FIREBASE_AUTH_DOMAIN', storageBucket: 'FIREBASE_STORAGE_BUCKET' };
const config = {};
for (const [field, key] of Object.entries(fields)) {
  if (!env[key]) throw new Error(`Missing ${key} in .env`);
  config[field] = env[key];
}
fs.writeFileSync(path.join(root, 'web/firebase-messaging-config.js'),
  '// Generated from public Firebase client identifiers.\nself.TUBERYA_FIREBASE_CONFIG = ' + JSON.stringify(config) + ';\n');
console.log('Web push service-worker configuration generated.');
