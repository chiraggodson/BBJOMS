BEGIN;

CREATE TABLE IF NOT EXISTS imports.yarn_fabric_party_matches (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  company_id UUID NOT NULL REFERENCES core.companies(id) ON DELETE RESTRICT,
  financial_year_id UUID NOT NULL REFERENCES core.financial_years(id) ON DELETE RESTRICT,
  source_name TEXT NOT NULL,
  normalized_source_name TEXT NOT NULL,
  party_id UUID NOT NULL REFERENCES master.parties(id) ON DELETE RESTRICT,
  matched_by UUID REFERENCES core.users(id) ON DELETE SET NULL,
  matched_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  CONSTRAINT yarn_fabric_party_matches_source_nonempty
    CHECK (length(trim(source_name)) > 0),
  CONSTRAINT yarn_fabric_party_matches_normalized_nonempty
    CHECK (length(trim(normalized_source_name)) > 0),
  CONSTRAINT yarn_fabric_party_matches_unique
    UNIQUE (company_id, financial_year_id, normalized_source_name)
);

CREATE INDEX IF NOT EXISTS idx_yarn_fabric_party_matches_party
  ON imports.yarn_fabric_party_matches(company_id, party_id);

COMMENT ON TABLE imports.yarn_fabric_party_matches IS
  'Maps source names in historical workbook rows to company party masters. It does not create or change live transactions or inventory.';

COMMIT;
