-- Satu laporan per pelapor per komentar (K5): laporan ganda ditolak 409.
CREATE TABLE IF NOT EXISTS comment_reports (
    comment_id UUID NOT NULL,
    reporter_id TEXT NOT NULL,
    report_id UUID NOT NULL,
    reported_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (comment_id, reporter_id)
);
