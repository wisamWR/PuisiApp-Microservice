import { test } from 'node:test';
import assert from 'node:assert/strict';
import {
  uuidValid,
  bolehHapusKomentar,
} from '../src/aturan.js';

test('UUID valid diterima', () => {
  assert.equal(
    uuidValid('550e8400-e29b-41d4-a716-446655440000'),
    true,
  );
});

test('UUID tidak valid ditolak', () => {
  assert.equal(uuidValid('bukan-uuid'), false);
  assert.equal(uuidValid(''), false);
  assert.equal(uuidValid(null), false);
});

test('pemilik komentar boleh menghapus komentarnya sendiri', () => {
  assert.equal(
    bolehHapusKomentar('user-1', 'user-1', 'user'),
    true,
  );
});

test('moderator boleh menghapus komentar orang lain', () => {
  assert.equal(
    bolehHapusKomentar('mod-1', 'user-1', 'moderator'),
    true,
  );
});

test('admin boleh menghapus komentar orang lain', () => {
  assert.equal(
    bolehHapusKomentar('admin-1', 'user-1', 'admin'),
    true,
  );
});

test('pengguna biasa tidak boleh menghapus komentar orang lain', () => {
  assert.equal(
    bolehHapusKomentar('user-2', 'user-1', 'user'),
    false,
  );
});

import { nomorHalaman, rapikanKomentar, HALAMAN_MAKS } from '../src/aturan.js';

test('nomorHalaman: default 1, dibatasi HALAMAN_MAKS', () => {
  assert.equal(nomorHalaman(null), 1);
  assert.equal(nomorHalaman('abc'), 1);
  assert.equal(nomorHalaman('-3'), 1);
  assert.equal(nomorHalaman('2.5'), 1);
  assert.equal(nomorHalaman('3'), 3);
  assert.equal(nomorHalaman('99999999999999999999'), HALAMAN_MAKS);
});

test('rapikanKomentar mempertahankan < dan > serta baris baru', () => {
  assert.equal(rapikanKomentar('  2 < 3 dan 5 > 4  '), '2 < 3 dan 5 > 4');
  assert.equal(rapikanKomentar('aku <3 puisi ini\nbaris dua'), 'aku <3 puisi ini\nbaris dua');
  assert.equal(rapikanKomentar('a\u0000b\u0007c'), 'abc');
  assert.equal(rapikanKomentar(42), '');
});
