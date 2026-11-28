#!/usr/bin/env node
/**
 * Kirim ulang isi q.<layanan>.dlq ke q.<layanan> (docs/runbook.md "Kirim ulang DLQ").
 * Variabel: ANTREAN (wajib, mis. q.comment-service), BATAS (opsional), RABBITMQ_* / AMQP_URL.
 */
import { hubungkan, buatLogger, kirimUlangDlq } from '../src/index.js';

const log = buatLogger();
const antrean = process.env.ANTREAN;
if (!antrean) throw new Error('ANTREAN belum diisi, mis. ANTREAN=q.comment-service');

const koneksi = await hubungkan({ log, keluarSaatPutus: false });
const ch = await koneksi.createConfirmChannel();
const jumlah = await kirimUlangDlq(ch, antrean, {
  batas: process.env.BATAS ? Number(process.env.BATAS) : undefined,
  log,
});
log.info('DLQ selesai dikirim ulang', { antrean, jumlah });
await ch.close().catch(() => {});
await koneksi.close().catch(() => {});
