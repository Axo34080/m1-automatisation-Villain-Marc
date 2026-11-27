-- Séance 5 TP 1 : rôle en lecture seule pour le serveur MCP (bytebase/dbhub)
-- Pas de mot de passe ici : LOGIN + PASSWORD sont posés hors Git, dans le SQL Editor
CREATE ROLE mcp_readonly NOLOGIN;

-- Ceinture de sécurité : toute transaction de ce rôle démarre en lecture seule
ALTER ROLE mcp_readonly SET default_transaction_read_only = on;

GRANT USAGE ON SCHEMA public TO mcp_readonly;

-- Colonnes métier seulement : ni cree_par (lien vers auth.users), ni metadata (sortie de l'IA)
GRANT SELECT (id, nom, created_at) ON public.organisations TO mcp_readonly;
GRANT SELECT (id, organisation_id, titre, description, statut, priorite, created_at)
    ON public.tickets TO mcp_readonly;

-- Sans politique, le RLS de la séance 1 renvoie 0 ligne
CREATE POLICY "lecture_mcp_organisations" ON public.organisations
FOR SELECT TO mcp_readonly
USING (true);

CREATE POLICY "lecture_mcp_tickets" ON public.tickets
FOR SELECT TO mcp_readonly
USING (true);