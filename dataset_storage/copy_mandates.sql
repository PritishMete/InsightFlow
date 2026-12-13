-- Apply before enabling the dataset copy delegation endpoints. Backend only.
CREATE TABLE IF NOT EXISTS public.dataset_copy_mandates (
    organization_id text NOT NULL,
    workspace_id text NOT NULL,
    dataset_id text NOT NULL,
    location_id text NOT NULL,
    issuer_id text NOT NULL,
    delegate_id text NOT NULL,
    recipient_id text NOT NULL,
    delegate_role text NOT NULL CHECK (delegate_role IN ('manager','team_lead')),
    recipient_role text NOT NULL,
    parent_issuer text,
    copy_id text,
    created_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (organization_id, workspace_id, dataset_id, delegate_id, recipient_id),
    CHECK (delegate_id <> recipient_id AND issuer_id <> delegate_id AND issuer_id <> recipient_id),
    CHECK (parent_issuer IS NULL OR delegate_role = 'team_lead')
);
ALTER TABLE public.dataset_copy_mandates ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.dataset_copy_mandates FROM PUBLIC, anon, authenticated;
