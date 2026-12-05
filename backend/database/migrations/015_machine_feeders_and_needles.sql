CREATE TABLE IF NOT EXISTS inventory.needles (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  company_id UUID NOT NULL REFERENCES core.companies(id) ON DELETE CASCADE,
  name TEXT NOT NULL,
  description TEXT NOT NULL DEFAULT '',
  is_active BOOLEAN NOT NULL DEFAULT TRUE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  CONSTRAINT needles_company_name_unique UNIQUE (company_id, name)
);

ALTER TABLE master.machines
  ADD COLUMN IF NOT EXISTS feeder_count INTEGER NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS dial_needle_count INTEGER NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS cylinder_needle_count INTEGER NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS dial_needle_id UUID,
  ADD COLUMN IF NOT EXISTS cylinder_needle_id UUID;

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'machines_dial_needle_fkey' AND conrelid='master.machines'::regclass) THEN
    ALTER TABLE master.machines ADD CONSTRAINT machines_dial_needle_fkey
      FOREIGN KEY (dial_needle_id) REFERENCES inventory.needles(id) ON DELETE SET NULL;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'machines_cylinder_needle_fkey' AND conrelid='master.machines'::regclass) THEN
    ALTER TABLE master.machines ADD CONSTRAINT machines_cylinder_needle_fkey
      FOREIGN KEY (cylinder_needle_id) REFERENCES inventory.needles(id) ON DELETE SET NULL;
  END IF;
END $$;
