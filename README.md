# DBGS Soberano Backend

Backend de servicios para auditoría, catálogos, conjuntos de datos, seguridad, integración, colecciones dinámicas, respaldos, conexiones a bases de datos externas y APIs públicas. Expone simultáneamente dos protocolos sobre los mismos contratos de Protobuf: **gRPC nativo** en `:50051` y **REST/JSON** (grpc-gateway, con CORS) en `:8080`.

Su rasgo distintivo es el **motor soberano de datos dinámicos**: la UI puede crear y editar estructuras de datos nuevas (`Colecciones`) y consumirlas de inmediato (`DatosDinamicos`) sin reiniciar el servidor ni compilar código nuevo, con trazabilidad forense a nivel de motor. La arquitectura es hexagonal: la lógica de negocio queda separada de los adaptadores de entrada y salida.

## Requisitos

### Entorno

- **Go 1.26.5 o superior** (versión declarada en `go.mod`).
- **PostgreSQL 12 o superior**, accesible con credenciales válidas.
- Cliente de PostgreSQL en el `PATH`: `psql`, `pg_dump` y `pg_restore` (estos dos últimos son usados por el dominio de respaldos).
- `make` para ejecutar las tareas automatizadas.
- **Python 3** (`python3`, con fallback a `python`): el `Makefile` lo utiliza para leer `config/config.json`.

### Herramientas de desarrollo

- `protoc` (compilador de Protocol Buffers). Los plugins de Go se instalan con `make setup`:
  `protoc-gen-go`, `protoc-gen-go-grpc` y `protoc-gen-grpc-gateway`.
- `golang-migrate`: se instala automáticamente con `make install-migrate`, del que dependen `migrate-up` y `migrate-down`.
- Opcionales: `air` (recarga automática en `make dev`) y `golangci-lint` (`make lint`).

### Windows

Ejecuta los comandos en **Git Bash** (o MSYS2), que incluye `make`, `bash`, `sed`, `rm` y `curl`; no se soporta CMD/PowerShell nativo. El `Makefile` detecta Windows y genera `dbgs_soberano_backend.exe`. El motor de respaldos invoca `pg_dump`/`pg_restore` directamente en Windows, sin depender de scripts bash.

## Características

- **Arquitectura hexagonal**: `domain` (entidades, errores, repositorios abstractos), `application` (puertos y casos de uso) y `adapter` (gRPC, PostgreSQL, executor de respaldos e interceptores).
- **Doble protocolo**: servicios gRPC en `:50051` y REST/JSON en `:8080` generados desde los mismos `.proto` con anotaciones HTTP. CORS habilitado y reflexión gRPC para inspección con herramientas como `grpcurl`.
- **Motor de colecciones dinámicas**: creación, edición (agregar/renombrar/cambiar tipo/eliminar columnas y renombrar tabla) y eliminación de tablas en caliente. Cada tabla nace con columnas soberanas de trazabilidad (`created_by`, `created_at`, etc.) y su trigger de auditoría vinculado. Las operaciones destructivas y el renombrado requieren `confirmar: true`.
- **Explorador de datos**: CRUD genérico sobre `/v1/data/{nombre_tabla}` con JSON dinámico, sin conocer el esquema en tiempo de compilación.
- **Auditoría inmutable**: un trigger de base de datos bloquea `UPDATE`, `DELETE` y `TRUNCATE` sobre `auditoria_eventos`; desde la API la bitácora es de solo lectura.
- **Seguridad**: autenticación JWT para personas y API Keys (`x-client-id` + `x-api-token`) para máquinas, RBAC con 12 permisos, contraseñas con hash BCrypt, bootstrap de superadministrador y registro público de cuentas de servicio (`SERVICE_ACCOUNT`). Los roles operativos se crean y administran vía API.
- **Validación y errores**: validadores reutilizables, `AppError` con códigos tipados mapeados a HTTP/gRPC, y sanitización de mensajes internos en las respuestas.
- **Conexiones externas**: alta, prueba, exploración y consulta de bases **PostgreSQL y MySQL**. Las credenciales se cifran con AES-GCM (clave derivada de `jwt_secret`) y nunca se exponen al cliente.
- **APIs públicas**: publicación de consultas de solo lectura con `api_key` automática, endpoint `/api/v1/public/{slug}` con paginación `limit`/`offset`, activación/desactivación y asignación por cuenta de usuario.
- **Respaldos**: creación asíncrona con `pg_dump`, descarga del `.dump`, restauración con `pg_restore`, política de retención y registro de cada operación en la bitácora.

