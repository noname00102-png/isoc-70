-- ISOC 70: allow plans without a unit vehicle and store allowance eligibility per attendee.
-- Existing attendees remain attendees; legacy whole-plan non-claim markers are migrated to ineligible rows.
ALTER TABLE public.plans DROP CONSTRAINT IF EXISTS plans_business_shape;
ALTER TABLE public.plans DROP CONSTRAINT IF EXISTS plans_transport_valid;

ALTER TABLE public.plans
  ADD CONSTRAINT plans_business_shape CHECK (
    (
      plan_type = 'project'
      AND project_id IS NOT NULL
      AND (
        (transport_type = 'unit_vehicle' AND vehicle_id IS NOT NULL)
        OR (transport_type IN ('private_vehicle', 'none') AND vehicle_id IS NULL)
      )
    )
    OR
    (
      plan_type = 'official_trip'
      AND project_id IS NULL
      AND (
        (transport_type = 'unit_vehicle' AND vehicle_id IS NOT NULL)
        OR (transport_type IN ('private_vehicle', 'none') AND vehicle_id IS NULL)
      )
    )
  );

ALTER TABLE public.plans
  ADD CONSTRAINT plans_transport_valid
  CHECK (transport_type IN ('unit_vehicle', 'private_vehicle', 'none'));

ALTER TABLE public.plan_personnel
  ADD COLUMN IF NOT EXISTS allowance_eligible boolean NOT NULL DEFAULT true;

UPDATE public.plan_personnel pp
SET allowance_eligible = false
FROM public.plans p
WHERE p.id = pp.plan_id
  AND p.mission_detail LIKE '[[PLAN_ALLOWANCE:non_claim]]%';
