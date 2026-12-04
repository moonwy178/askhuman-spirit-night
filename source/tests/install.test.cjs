const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const crypto = require('node:crypto');
const { spawnSync } = require('node:child_process');

const packageRoot = path.resolve(process.argv[2]);
const installer = path.join(packageRoot, 'bin/ThemeInstaller');
const temporary = fs.mkdtempSync(path.join(os.tmpdir(), 'spirit-package-test-'));
const report = [];
const digest = filename => crypto.createHash('sha256').update(fs.readFileSync(filename)).digest('hex');
const binary = home => path.join(home, '.local/bin/AskHuman');
const config = home => path.join(home, '.askhuman/config.json');
const app = home => path.join(home, 'Applications/AskHuman.app');
const state = home => path.join(home, '.local/share/askhuman-spirit-night/install-state.json');
const readJSON = filename => JSON.parse(fs.readFileSync(filename, 'utf8'));
const manifest = readJSON(path.join(packageRoot, 'theme.json'));
const stylesheet = fs.readFileSync(path.join(packageRoot, manifest.popup.stylesheet), 'utf8');
for (const [name, value] of Object.entries(manifest.popup.tokens)) {
  assert.ok(stylesheet.includes(`--${name}: ${value};`), `Theme token mismatch: ${name}`);
}
assert.equal(manifest.launcher.buckets.length, 5);
for (const bucket of manifest.launcher.buckets) {
  assert.ok(fs.existsSync(path.join(packageRoot, manifest.launcher.resourceRoot, bucket.image)));
}
function write(filename, value) {
  fs.mkdirSync(path.dirname(filename), { recursive: true });
  fs.writeFileSync(filename, typeof value === 'string' ? value : JSON.stringify(value));
}
function execute(command, home, expected = 0, alternatePackage = packageRoot) {
  const result = spawnSync(installer, [command, '--package', alternatePackage, '--home', home], { encoding: 'utf8', timeout: 30000 });
  assert.equal(result.status, expected, result.stdout + result.stderr + String(result.error || ''));
  return result;
}
function test(name, scenario) {
  const home = path.join(temporary, name);
  fs.mkdirSync(home);
  scenario(home);
  report.push(name);
  console.log(`PASS ${name}`);
}

test('existing-config-and-rollback', home => {
  write(binary(home), 'original-cli');
  write(path.join(app(home), 'original.txt'), 'original-app');
  write(config(home), { general: { theme: 'light', popupTheme: 'default', alwaysOnTop: true }, channels: { example: { token: 'TEST_ONLY_NOT_A_REAL_TOKEN' } } });
  fs.chmodSync(config(home), 0o640);
  execute('install', home);
  assert.equal(digest(binary(home)), digest(path.join(packageRoot, 'payload/AskHuman')));
  const installed = readJSON(config(home));
  assert.equal(installed.general.popupTheme, 'spirit');
  assert.equal(installed.general.theme, 'light');
  assert.equal(installed.general.alwaysOnTop, true);
  assert.equal(installed.channels.example.token, 'TEST_ONLY_NOT_A_REAL_TOKEN');
  assert.equal(fs.statSync(config(home)).mode & 0o777, 0o640);
  assert.equal(fs.statSync(path.dirname(state(home))).mode & 0o777, 0o700);
  execute('install', home, 1);
  installed.channels.example.newSetting = 'keep-after-uninstall';
  write(config(home), installed);
  execute('uninstall', home);
  assert.equal(fs.readFileSync(binary(home), 'utf8'), 'original-cli');
  assert.equal(fs.readFileSync(path.join(app(home), 'original.txt'), 'utf8'), 'original-app');
  const restored = readJSON(config(home));
  assert.equal(restored.general.popupTheme, 'default');
  assert.equal(restored.channels.example.newSetting, 'keep-after-uninstall');
  assert.equal(readJSON(state(home)).status, 'uninstalled');
});

test('fresh-install-and-remove', home => {
  execute('install', home);
  assert.deepEqual(readJSON(config(home)), { general: { popupTheme: 'spirit' } });
  execute('uninstall', home);
  assert.equal(fs.existsSync(binary(home)), false);
  assert.equal(fs.existsSync(app(home)), false);
  assert.equal(fs.existsSync(config(home)), false);
});

test('manual-theme-choice-is-preserved', home => {
  write(config(home), { general: { theme: 'dark' } });
  execute('install', home);
  const changed = readJSON(config(home));
  changed.general.popupTheme = 'default';
  write(config(home), changed);
  execute('uninstall', home);
  assert.deepEqual(readJSON(config(home)), { general: { theme: 'dark', popupTheme: 'default' } });
});

