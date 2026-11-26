-- Journal d'exécution des workflows n8n (audit + idempotence)
CREATE TABLE public.workflow_logs (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    idempotency_key VARCHAR(255) NOT NULL UNIQUE,
    workflow_name VARCHAR(120) NOT NULL,
    ticket_id UUID REFERENCES public.tickets(id) ON DELETE SET NULL,
    statut VARCHAR(30) NOT NULL
        CHECK (statut IN ('processing', 'success', 'ignored')),
    details JSONB NOT NULL DEFAULT '{}'::jsonb,
    created_at TIMESTAMPTZ NOT NULL DEFAULT TIMEZONE('utc', NOW())
);

-- idempotency_key est déjà indexée par sa contrainte UNIQUE
CREATE INDEX idx_workflow_logs_ticket_id ON public.workflow_logs(ticket_id);

-- Dead Letter Queue : exécutions n8n en échec, à retraiter
CREATE TABLE public.error_logs (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    execution_id VARCHAR NOT NULL,
    workflow_name VARCHAR NOT NULL,
    failed_node VARCHAR NOT NULL,
    error_message TEXT NOT NULL,
    payload_snapshot JSONB NOT NULL DEFAULT '{}'::jsonb,
    resolved BOOLEAN NOT NULL DEFAULT FALSE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT TIMEZONE('utc', NOW())
);

-- Index partiel : la DLQ se lit presque toujours sur les erreurs non résolues
CREATE INDEX idx_error_logs_non_resolues ON public.error_logs(created_at)
    WHERE resolved = FALSE;

-- RLS sans aucune politique : tout est fermé via l'API, seule la clé service_role (n8n) passe
ALTER TABLE public.workflow_logs ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.error_logs ENABLE ROW LEVEL SECURITY;
