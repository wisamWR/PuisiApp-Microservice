/**
 * Melengkapi proyeksi user_profiles untuk penulis komentar yang belum punya
 * baris, dengan membaca API publik profile-service (GET /api/profiles/{id}).
 *
 * Dibutuhkan karena proyeksi hanya terisi dari event user.registered /
 * user.profile.updated: akun yang terdaftar sebelum comment-service mengikat
 * event itu tidak pernah punya baris, sehingga namanya tampil sebagai UUID.
 *
 * Dipanggil secara lazy dari GET daftar komentar dan POST komentar, jadi
 * database lama terisi sendiri tanpa langkah manual. Baris yang sudah ada tidak
 * disentuh (ON CONFLICT DO NOTHING): event tetap menjadi sumber kebenaran.
 * Semua galat jaringan diabaikan (best-effort). Id yang gagal diambil (mis.
 * akun dihapus) tidak dicoba lagi selama JEDA_GAGAL_MS.
 */

const JEDA_GAGAL_MS = 5 * 60 * 1000;
/** @type {Map<string, number>} user_id -> waktu boleh dicoba lagi */
const gagalSampai = new Map();

const RE_UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

/**
 * @param {string} userId
 * @param {{ profileHost?: string, fetchFn?: typeof fetch, timeoutMs?: number }} [opsi]
 * @returns {Promise<{ username: string|null, display_name: string|null } | null>}
 */
export async function ambilProfil(userId, opsi = {}) {
  if (!RE_UUID.test(userId)) return null;
  const host = opsi.profileHost ?? process.env.PROFILE_HOST ?? 'profile-service:8080';
  const fetchFn = opsi.fetchFn ?? fetch;
  try {
    const res = await fetchFn(`http://${host}/api/profiles/${encodeURIComponent(userId)}`, {
      signal: AbortSignal.timeout(opsi.timeoutMs ?? 1500),
    });
    if (!res.ok) return null;
    const data = await res.json();
    const teks = (v) => (typeof v === 'string' && v.trim() ? v.trim() : null);
    const username = teks(data?.username);
    const displayName = teks(data?.display_name) ?? username;
    if (!username && !displayName) return null;
    return { username, display_name: displayName };
  } catch {
    return null;
  }
}

/**
 * Isi user_profiles untuk userIds yang belum punya baris.
 * @param {{ query: Function }} db  pool atau klien pg
 * @param {string[]} userIds
 * @param {object} [opsi] diteruskan ke ambilProfil
 * @returns {Promise<number>} jumlah baris yang ditambahkan
 */
export async function lengkapiProfil(db, userIds, opsi = {}) {
  const unik = [...new Set(userIds.filter(Boolean))];
  if (unik.length === 0) return 0;

  const { rows } = await db.query(
    'SELECT user_id FROM user_profiles WHERE user_id = ANY($1::text[])',
    [unik],
  );
  const sudahAda = new Set(rows.map((r) => r.user_id));

  const sekarang = Date.now();
  const kandidat = unik.filter(
    (id) => !sudahAda.has(id) && !((gagalSampai.get(id) ?? 0) > sekarang),
  );
  const profil = await Promise.all(kandidat.map((id) => ambilProfil(id, opsi)));

  let ditambah = 0;
  for (const [i, userId] of kandidat.entries()) {
    const p = profil[i];
    if (!p) {
      gagalSampai.set(userId, sekarang + JEDA_GAGAL_MS);
      continue;
    }
    gagalSampai.delete(userId);
    const hasil = await db.query(
      `INSERT INTO user_profiles (user_id, username, display_name, updated_at)
       VALUES ($1, $2, $3, now())
       ON CONFLICT (user_id) DO NOTHING`,
      [userId, p.username, p.display_name],
    );
    ditambah += hasil.rowCount ?? 0;
  }
  return ditambah;
}
