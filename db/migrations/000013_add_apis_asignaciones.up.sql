-- Migración 000013: Asignaciones de APIs públicas a cuentas de servicio
-- Controla qué cuentas (usuarios) pueden acceder a una API de servicio.
-- Una cuenta solo puede ver y consultar las APIs que le han sido asignadas.

CREATE TABLE IF NOT EXISTS dbgs_schema.apis_asignaciones (
    api_id UUID NOT NULL REFERENCES dbgs_schema.apis_publicadas(id) ON DELETE CASCADE,
    usuario_id UUID NOT NULL REFERENCES dbgs_schema.usuarios(id) ON DELETE CASCADE,
    creada_por VARCHAR(100) NOT NULL DEFAULT 'system',
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (api_id, usuario_id)
);

CREATE INDEX IF NOT EXISTS idx_apis_asignaciones_usuario ON dbgs_schema.apis_asignaciones(usuario_id);