La matriz de roles y permisos está documentada en [`docs/RBAC_Y_API.md`](docs/RBAC_Y_API.md).

## Uso

### Configuración

Copia el archivo de ejemplo y ajusta los valores de tu entorno:

```bash
cp config/config.example.json config/config.json
```

`config/config.json` está ignorado por Git (solo se versiona `config.example.json`). La carga usa Viper con tres orígenes: el archivo JSON, variables de entorno con prefijo `DBGS_` y valores por defecto.

| Variable de entorno | Descripción | Valor por defecto |
|---|---|---|
| `DBGS_SERVER_HOST` | Host de escucha gRPC | `0.0.0.0` |
| `DBGS_SERVER_PORT` | Puerto gRPC | `50051` |
| `DBGS_SERVER_ENABLE_REFLECTION` | Reflexión gRPC | `true` |
| `DBGS_DATABASE_HOST` | Host de PostgreSQL | `localhost` |
| `DBGS_DATABASE_PORT` | Puerto de PostgreSQL | `5432` |
| `DBGS_DATABASE_USER` | Usuario de PostgreSQL | `postgres` |
| `DBGS_DATABASE_PASSWORD` | Contraseña de PostgreSQL | `postgres` |
| `DBGS_DATABASE_NAME` | Nombre de la base de datos | `dbgs_soberano` |
| `DBGS_DATABASE_SSL_MODE` | Modo SSL | `disable` |
| `DBGS_DATABASE_MAX_CONNS` | Máximo de conexiones | `10` |
| `DBGS_DATABASE_MIN_CONNS` | Mínimo de conexiones | `2` |
| `DBGS_SECURITY_JWT_SECRET` | Secreto de JWT y cifrado AES-GCM | valor de ejemplo (cambiar) |
| `DBGS_SECURITY_TOKEN_TTL_MINUTES` | Vigencia del token en minutos | `480` |
| `DBGS_BACKUP_SCRIPTS_DIR` | Directorio de scripts de respaldo | `./db/backup` |
| `DBGS_BACKUP_DUMPS_DIR` | Repositorio de archivos `.dump` | `./db/backup/dumps` |
| `DBGS_BACKUP_TIMEOUT_MINUTOS` | Tiempo máximo de `pg_dump`/`pg_restore` | `30` |

> El archivo de ejemplo no incluye el bloque `backup`, pero esos valores existen como defaults. Para personalizarlos en el JSON, añade: `"backup": { "scripts_dir": "...", "dumps_dir": "...", "timeout_minutos": 30 }`.

En producción cambia `jwt_secret`: además de firmar los JWT, se usa para derivar la clave de cifrado de las credenciales de conexiones externas.

### Puesta en marcha

```bash
make setup        # dependencias de Protobuf y plugins de Go
make migrate-up   # aplica migraciones (instala golang-migrate si hace falta)
make seed         # opcional: catálogos, datos de prueba y usuarios base
make run          # compila y ejecuta el servidor
```

Tras el arranque, el servidor gRPC escucha en `50051` y el gateway REST en `8080`. Para desarrollar con recarga automática usa `make dev`.

### Primer arranque sin semillas

Si no ejecutaste `make seed`, el sistema crea su superadministrador una única vez:

```bash
curl http://localhost:8080/v1/auth/setup-status
```

```bash
curl -X POST http://localhost:8080/v1/auth/setup \
  -H "Content-Type: application/json" \
  -d '{"username":"superadmin","password":"SuClaveSegura","email":"admin@institucion.gob","nombre":"Ana","apellido":"Pérez"}'
```

La respuesta entrega un `access_token` listo para consumir el resto de la API.

### Autenticación

El login recibe **correo electrónico** y contraseña:

