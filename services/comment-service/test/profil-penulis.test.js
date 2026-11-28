import { test } from 'node:test';
import assert from 'node:assert/strict';
import { ambilProfil, lengkapiProfil } from '../src/profil-penulis.js';

const ID_A = '11111111-1111-4111-8111-111111111111';
const ID_B = '22222222-2222-4222-8222-222222222222';
const ID_C = '33333333-3333-4333-8333-333333333333';

const balas = (status, data) => async () => ({ ok: status === 200, status, json: async () => data });

test('ambilProfil memakai display_name, jatuh ke username bila kosong', async () => {
  assert.deepEqual(
    await ambilProfil(ID_A, { fetchFn: balas(200, { username: 'penyair01', display_name: 'Penyair Satu' }) }),
    { username: 'penyair01', display_name: 'Penyair Satu' },
  );
  assert.deepEqual(
    await ambilProfil(ID_A, { fetchFn: balas(200, { username: 'penyair01', display_name: ' ' }) }),
    { username: 'penyair01', display_name: 'penyair01' },
  );
});

test('ambilProfil mengembalikan null untuk 404, galat jaringan, atau id bukan UUID', async () => {
  assert.equal(await ambilProfil(ID_A, { fetchFn: balas(404, {}) }), null);
  assert.equal(await ambilProfil(ID_A, { fetchFn: async () => { throw new Error('ECONNREFUSED'); } }), null);
  let dipanggil = false;
  assert.equal(await ambilProfil('bukan-uuid', { fetchFn: async () => { dipanggil = true; } }), null);
  assert.equal(dipanggil, false);
});

function dbPalsu(adaAwal = []) {
  const ada = new Set(adaAwal);
  const disisip = [];
  return {
    disisip,
    async query(sql, params) {
      if (sql.startsWith('SELECT')) return { rows: params[0].filter((id) => ada.has(id)).map((user_id) => ({ user_id })) };
      ada.add(params[0]);
      disisip.push(params);
      return { rowCount: 1 };
    },
  };
}

test('lengkapiProfil hanya mengambil id yang belum ada, dan id gagal tidak dicoba lagi segera', async () => {
  const db = dbPalsu([ID_A]);
  const diminta = [];
  const fetchFn = async (url) => {
    diminta.push(url);
    if (url.endsWith(ID_C)) return { ok: false, status: 404, json: async () => ({}) };
    return { ok: true, status: 200, json: async () => ({ username: 'b', display_name: 'Bee' }) };
  };
  assert.equal(await lengkapiProfil(db, [ID_A, ID_B, ID_B, ID_C], { fetchFn }), 1);
  assert.deepEqual(db.disisip, [[ID_B, 'b', 'Bee']]);
  assert.equal(diminta.length, 2);

  diminta.length = 0;
  assert.equal(await lengkapiProfil(db, [ID_C], { fetchFn }), 0);
  assert.equal(diminta.length, 0);
});
