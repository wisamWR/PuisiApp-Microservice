/**
 * Kirim ulang pesan dari q.<layanan>.dlq ke q.<layanan> setelah penyebab
 * kegagalannya diperbaiki (mis. migrasi yang kurang). Lihat docs/runbook.md
 * "Kirim ulang DLQ".
 *
 * Hanya pesan yang ada saat mulai yang diproses (jumlah dari checkQueue), jadi
 * pesan yang gagal lagi dan kembali ke DLQ tidak membuat perulangan tanpa akhir.
 * Header hitungan percobaan dan x-death dibuang agar pesan mendapat 3 percobaan
 * baru. Konsumen idempoten (processed_event), jadi pesan yang ternyata sudah
 * diproses aman dikirim ulang.
 */
import { HEADER_PERCOBAAN } from './konsumen.js';
import { publishDenganKonfirmasi } from './publisher.js';

const HEADER_DIBUANG = new Set([
  HEADER_PERCOBAAN,
  'x-delay',
  'x-death',
  'x-first-death-exchange',
  'x-first-death-queue',
  'x-first-death-reason',
  'x-last-death-exchange',
  'x-last-death-queue',
  'x-last-death-reason',
  'x-delivery-count',
]);

/** Properti publish untuk pesan yang dikirim ulang (header riwayat kegagalan dibuang). */
export function propertiKirimUlang(properties = {}) {
  const headers = Object.fromEntries(
    Object.entries(properties.headers ?? {}).filter(([k]) => !HEADER_DIBUANG.has(k)),
  );
  return { ...properties, headers, persistent: true };
}

/**
 * @param {import('amqplib').ConfirmChannel} ch
 * @param {string} antrean  nama antrean utama, mis. q.comment-service
 * @param {{ batas?: number, log?: { info: Function } }} [opsi]
 * @returns {Promise<number>} jumlah pesan yang dikirim ulang
 */
export async function kirimUlangDlq(ch, antrean, opsi = {}) {
  const dlq = `${antrean}.dlq`;
  const { messageCount } = await ch.checkQueue(dlq);
  const target = Math.min(messageCount, opsi.batas ?? Number.POSITIVE_INFINITY);

  let dikirim = 0;
  while (dikirim < target) {
    const pesan = await ch.get(dlq, { noAck: false });
    if (!pesan) break;
    try {
      await publishDenganKonfirmasi(ch, '', antrean, pesan.content, propertiKirimUlang(pesan.properties));
    } catch (err) {
      ch.nack(pesan, false, true);
      throw err;
    }
    ch.ack(pesan);
    dikirim += 1;
    opsi.log?.info('pesan DLQ dikirim ulang', {
      message_id: pesan.properties?.messageId,
      type: pesan.properties?.type,
    });
  }
  return dikirim;
}
