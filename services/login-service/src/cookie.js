/**
 * Pembangun cookie sesi (T1.2 butir 4): httpOnly, Secure, SameSite=Lax.
 * Access token berlaku di seluruh situs, refresh token hanya dikirim ke /api/auth.
 */
export const NAMA_COOKIE_AKSES = 'access_token';
export const NAMA_COOKIE_REFRESH = 'refresh_token';
export const MASA_AKSES_DETIK = 15 * 60;
export const MASA_REFRESH_DETIK = 7 * 24 * 60 * 60;

/**
 * Atribut Secure aktif kecuali COOKIE_SECURE=false (T10.4). Nilai false hanya untuk
 * EC2 Learner Lab yang diakses lewat HTTP tanpa TLS; browser menolak cookie Secure
 * dari halaman HTTP selain localhost.
 */
export function atributSecure(env = process.env) {
  return String(env.COOKIE_SECURE ?? '').trim().toLowerCase() === 'false' ? '' : ' Secure;';
}

export function cookieAkses(token, { maksUmurDetik = MASA_AKSES_DETIK } = {}) {
  return `${NAMA_COOKIE_AKSES}=${encodeURIComponent(token)}; Path=/; HttpOnly;${atributSecure()} SameSite=Lax; Max-Age=${maksUmurDetik}`;
}

export function cookieRefresh(token, { maksUmurDetik = MASA_REFRESH_DETIK } = {}) {
  return `${NAMA_COOKIE_REFRESH}=${encodeURIComponent(token)}; Path=/api/auth; HttpOnly;${atributSecure()} SameSite=Lax; Max-Age=${maksUmurDetik}`;
}