```bash
curl -X POST http://localhost:8080/v1/seguridad/login \
  -H "Content-Type: application/json" \
  -d '{"email":"admin@institucion.gob","password":"SuClaveSegura"}'
```

El token se envía como `Authorization: Bearer <access_token>`. Las integraciones máquina a máquina usan `x-client-id` + `x-api-token`, y el consumo de una API publicada usa `x-api-key`:

```bash
curl http://localhost:8080/v1/catalogos -H "Authorization: Bearer $TOKEN"
curl 'http://localhost:8080/api/v1/public/mi-slug?limit=50&offset=0' -H "x-api-key: $API_KEY"
```

Son públicos: `/v1/auth/setup-status`, `/v1/auth/setup` (solo el primer arranque), `/v1/seguridad/registro`, `/v1/seguridad/login`, `/v1/seguridad/validar-token`, `/v1/system/health` y `/v1/system/version`. El resto requiere JWT o API Key, además de los permisos RBAC correspondientes cuando aplica.

### Endpoints REST

Todos los servicios también están disponibles por gRPC en `:50051`.

| Servicio | Endpoints REST | Acceso |
|---|---|---|
| SistemaService | `GET /v1/system/health`, `GET /v1/system/version` | Público |
| Setup | `GET /v1/auth/setup-status`, `POST /v1/auth/setup` | Público (una sola vez) |
| SeguridadService | `POST /v1/seguridad/registro`, `POST /v1/seguridad/login`, `POST /v1/seguridad/validar-token` | Público |
| SeguridadService | `POST /v1/seguridad/verificar-permiso` | JWT / API Key |
| SeguridadService | CRUD en `/v1/seguridad/roles` y `/v1/seguridad/usuarios`; `POST/GET/DELETE /v1/seguridad/roles/{rol_id}/permisos[/{permiso_codigo}]` | JWT / API Key + `usuarios:admin` |
| CatalogosService | CRUD en `/v1/catalogos` | JWT / API Key + `catalogos:leer` / `catalogos:escribir` |
| DatasetsService | `POST /v1/datasets`, `GET /v1/datasets[/{id}]`, `PUT /v1/datasets/{id}` | JWT / API Key + `datasets:leer` |
| AuditoriaService | `GET /v1/auditoria/eventos` | JWT / API Key + `auditoria:leer` (solo lectura) |
| ColeccionesService | `POST /v1/colecciones`, `GET /v1/colecciones`, `POST /v1/colecciones/{nombre}/actualizar`, `DELETE /v1/colecciones/{nombre}` | JWT / API Key + `colecciones:crear` / `leer` / `actualizar` / `eliminar` |
| DatosDinamicosService | `GET/POST /v1/data/{nombre_tabla}`, `GET/PUT/DELETE /v1/data/{nombre_tabla}/{id}` | JWT / API Key |
| RespaldoService | `POST /v1/backups`, `GET /v1/backups[/{id}][/contenido]`, `POST /v1/backups/{id}/restaurar`, `POST /v1/backups/retencion` | JWT / API Key + `respaldo:ejecutar` / `restauracion:ejecutar` |
| ConexionesService | `POST /v1/connections/test`, CRUD en `/v1/connections[/{id}]`, `GET /v1/connections/{id}/schemas`, `/tables`, `/data` | JWT / API Key |
| ApisService | CRUD en `/v1/apis[/{id}]`, `PUT /v1/apis/{id}/estado`, `POST/GET /v1/apis/{id}/asignaciones`, `DELETE /v1/apis/{id}/asignaciones/{usuario_id}`, `GET /v1/apis/mis-asignadas` | JWT / API Key |
| API pública | `GET /api/v1/public/{slug}?limit=&offset=` | Cabecera `x-api-key` |

### Ejemplo: colección dinámica y datos

