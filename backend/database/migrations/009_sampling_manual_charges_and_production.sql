-- Preserve existing sampling yarn records while adding manually entered charges and production tracking.
BEGIN;
ALTER TABLE jobwork.sampling_order_yarns
  ADD COLUMN IF NOT EXISTS manual_charge_amount NUMERIC(14,2);
UPDATE jobwork.sampling_order_yarns
SET manual_charge_amount = charge_amount
WHERE manual_charge_amount IS NULL;
ALTER TABLE jobwork.sampling_order_yarns
  ALTER COLUMN manual_charge_amount SET DEFAULT 0,
  ALTER COLUMN manual_charge_amount SET NOT NULL;
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname='sampling_yarn_manual_charge_nonnegative') THEN
    ALTER TABLE jobwork.sampling_order_yarns
      ADD CONSTRAINT sampling_yarn_manual_charge_nonnegative CHECK (manual_charge_amount >= 0);
  END IF;
END $$;

-- Replace only the old rate-based validation. Legacy rate and generated charge columns remain intact.
ALTER TABLE jobwork.sampling_order_yarns
  DROP CONSTRAINT IF EXISTS sampling_yarn_source_matches;
ALTER TABLE jobwork.sampling_order_yarns
  ADD CONSTRAINT sampling_yarn_source_matches CHECK (
    (source_type='CUSTOMER' AND source_party_id IS NULL AND manual_charge_amount=0)
    OR (source_type='OTHER_CUSTOMER' AND source_party_id IS NOT NULL)
  );

ALTER TABLE jobwork.sampling_orders
  ADD COLUMN IF NOT EXISTS finished_quantity_kg NUMERIC(12,3) NOT NULL DEFAULT 0
    CHECK (finished_quantity_kg >= 0);
COMMIT;
