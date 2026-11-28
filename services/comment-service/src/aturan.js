export function uuidValid(id) {
  const polaUUID =
    /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

  return typeof id === 'string' && polaUUID.test(id);
}

export function bolehHapusKomentar(userId, pemilikId, userRole) {
  return (
    userId === pemilikId ||
    ['moderator', 'admin'].includes(userRole)
  );
}

// Batas halaman daftar komentar: OFFSET tetap jauh di bawah batas bigint.
export const HALAMAN_MAKS = 10000;

/** Nomor halaman dari query string: bilangan bulat 1..HALAMAN_MAKS, selain itu 1. */
export function nomorHalaman(nilai) {
  const n = Number(nilai);
  if (!Number.isInteger(n) || n < 1) return 1;
  return Math.min(n, HALAMAN_MAKS);
}

/**
 * Rapikan isi komentar. Tag HTML tidak dibuang: frontend (React) selalu
 * meng-escape teks, jadi "2 < 3" atau "<3" tetap tampil apa adanya dan aman.
 * Yang dibuang hanya karakter kontrol (selain baris baru dan tab).
 */
export function rapikanKomentar(teks) {
  if (typeof teks !== 'string') return '';
  // eslint-disable-next-line no-control-regex
  return teks.replace(/[\u0000-\u0008\u000B\u000C\u000E-\u001F\u007F]/g, '').trim();
}
