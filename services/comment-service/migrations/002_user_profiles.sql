-- Proyeksi nama pengguna dari event user.registered / user.profile.updated.
-- File terpisah (bukan bagian 001) karena runner mencatat migrasi per nama file:
-- database yang sudah menjalankan 001 tidak akan menjalankannya lagi.
CREATE TABLE IF NOT EXISTS user_profiles (
    user_id TEXT PRIMARY KEY,
    username TEXT,
    display_name TEXT,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Versi profil (aggregate_version user.profile.updated) agar event lama yang
-- dikirim ulang dari DLQ tidak menimpa nama yang lebih baru.
ALTER TABLE user_profiles ADD COLUMN IF NOT EXISTS profile_version INT NOT NULL DEFAULT 0;
