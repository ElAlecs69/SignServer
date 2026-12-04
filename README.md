# SignServer — firma y validación digital de documentos

Aplicación web para asignar, firmar y validar documentos con **SignServer CE** (Keyfactor).
Proyecto de *Tecnologías Computacionales I* (LINC49), UAEMéx, ciclo 2026B.

| Servicio | Tecnología | Función |
|---|---|---|
| `signserver-web` | React + Vite + Tailwind, servido por nginx | Interfaz y proxy inverso TLS (único puerto expuesto) |
| `document-api` | FastAPI + SQLAlchemy | API: sesiones, roles, documentos, auditoría encadenada |
| `signserver-validate` | FastAPI + pdfsig/openssl/xmlsec1/jarsigner | Validación de firmas (PDF, CMS, XML, JAR, DEB, CRL) |
| `business-db` | PostgreSQL 16 | Datos de la aplicación |
| `signserver-app` + `signserver-db` | SignServer CE 7.3.2 + MariaDB 10.11 | Motor de firma |
| `clamav` | ClamAV | Antivirus para archivos subidos |

## Requisitos

Docker Engine 24+ con el plugin Compose v2 (Linux, macOS o Windows con WSL2) y ~4 GB de RAM libres.

## Arranque (único paso previo: copiar `.env.example`)

```bash
git clone <URL-DEL-REPOSITORIO> signserver && cd signserver
cp .env.example .env
docker compose up --build
```

La primera vez tarda varios minutos: se compilan las imágenes, SignServer crea sus tablas y
ClamAV descarga su base de firmas. Cuando `init-workers` termine con «Workers listos»,
abra **https://localhost:9443** (el certificado TLS es autofirmado: acepte la advertencia del navegador).

## Usuarios de prueba

Se cargan en la base de datos al arrancar `document-api`, a partir de las variables `SEED_*` de `.env`
(por eso coinciden siempre con `.env.example`):

| Rol | Correo | Contraseña |
|---|---|---|
| Administrador | `admin@uaemex.mx` | `Admin-Demo-2026` |
| Firmante | `firmante@alumno.uaemex.mx` | `Firmante-Demo-2026` |
| Auditor | `auditor@alumno.uaemex.mx` | `Auditor-Demo-2026` |

Flujo sugerido: entrar como administrador → subir un PDF y asignarlo al firmante → cerrar sesión →
entrar como firmante y firmar → entrar como auditor y revisar/verificar la bitácora.

## Persistencia

Todos los datos viven en volúmenes con nombre. `docker compose down` los conserva;
`docker compose down -v` los borra (incluidos certificados generados).

## Pruebas

```bash
pip install pytest && pytest services/document-api/tests -q   # API (autenticación y política de correos)
cd services/web && npm ci && npm run build                    # tipos (tsc) + build del frontend
```

## Seguridad y secretos

- `.env` y todo material criptográfico están en `.gitignore`; el repositorio solo contiene `.env.example` con valores de **demostración**.
- Los certificados TLS, la CA de administración y los keystores de los workers se **generan al arrancar** (`deploy/init-certs.sh`) y viven en volúmenes; no hay llaves en las imágenes.
- Solo se publica el puerto 9443/9080 (nginx). La consola de administración de SignServer queda en `127.0.0.1:18443` y exige certificado de cliente: `./scripts/export-admin-cert.sh` copia `certs/admin-client.p12` (contraseña: `ADMIN_P12_PASSWORD`).
- Los contenedores de la API y del validador corren sin privilegios de root.

## Modo institucional (Ngrok + Microsoft)

Con `AUTH_MODE=ngrok` la identidad la entrega el proxy de Ngrok (cabecera `x-signserver-authenticated-email`).
Ver `docs/` para el despliegue de producción original.

## Estructura

```text
compose.yaml            orquestación de todos los servicios
.env.example            variables de entorno (sin secretos reales)
deploy/                 scripts de inicialización (certificados y workers)
services/document-api/  API + pruebas
services/validate-service/
services/web/           frontend + nginx.conf
scripts/                utilidades (exportar certificado, respaldos, smoke test)
docs/                   arquitectura y runbooks
.github/workflows/      integración y entrega continuas
```

## Código de terceros

SignServer CE (Keyfactor, LGPL), nginx, PostgreSQL, MariaDB, ClamAV, React, Vite, Tailwind, pdf-lib, pdf.js,
FastAPI, SQLAlchemy, pypdf, slowapi y demás dependencias de `requirements.txt` / `package.json`.
Detalle en el reporte técnico.