```bash
# Crear la tabla dinámica "incidentes" (el motor inyecta id y columnas de auditoría)
curl -X POST http://localhost:8080/v1/colecciones \
  -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" \
  -d '{"nombre":"incidentes","descripcion":"Incidencias reportadas","campos":[{"nombre":"titulo","tipo":"STRING","nulo":false},{"nombre":"fecha","tipo":"TIMESTAMPTZ","nulo":true}]}'

# Insertar un registro (el cuerpo es el JSON dinámico del registro)
curl -X POST http://localhost:8080/v1/data/incidentes \
  -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" \
  -d '{"titulo":"Caída del servicio","fecha":"2026-11-27T10:00:00Z"}'

# Consultar registros
curl 'http://localhost:8080/v1/data/incidentes?limit=20&offset=0' -H "Authorization: Bearer $TOKEN"
```

### Comandos útiles

| Comando | Acción |
|---|---|
| `make help` | Lista todos los targets disponibles |
| `make setup` / `make proto` | Instala plugins / regenera los archivos `*.pb.go` |
| `make build` / `make run` / `make dev` | Compila / compila y ejecuta / ejecuta con recarga |
| `make migrate-up` / `make migrate-down` | Aplica migraciones / revierte la última |
| `make seed` | Carga catálogos de referencia, datos de prueba y usuarios |
| `make test` / `make test-coverage` | Pruebas con `-race` / reporte HTML de cobertura |
| `make fmt` / `make lint` | Formateo / análisis estático |
| `make backup` | Genera un `.dump` con los scripts oficiales |
| `make restore BACKUP_FILE=db/backup/dumps/backup.dump` | Restaura un respaldo |
| `make clean` | Elimina binarios y artefactos generados |

## Estructura

```text
.
├── api/proto/
│   ├── third_party/google/api/       # annotations.proto, http.proto
│   └── v1/                           # 10 contratos .proto + *.pb.go, *_grpc.pb.go, *.pb.gw.go (generados)
├── cmd/server/main.go                # arranque gRPC/gateway REST, CORS y API pública
├── config/
│   ├── config.example.json
│   ├── config.go                     # Viper: JSON, variables DBGS_ y defaults
│   └── config_test.go
├── db/
│   ├── backup/                       # backup_dbgs.sh, restore_dbgs.sh, dumps/ (runtime)
│   ├── migrations/                   # 000001_init_schema ... 000013_apis_asignaciones (.up/.down.sql)
│   ├── seeds/                        # catálogos, datos sintéticos y usuarios
│   └── security/roles_permisos.sql
├── docs/RBAC_Y_API.md                # matriz de roles y permisos
├── internal/
│   ├── adapter/
│   │   ├── executor/respaldo_scripts.go
│   │   ├── handler/grpc/             # handlers de los 10 servicios, server.go, errors.go
│   │   │   ├── interceptors/         # auth, integración y claves de contexto tipadas
│   │   │   └── integracion/handler.go
│   │   └── repository/postgres/      # persistencia y clasificación de errores PG
│   ├── application/
│   │   ├── port/                     # interfaces de entrada de los casos de uso
│   │   └── usecase/                  # lógica de negocio, ddl_generator.go y pruebas
│   └── domain/
│       ├── entity/                   # entidades y errores de dominio
│       ├── repository/               # contratos abstractos de persistencia
│       └── context.go, errors.go, validation.go
├── CHANGELOG.md
├── Makefile
├── README.md
└── go.mod / go.sum
```

### Descripción de las capas

- `api/proto/v1`: definición de contratos gRPC, mensajes y anotaciones REST. Los archivos generados (`*.pb.go`, `*_grpc.pb.go`, `*.pb.gw.go`) se crean con `make proto` y las dependencias de terceros se descargan automáticamente.
- `cmd/server`: punto de entrada; levanta el servidor gRPC, el gateway REST y el router de la API pública, con apagado graceful.
- `config`: archivos y lógica de carga/validación de parámetros.
- `internal/adapter`: adaptadores de entrada (gRPC, interceptores) y salida (PostgreSQL, ejecutor de respaldos).
- `internal/application`: puertos y casos de uso que orquestan la lógica del dominio.
- `internal/domain`: modelo, entidades, validación y repositorios abstractos; no depende de frameworks.
- `db`: migraciones, semillas, roles/permisos y scripts de respaldo.

Los artefactos locales (`config/config.json`, `bin/`, `db/backup/dumps/` y los reportes de cobertura) están excluidos por `.gitignore`.