test('invalid-json-is-not-overwritten', home => {
  write(config(home), '{not-json');
  execute('install', home, 1);
  assert.equal(fs.readFileSync(config(home), 'utf8'), '{not-json');
  assert.equal(fs.existsSync(binary(home)), false);
  assert.equal(fs.existsSync(state(home)), false);
});

test('invalid-general-is-not-overwritten', home => {
  write(config(home), { general: 'unexpected' });
  execute('install', home, 1);
  assert.equal(readJSON(config(home)).general, 'unexpected');
  assert.equal(fs.existsSync(binary(home)), false);
});

test('upgraded-binary-is-not-overwritten', home => {
  execute('install', home);
  write(binary(home), 'a-newer-custom-version');
  execute('uninstall', home, 1);
  assert.equal(fs.readFileSync(binary(home), 'utf8'), 'a-newer-custom-version');
  assert.equal(readJSON(config(home)).general.popupTheme, 'spirit');
  assert.equal(fs.existsSync(app(home)), true);
});

test('invalid-config-prevents-partial-uninstall', home => {
  execute('install', home);
  const installedDigest = digest(binary(home));
  write(config(home), '{broken');
  execute('uninstall', home, 1);
  assert.equal(digest(binary(home)), installedDigest);
  assert.equal(fs.existsSync(app(home)), true);
});

test('symlink-cli-is-restored', home => {
  const original = path.join(home, 'original-program');
  write(original, 'symlink-target');
  fs.mkdirSync(path.dirname(binary(home)), { recursive: true });
  fs.symlinkSync(original, binary(home));
  execute('install', home);
  assert.equal(fs.lstatSync(binary(home)).isSymbolicLink(), false);
  execute('uninstall', home);
  assert.equal(fs.lstatSync(binary(home)).isSymbolicLink(), true);
  assert.equal(fs.readlinkSync(binary(home)), original);
});

test('missing-backup-prevents-partial-uninstall', home => {
  write(binary(home), 'old-cli');
  execute('install', home);
  const installedDigest = digest(binary(home));
  fs.unlinkSync(path.join(path.dirname(state(home)), 'backup/AskHuman'));
  execute('uninstall', home, 1);
  assert.equal(digest(binary(home)), installedDigest);
  assert.equal(fs.existsSync(app(home)), true);
});

test('finder-metadata-does-not-break-verification', home => {
  const metadata = path.join(packageRoot, '.DS_Store');
  assert.equal(fs.existsSync(metadata), false);
  try {
    write(metadata, 'test-finder-metadata');
    execute('verify', home);
  } finally { fs.unlinkSync(metadata); }
});

test('tampered-theme-is-rejected', home => {
  const altered = path.join(home, 'altered-package');
  fs.cpSync(packageRoot, altered, { recursive: true });
  fs.appendFileSync(path.join(altered, 'theme.json'), '\n ');
  execute('install', home, 1, altered);
  assert.equal(fs.existsSync(binary(home)), false);
});

test('unlisted-file-is-rejected', home => {
  const altered = path.join(home, 'altered-package');
  fs.cpSync(packageRoot, altered, { recursive: true });
  write(path.join(altered, 'payload/unexpected'), 'unexpected');
  execute('install', home, 1, altered);
  assert.equal(fs.existsSync(binary(home)), false);
});

test('partial-install-failure-rolls-back', home => {
  write(binary(home), 'original-before-failure');
  write(path.join(home, 'Applications'), 'blocks-application-directory');
  write(config(home), { general: { popupTheme: 'default' }, preserve: true });
  execute('install', home, 1);
  assert.equal(fs.readFileSync(binary(home), 'utf8'), 'original-before-failure');
  assert.deepEqual(readJSON(config(home)), { general: { popupTheme: 'default' }, preserve: true });
  assert.equal(readJSON(state(home)).status, 'rolledBack');
});

test('spaces-and-unicode-用户', home => {
  const target = path.join(home, '用户 home with spaces');
  fs.mkdirSync(target);
  write(config(target), { channels: { keep: true } });
  execute('install', target);
  execute('uninstall', target);
  assert.deepEqual(readJSON(config(target)), { channels: { keep: true } });
});

const result = { passed: report.length, scenarios: report, testRoot: temporary, productionHomeModified: false };
assert.equal(spawnSync(installer, ['install', '--home'], { encoding: 'utf8' }).status, 1);
assert.equal(spawnSync(installer, ['install', '--home', '--package', packageRoot], { encoding: 'utf8' }).status, 1);
assert.equal(spawnSync(installer, ['install', '--unexpected', temporary], { encoding: 'utf8' }).status, 1);
console.log('PASS invalid arguments rejected');
fs.writeFileSync(process.env.SPIRIT_TEST_REPORT || path.join(temporary, 'results.json'), JSON.stringify(result, null, 2) + '\n');
console.log(JSON.stringify(result, null, 2));
