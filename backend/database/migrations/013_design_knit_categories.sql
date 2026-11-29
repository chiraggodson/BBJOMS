BEGIN;

CREATE TABLE IF NOT EXISTS master.design_knit_categories (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  company_id UUID NOT NULL,
  machine_type TEXT NOT NULL CHECK (machine_type IN ('SINKER_JACQ', 'INTERLOCK_JACQ')),
  name TEXT NOT NULL CHECK (length(trim(name)) > 0),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  CONSTRAINT design_knit_categories_name_key UNIQUE (company_id, machine_type, name),
  CONSTRAINT design_knit_categories_machine_key UNIQUE (id, company_id, machine_type)
);

ALTER TABLE master.designs
  ADD COLUMN IF NOT EXISTS machine_type TEXT,
  ADD COLUMN IF NOT EXISTS knit_category_id UUID;

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM master.designs WHERE machine_type IS NULL OR knit_category_id IS NULL) THEN
    RAISE EXCEPTION 'Existing designs need a Jacquard group and knit type before migration 013 can be applied.';
  END IF;
END $$;

ALTER TABLE master.designs
  ALTER COLUMN machine_type SET NOT NULL,
  ALTER COLUMN knit_category_id SET NOT NULL;

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname='designs_jacquard_machine_type_check' AND conrelid='master.designs'::regclass) THEN
    ALTER TABLE master.designs
      ADD CONSTRAINT designs_jacquard_machine_type_check
      CHECK (machine_type IN ('SINKER_JACQ', 'INTERLOCK_JACQ'));
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname='designs_knit_category_fk' AND conrelid='master.designs'::regclass) THEN
    ALTER TABLE master.designs
      ADD CONSTRAINT designs_knit_category_fk
      FOREIGN KEY (knit_category_id, company_id, machine_type)
      REFERENCES master.design_knit_categories (id, company_id, machine_type);
  END IF;
END $$;

CREATE UNIQUE INDEX IF NOT EXISTS design_knit_categories_name_ci_key
  ON master.design_knit_categories (company_id, machine_type, lower(trim(name)));

CREATE INDEX IF NOT EXISTS designs_knit_category_idx
  ON master.designs (company_id, machine_type, knit_category_id, design_no);

COMMIT;
