const fs = require('node:fs');
const path = require('node:path');
const binary = process.argv[2];
if (!binary) throw Error('Usage: node assert-share-privacy.cjs <binary>');
const data = fs.readFileSync(binary);
const text = data.toString('utf8');
const forbidden = [
  ['macOS-user-home', /\/Users\/[^/\s\x00"'<>]+\//],
  ['Linux-user-home', /\/home\/[^/\s\x00"'<>]+\//],
  ['Windows-user-home', /[A-Za-z]:\\Users\\[^\\\s\x00"'<>]+\\/],
  ['private-key', /-----BEGIN (?:RSA |EC |OPENSSH |DSA )?PRIVATE KEY-----/],
  ['github-token', /(?:gh[pousr]_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,})/],
  ['slack-token', /\bxox[baprs]-[A-Za-z0-9-]{15,}/]
];
const findings = forbidden.filter(([, pattern]) => pattern.test(text)).map(([name]) => name);
if (findings.length) throw Error(`Share privacy check failed (${path.basename(binary)}): ${findings.join(', ')}; rebuild with path remapping instead of patching executable strings`);
console.log(`share privacy checks passed: ${path.basename(binary)}`);
