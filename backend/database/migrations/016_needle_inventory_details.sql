ALTER TABLE inventory.needles
  ADD COLUMN IF NOT EXISTS company_name TEXT NOT NULL DEFAULT '',
  ADD COLUMN IF NOT EXISTS butt_no TEXT NOT NULL DEFAULT '',
  ADD COLUMN IF NOT EXISTS available_quantity INTEGER NOT NULL DEFAULT 0;

ALTER TABLE inventory.needles
  DROP CONSTRAINT IF EXISTS needles_company_name_unique;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conname = 'needles_company_name_butt_unique'
      AND conrelid = 'inventory.needles'::regclass
  ) THEN
    ALTER TABLE inventory.needles
      ADD CONSTRAINT needles_company_name_butt_unique
      UNIQUE (company_id, company_name, name, butt_no);
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conname = 'needles_available_quantity_check'
      AND conrelid = 'inventory.needles'::regclass
  ) THEN
    ALTER TABLE inventory.needles
      ADD CONSTRAINT needles_available_quantity_check
      CHECK (available_quantity >= 0);
  END IF;
END $$;
