import { test } from 'node:test'
import assert from 'node:assert/strict'
import { apiRequest } from './api.js'

// fetch tiruan: catat permintaan terakhir lalu balas dengan Response yang disiapkan.
function pasangFetch(respons) {
  const dicatat = []
  globalThis.fetch = async (url, opsi) => {
    dicatat.push({ url, opsi })
    return respons()
  }
  return dicatat
}

test('responseType blob mengembalikan Blob utuh (unduhan sertifikat PDF)', async () => {
  const isiPdf = new Uint8Array([0x25, 0x50, 0x44, 0x46, 0x2d, 0xff, 0x00, 0x8a])
  const dicatat = pasangFetch(
    () => new Response(isiPdf, { status: 200, headers: { 'Content-Type': 'application/pdf' } }),
  )

  const { data, status } = await apiRequest('/poems/x/certificate', { method: 'GET', responseType: 'blob' })

  assert.equal(status, 200)
  assert.ok(data instanceof Blob)
  assert.deepEqual(new Uint8Array(await data.arrayBuffer()), isiPdf)
  assert.equal(dicatat[0].opsi.headers.get('Accept'), '*/*')
  assert.equal('responseType' in dicatat[0].opsi, false)
})

test('tanpa responseType tetap membaca JSON seperti biasa', async () => {
  pasangFetch(
    () => new Response(JSON.stringify({ ok: true }), { status: 200, headers: { 'Content-Type': 'application/json' } }),
  )
  const { data } = await apiRequest('/poems/x', { method: 'GET' })
  assert.deepEqual(data, { ok: true })
})

test('responseType blob dengan galat tetap melempar ApiError berisi pesan server', async () => {
  pasangFetch(
    () => new Response(JSON.stringify({ message: 'puisi tidak ditemukan' }), {
      status: 404,
      headers: { 'Content-Type': 'application/json' },
    }),
  )
  await assert.rejects(apiRequest('/poems/x/certificate', { method: 'GET', responseType: 'blob' }), (err) => {
    assert.equal(err.status, 404)
    assert.equal(err.message, 'puisi tidak ditemukan')
    return true
  })
})
