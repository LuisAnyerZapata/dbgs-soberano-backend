-- Migración 000012: Columnas nombre y apellido para usuarios
-- Permite persistir el nombre y apellido del superadministrador (y de futuros usuarios)

ALTER TABLE dbgs_schema.usuarios
    ADD COLUMN IF NOT EXISTS nombre VARCHAR(100),
    ADD COLUMN IF NOT EXISTS apellido VARCHAR(100);