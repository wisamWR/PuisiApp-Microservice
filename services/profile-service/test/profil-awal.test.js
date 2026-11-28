import { test } from 'node:test';
import assert from 'node:assert/strict';
import { buatProfilAwal } from '../src/profil.js';

async function jalankan(payload) {
  const kueri = [];
  const tx = { query: async (sql, params) => kueri.push(params) };
  await buatProfilAwal({ aggregate_id: 'u-1', payload }, { tx });
  return kueri[0];
}

test('profil awal memakai display_name dari formulir daftar', async () => {
  assert.deepEqual(await jalankan({ username: 'rina', display_name: ' Rina Puspita ' }), ['u-1', 'rina', 'Rina Puspita']);
});

test('event lama tanpa display_name memakai username', async () => {
  assert.deepEqual(await jalankan({ username: 'rina' }), ['u-1', 'rina', 'rina']);
  assert.deepEqual(await jalankan({ username: 'rina', display_name: '  ' }), ['u-1', 'rina', 'rina']);
});
