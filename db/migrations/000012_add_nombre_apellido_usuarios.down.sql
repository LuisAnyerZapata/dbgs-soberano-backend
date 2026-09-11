-- Migración 000012 (DOWN): Elimina las columnas nombre y apellido

ALTER TABLE dbgs_schema.usuarios
    DROP COLUMN IF EXISTS nombre,
    DROP COLUMN IF EXISTS apellido;