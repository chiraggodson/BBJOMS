BEGIN;

CREATE TABLE IF NOT EXISTS master.designs (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  company_id UUID NOT NULL,
  design_no TEXT NOT NULL,
  name TEXT NOT NULL DEFAULT '',
  notes TEXT,
  combined_file_name TEXT NOT NULL,
  combined_file_path TEXT NOT NULL,
  combined_file_size BIGINT NOT NULL DEFAULT 0,
  preview_file_name TEXT NOT NULL,
  preview_file_path TEXT NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  CONSTRAINT designs_company_design_no_key UNIQUE (company_id, design_no)
);

ALTER TABLE master.machines
  ADD COLUMN IF NOT EXISTS design_id UUID REFERENCES master.designs(id) ON DELETE SET NULL;

CREATE INDEX IF NOT EXISTS designs_company_created_idx
  ON master.designs (company_id, created_at DESC);

COMMIT;
