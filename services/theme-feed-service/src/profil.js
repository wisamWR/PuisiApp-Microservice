/**
 * Nama tampil penulis dari API publik profile-service (GET /api/profiles/{id}).
 * Dipakai untuk penulis yang belum punya nama di Redis (akun yang terdaftar
 * sebelum theme-feed mengikat event user.*). Galat apa pun -> null.
 */
const RE_UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

export async function ambilNamaProfil(userId, opsi = {}) {
  if (!RE_UUID.test(String(userId || ''))) return null;
  const host = opsi.profileHost ?? process.env.PROFILE_HOST ?? 'profile-service:8080';
  const fetchFn = opsi.fetchFn ?? fetch;
  try {
    const res = await fetchFn(`http://${host}/api/profiles/${encodeURIComponent(userId)}`, {
      signal: AbortSignal.timeout(opsi.timeoutMs ?? 1500),
    });
    if (!res.ok) return null;
    const data = await res.json();
    const teks = (v) => (typeof v === 'string' && v.trim() ? v.trim() : null);
    return teks(data?.display_name) ?? teks(data?.username);
  } catch {
    return null;
  }
}
