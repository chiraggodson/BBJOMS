-- Sampling register, kept separate from production job orders.
BEGIN;
CREATE SEQUENCE IF NOT EXISTS jobwork.sampling_no_seq;
CREATE TABLE IF NOT EXISTS jobwork.sampling_orders (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  company_id UUID NOT NULL REFERENCES core.companies(id) ON DELETE RESTRICT,
  financial_year_id UUID NOT NULL REFERENCES core.financial_years(id) ON DELETE RESTRICT,
  sampling_no VARCHAR(60) NOT NULL,
  sample_date DATE NOT NULL DEFAULT CURRENT_DATE,
  party_id UUID NOT NULL REFERENCES master.parties(id) ON DELETE RESTRICT,
  fabric_id UUID NOT NULL REFERENCES master.fabrics(id) ON DELETE RESTRICT,
  gsm NUMERIC(10,2) NOT NULL CHECK (gsm > 0),
  sample_quantity_kg NUMERIC(12,3) NOT NULL CHECK (sample_quantity_kg > 0),
  machine_id UUID REFERENCES master.machines(id) ON DELETE RESTRICT,
  status VARCHAR(20) NOT NULL DEFAULT 'OPEN' CHECK (status IN ('OPEN','IN_PROGRESS','READY','CLOSED','CANCELLED')),
  notes TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE(company_id, sampling_no)
);
CREATE INDEX IF NOT EXISTS idx_sampling_orders_party_date ON jobwork.sampling_orders(company_id, party_id, sample_date DESC);
CREATE INDEX IF NOT EXISTS idx_sampling_orders_status ON jobwork.sampling_orders(company_id, status);
CREATE TABLE IF NOT EXISTS jobwork.sampling_order_yarns (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  sampling_order_id UUID NOT NULL REFERENCES jobwork.sampling_orders(id) ON DELETE RESTRICT,
  yarn_id UUID NOT NULL REFERENCES master.yarns(id) ON DELETE RESTRICT,
  source_type VARCHAR(20) NOT NULL CHECK (source_type IN ('CUSTOMER','OTHER_CUSTOMER')),
  source_party_id UUID REFERENCES master.parties(id) ON DELETE RESTRICT,
  required_kg NUMERIC(12,3) NOT NULL CHECK (required_kg > 0),
  charge_per_kg NUMERIC(12,2) NOT NULL DEFAULT 0 CHECK (charge_per_kg >= 0),
  charge_amount NUMERIC(14,2) GENERATED ALWAYS AS (round(required_kg * charge_per_kg, 2)) STORED,
  CONSTRAINT sampling_yarn_source_matches CHECK (
    (source_type='CUSTOMER' AND source_party_id IS NULL AND charge_per_kg=0)
    OR (source_type='OTHER_CUSTOMER' AND source_party_id IS NOT NULL AND charge_per_kg > 0)
  )
);
CREATE INDEX IF NOT EXISTS idx_sampling_order_yarns_order ON jobwork.sampling_order_yarns(sampling_order_id);
COMMIT;
