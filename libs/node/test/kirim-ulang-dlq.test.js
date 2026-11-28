import { test } from 'node:test';
import assert from 'node:assert/strict';
import { kirimUlangDlq, propertiKirimUlang, HEADER_PERCOBAAN } from '../src/index.js';

test('propertiKirimUlang membuang header riwayat kegagalan, header lain tetap', () => {
  const p = propertiKirimUlang({
    messageId: 'm1',
    type: 'user.registered',
    headers: { [HEADER_PERCOBAAN]: 3, 'x-death': [{}], 'x-delay': 8000, correlation_id: 'c1' },
  });
  assert.equal(p.messageId, 'm1');
  assert.equal(p.persistent, true);
  assert.deepEqual(p.headers, { correlation_id: 'c1' });
});

function chPalsu(isi) {
  const dlq = [...isi];
  const terbit = [];
  return {
    terbit,
    acked: 0,
    async checkQueue() {
      return { messageCount: dlq.length };
    },
    async get() {
      return dlq.shift() ?? false;
    },
    publish(ex, rk, body, opsi, cb) {
      terbit.push({ ex, rk, body: body.toString(), opsi });
      // pesan yang gagal lagi kembali ke DLQ; tidak boleh diproses lagi di putaran ini
      dlq.push({ content: body, properties: opsi });
      cb(null);
    },
    ack() {
      this.acked += 1;
    },
    nack() {},
  };
}

test('kirimUlangDlq menerbitkan ke antrean utama lewat default exchange, sekali per pesan awal', async () => {
  const ch = chPalsu([
    { content: Buffer.from('a'), properties: { headers: { [HEADER_PERCOBAAN]: 3 } } },
    { content: Buffer.from('b'), properties: { headers: {} } },
  ]);
  const n = await kirimUlangDlq(ch, 'q.comment-service');
  assert.equal(n, 2);
  assert.equal(ch.acked, 2);
  assert.deepEqual(ch.terbit.map((t) => [t.ex, t.rk, t.body]), [
    ['', 'q.comment-service', 'a'],
    ['', 'q.comment-service', 'b'],
  ]);
  assert.equal(ch.terbit[0].opsi.headers[HEADER_PERCOBAAN], undefined);
});

test('kirimUlangDlq menghormati batas', async () => {
  const ch = chPalsu([
    { content: Buffer.from('a'), properties: {} },
    { content: Buffer.from('b'), properties: {} },
  ]);
  assert.equal(await kirimUlangDlq(ch, 'q.x', { batas: 1 }), 1);
});
