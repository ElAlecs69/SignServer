# SignServer — Reporte técnico (arquitectura, despliegue y operación)

**Materia:** Tecnologías Computacionales I (LINC49) · Facultad de Ingeniería, UAEMéx · Ciclo 2026B
**Autor:** Alejandro Estrada Malvaez · cuenta 1913436
**Repositorio:** <https://github.com/ElAlecs69/SignServer>
**Commit evaluado:** el indicado en el correo de entrega (`git rev-parse HEAD`). Este reporte se añadió en un commit posterior al commit base `325c50673cab2761ef1063050f3e13dfbc36208c`.
**Base documental:** *Manual técnico SignServer v1.0* (28-nov-2026), actualizado en este reporte al estado del repositorio entregado (4-dic-2026).

---

## 1. Objetivo y alcance

SignServer es una aplicación web para **asignar, firmar y validar documentos digitales**. Un administrador carga PDF y los asigna a
firmantes; los firmantes los firman con **SignServer CE** (Keyfactor); un auditor revisa una bitácora con eventos encadenados por
hash. Además ofrece firma y validación directas de PDF, CMS, XML, JAR y DEB.

Este reporte describe arquitectura, configuración, despliegue, API, persistencia, operación y seguridad. Está dirigido a
administración de plataforma, desarrollo, DevOps y seguridad. Donde el manual original (revisión estática del repositorio
anterior) difiere del código entregado, **prevalece lo descrito aquí**, y se indica qué cambió (sección 17).

## 2. Inventario del repositorio

```text
compose.yaml              orquestación de todos los servicios (único archivo Compose)
.env.example              variables de entorno con valores de demostración (sin secretos reales)
.gitignore / .gitattributes
README.md                 pasos de arranque, usuarios de prueba, estructura
deploy/
  init-certs.sh           genera TLS, CA, certificado de administrador y keystores (idempotente)
  init-workers.sh         crea los 8 workers de SignServer (idempotente)
services/
  document-api/           FastAPI: sesiones, roles, documentos, asignaciones, firma directa, auditoría (+ tests/)
  validate-service/       FastAPI: validación de firmas con herramientas del sistema
  web/                    React + Vite + Tailwind; Dockerfile multi-stage y nginx.conf
scripts/
  export-admin-cert.sh    copia admin-client.p12 al host (consola de SignServer)
  ops/                    deploy.sh, smoke_test.sh, backup_pg.sh, restore_pg_test.sh, unidades systemd
docs/                     documentación de arquitectura y runbooks del proyecto original
.github/workflows/ci.yml  integración y entrega continuas
```

Respecto al repositorio anterior se retiraron: `Datos.env` y `.env` versionados, `certs/`, `keystores_backup/`, `certs.zip`,
`Archivos/signserver-web/dist/` y `node_modules/` (artefactos de compilación), el `Dockerfile` raíz legado que no coincidía con el
servicio validador, el `docker-compose.yml` anterior y archivos de depuración (`login.out`, `headers.txt`, `tmp_upload_check.py`).
Las plantillas PDF institucionales ahora viven en `services/web/public/` y se publican con el frontend.

## 3. Arquitectura

```mermaid
flowchart LR
  U[Navegador / SPA React] -- HTTPS 9443 --> W[signserver-web<br/>nginx + frontend]
  W -- /api, /auth --> A[document-api<br/>FastAPI]
  W -- /validate --> V[signserver-validate<br/>FastAPI + pdfsig, openssl, xmlsec1, jarsigner]
  W -- /signserver --> S[signserver-app<br/>SignServer CE 7.3.2]
  A --> P[(business-db<br/>PostgreSQL 16)]
  A -- análisis --> C[clamav]
  A -- firma REST --> S
  S --> M[(signserver-db<br/>MariaDB 10.11)]
  I1[init-certs] -. TLS, CA, keystores .-> W
  I1 -. keystores, CA admin .-> S
  I2[init-workers] -. crea 8 workers .-> S
```

| Capa | Componente | Responsabilidad |
|---|---|---|
| Cliente | SPA React | Interfaz, selección de archivos, Base64 para firma directa, descargas |
| Entrada | nginx (TLS) | Sirve el frontend y reenvía `/api`, `/auth`, `/validate` y `/signserver` |
| Identidad | Local (`AUTH_MODE=local`) o proxy Ngrok (`AUTH_MODE=ngrok`) | Autentica al usuario (sección 9) |
| Aplicación | `document-api` | Sesión, roles, documentos, asignaciones, antivirus, persistencia, auditoría |
| Firma | SignServer CE 7.3.2 | Workers PDF, CMS, XML, JAR, DEB, sello de tiempo y MRTD |
| Validación | `validate-service` | Verifica formatos con herramientas nativas |
| Datos | PostgreSQL, MariaDB, volúmenes | Metadatos de negocio y auditoría; base de SignServer; documentos, keystores y certificados |

**Flujos**

- *Firma directa:* navegador → nginx → `document-api` → REST de SignServer → `document-api` → descarga. El archivo no se persiste; solo se registra el evento de auditoría.
- *Asignación:* administrador → `document-api` → ClamAV → almacenamiento (volumen) + PostgreSQL → asignación → firmante → SignServer → copia firmada **por asignación** → descarga.
- *Validación:* navegador → `document-api` → `validate-service` → herramienta nativa por formato → respuesta resumida. La verificación de **integridad** de una firma es distinta de la **confianza** del certificado.

## 4. Servicios, puertos y volúmenes

### 4.1 Servicios de `compose.yaml`

| Servicio | Imagen / Dockerfile | Función | Exposición |
|---|---|---|---|
| `init-certs` | `alpine:3.20` + `deploy/init-certs.sh` | Genera TLS, CA, cert. de administrador y keystores | Un solo uso |
| `signserver-db` | `mariadb:10.11` | Base de SignServer | Interno 3306 (healthcheck) |
| `signserver-app` | `keyfactor/signserver-ce:7.3.2` | Motor de firma | `127.0.0.1:18443` (consola, exige certificado de cliente); 8080 solo interno |
| `init-workers` | `keyfactor/signserver-ce:7.3.2` + `deploy/init-workers.sh` | Crea los workers | Un solo uso; comparte la red de `signserver-app` |
| `business-db` | `postgres:16-alpine` | Datos de negocio | Interno 5432 (healthcheck) |
| `clamav` | `clamav/clamav:stable` | Antivirus | Interno 3310 |
| `document-api` | `services/document-api/Dockerfile` | API de negocio | Interno 8001 (healthcheck) |
| `signserver-validate` | `services/validate-service/Dockerfile` | Validación | Interno 8000 (healthcheck) |
| `signserver-web` | `services/web/Dockerfile` (multi-stage) | SPA, TLS, proxy inverso | `WEB_BIND`:9443 y :9080 |

El único puerto de aplicación publicado es el de nginx. El orden de arranque se garantiza con `depends_on` (`service_healthy`
para bases de datos, API y validador; `service_completed_successfully` para los contenedores de inicialización).

### 4.2 Volúmenes persistentes

Compose antepone el nombre del proyecto (`signserver_`) a la clave del volumen, salvo `admin_certs`, que tiene nombre fijo.

| Clave | Contenido |
|---|---|
| `business_db_data` | PostgreSQL: usuarios, documentos, asignaciones y auditoría |
| `business_documents` | PDF originales y firmados |
| `signserver_db_data` | MariaDB de SignServer |
| `signserver_keystores` | Keystores PKCS#12 de los workers |
| `signserver_admin_ca` | Certificado público de la CA de administración (la llave **no** se copia aquí) |
| `signserver_admin_certs` (nombre fijo) | CA y certificado de administrador, incluyendo llaves privadas |
| `nginx_certs` | Certificado TLS del servidor (montado solo lectura en nginx) |
| `clamav_db` | Base de firmas de ClamAV (evita descargarla en cada arranque) |

`docker compose down` conserva los volúmenes; `down -v` los elimina. **Regla de respaldo:** un respaldo útil cubre de forma
coordinada ambas bases de datos, `business_documents`, keystores, CA/certificados y la configuración; respaldar solo PostgreSQL no
permite recuperar la capacidad de firma.

## 5. Tecnologías y dependencias

| Componente | Tecnología |
|---|---|
| Frontend | React 18.3.1, Vite 5.4, TypeScript 5.5, Tailwind CSS 3.4, pdf-lib, pdf.js |
| `document-api` | Python 3.12, FastAPI 0.115.0, Uvicorn 0.30.6, SQLAlchemy 2.0.36, psycopg 3.2.3, httpx 0.27.2, pypdf, itsdangerous, clamd, slowapi |
| `validate-service` | Python 3.12, FastAPI 0.115.0, Pydantic 2.9.2; Poppler, JDK 17, OpenSSL, GnuPG, binutils, xmlsec1 |
| Motor de firma | Keyfactor SignServer CE 7.3.2 |
| Datos | PostgreSQL 16, MariaDB 10.11 |
| Seguridad | ClamAV, TLS (nginx), sesiones firmadas, CSRF, SHA-256, PBKDF2-HMAC-SHA256, límites de tasa |

Dependencias de Python fijadas a versión exacta.

## 6. Configuración

Toda la configuración llega por variables de entorno desde `.env` (copiado de `.env.example`, **no versionado**). El `compose.yaml`
pasa a cada contenedor solo las variables que necesita, no el archivo completo.

| Variable / grupo | Finalidad |
|---|---|
| `SIGNSERVER_IP`, `APP_PUBLIC_URL`, `WEB_BIND` | Nombre/IP del certificado TLS, URL pública, interfaz donde escucha nginx |
| `AUTH_MODE` | `local` (usuarios en BD) o `ngrok` (identidad desde el proxy) |
| `SEED_ADMIN_*`, `SEED_SIGNER_*`, `SEED_AUDITOR_*` | Usuarios de prueba creados/actualizados al arrancar `document-api` |
| `SESSION_SECRET` | Firma de la cookie de sesión |
| `BUSINESS_DB_*` | PostgreSQL (nombre, usuario, contraseña) |
| `MYSQL_*` | MariaDB de SignServer; `DATABASE_USER/PASSWORD` de SignServer se derivan de aquí |
| `KEYSTORE_PASSWORD`, `ADMIN_P12_PASSWORD` | Protección de keystores y del PKCS#12 de administración |
| `SIGN_SERVER_WORKER`, `MAX_UPLOAD_BYTES` | Worker por defecto y límite de carga (25 MB) |
| `ADMIN_EMAILS`, `AUDITOR_EMAILS`, `DEFAULT_NEW_USER_ROLE`, `ALLOWED_EMAIL_DOMAINS` | Roles y dominios (modo `ngrok`) |
| `DOCUMENT_INTELLIGENCE_ENDPOINT/KEY` | Análisis opcional de formularios; vacío = deshabilitado |

Las variables `OIDC_*`, `SECRET_KEY` y `DATABASE_URL` del entorno anterior se retiraron: el API no implementa un flujo OIDC local.
Los valores de `.env.example` son de **demostración**; en producción se generan con `openssl rand -hex 32` y se guardan fuera del repositorio.

## 7. Despliegue y puesta en marcha

**Prerrequisitos:** Docker Engine con Compose v2 (o Podman con proveedor de Compose), salida a Internet para descargar imágenes y ~4 GB de RAM.

```bash
git clone https://github.com/ElAlecs69/SignServer.git signserver && cd signserver
cp .env.example .env            # PowerShell: Copy-Item .env.example .env
docker compose up --build       # con Podman: podman compose up --build
```

A diferencia del manual original, el frontend **se compila dentro de la imagen** (`npm ci && npm run build` en la etapa de
construcción); ya no hay que generar `dist/` antes. La primera vez tarda varios minutos (imágenes, esquema de SignServer, base de
ClamAV). Comprobaciones:

```bash
docker compose ps
docker compose logs --tail=200 init-certs init-workers     # deben terminar sin error ("Workers listos")
bash scripts/ops/smoke_test.sh                              # API, validador, ClamAV y aislamiento de puertos
```

Abrir **https://localhost:9443** (certificado autofirmado: aceptar la advertencia). Para la consola de SignServer:
`./scripts/export-admin-cert.sh` deja `certs/admin-client.p12` (contraseña `ADMIN_P12_PASSWORD`) para importarlo en el navegador y abrir `https://localhost:18443/signserver/adminweb`.

## 8. Certificados y workers

`deploy/init-certs.sh` (Alpine + OpenSSL, idempotente: no regenera lo que ya existe) crea: certificado TLS autofirmado con SAN
correcto para IP o nombre, CA de administración, certificado cliente de administrador (PKCS#12) y un keystore PKCS#12 por worker.
Todo queda en volúmenes; **ninguna llave se copia al host ni se incluye en una imagen**. El certificado autofirmado no genera
confianza automática en los clientes.

| ID | Worker | Propósito |
|---|---|---|
| 1 | PDFSigner | Firma PDF |
| 2 | TimeStampSigner | Sello de tiempo |
| 3 | CMSSigner | Firma CMS/PKCS#7 (clase por confirmar en runtime) |
| 4 | JArchiveSigner | Firma de JAR |
| 5 | DebianDpkgSigSigner | Firma de paquetes Debian |
| 6 | XMLSigner | Firma XML |
| 7 | MRTDSigner | Firma MRTD (clase por confirmar en runtime) |
| 8 | MRTDSODSigner | Firma MRTD SOD |

`deploy/init-workers.sh` los crea solo si no existen. Su creación no demuestra que cada worker firme correctamente: debe
consultarse `signserver getstatus brief all` y probarse cada uno con un archivo de prueba.

## 9. Autenticación y autorización

**Modo `local` (por defecto, evaluación).** `POST /auth/login` con correo y contraseña. Las contraseñas se almacenan con
PBKDF2-HMAC-SHA256 (200 000 iteraciones, sal aleatoria) y se comparan en tiempo constante. Al autenticar se crea una sesión en
cookie firmada con `SESSION_SECRET` (duración 900 s, `SameSite=Lax`, `Secure`) y un token CSRF. El login tiene límite de 10
intentos por minuto y registra en la bitácora tanto los éxitos como los fallos (`auth.login.failed`). Los usuarios de prueba se
cargan al arrancar desde las variables `SEED_*`, por lo que **coinciden siempre con `.env.example`**.

**Modo `ngrok` (despliegue institucional).** La identidad llega en el encabezado `x-signserver-authenticated-email`, insertado por
el proxy de Ngrok tras el OAuth de Microsoft restringido a `@alumno.uaemex.mx`/`@uaemex.mx`; el API valida el dominio contra
`ALLOWED_EMAIL_DOMAINS`. El proxy debe sobrescribir ese encabezado y el API no debe ser alcanzable por otra ruta (nginx es el único
punto de entrada; el API no publica puerto).

**Roles.** `admin` (carga, asigna, borra, firma, audita), `signer` (firma sus asignaciones) y `auditor` (consulta y verifica
la bitácora). Las operaciones que modifican estado exigen el token CSRF en el encabezado `X-CSRF-Token`.

| Rol (usuario de prueba) | Correo |
|---|---|
| Administrador | `admin@uaemex.mx` |
| Firmante | `firmante@alumno.uaemex.mx` |
| Auditor | `auditor@alumno.uaemex.mx` |

*Limitación conocida (modo `ngrok`):* la regla heredada otorga rol `admin` a cualquier correo del dominio `@uaemex.mx` (personal
institucional). Es una decisión del despliegue original, señalada como hallazgo crítico en la sección 17.

## 10. Modelo de datos y almacenamiento

| Tabla | Contenido |
|---|---|
| `app_users` | UUID, identificador externo, correo, nombre, rol y `password_hash` (modo local) |
| `documents` | UUID, nombre, rutas, SHA-256 de original y firmado, estado, tamaño, cargador, IP, fechas y baja lógica |
| `document_assignments` | Documento, firmante, estado, fecha/IP de asignación, recepción y firma, ruta y hash del archivo firmado **por destinatario** |
| `audit_events` | Actor, acción, estado, cliente, user-agent, IP, detalles, `prev_hash`, `event_hash` y fecha |

SQLAlchemy crea las tablas al iniciar y `ensure_schema` agrega columnas faltantes (incluye `password_hash`). Es útil para
despliegues iniciales pero **no sustituye migraciones versionadas** (p. ej. Alembic).

**Archivos y hashes.** La carga valida extensión y firma de archivo (`%PDF-`), aplica el límite de bytes, analiza con ClamAV, guarda el
original y calcula SHA-256. **Auditoría encadenada:** cada evento guarda el hash del anterior y el suyo; `/api/audit/verify` recalcula la
cadena y detecta alteraciones. Es evidencia de detección, no inmutabilidad: debe complementarse con exportación externa o
almacenamiento de solo anexado.

## 11. API y contratos funcionales

| Método y ruta | Permiso | Descripción |
|---|---|---|
| `GET /health` | Interno | Estado del API |
| `GET /auth/mode` | Público | Devuelve `local` o `ngrok` (la interfaz decide qué login mostrar) |
| `POST /auth/login` | Público (10/min) | Inicio de sesión local |
| `POST /auth/logout` | Sesión | Cierra la sesión |
| `GET /api/csrf` · `GET /api/me` | Sesión | Token CSRF · perfil actual |
| `GET /api/users` | Admin | Usuarios elegibles |
| `POST /api/documents` | Admin | Carga PDF (antivirus + SHA-256) |
| `POST /api/documents/{id}/assign` · `/assign-bulk` | Admin | Asignación individual o masiva |
| `GET /api/assignments` | Sesión | Asignaciones propias |
| `POST /api/assignments/{id}/sign` | Firmante dueño o admin | Firma una asignación pendiente |
| `GET /api/assignments/{id}/download` | Autorizado | Descarga el resultado |
| `DELETE /api/documents/{id}` | Admin | Baja lógica y borrado de archivos |
| `POST /api/direct/sign` | admin / signer | Firma directa con un worker de la lista permitida |
| `POST /api/direct/validate` | Sesión | Validación directa por formato |
| `POST /api/formats/analyze` | Sesión | Análisis de formularios (requiere Azure Document Intelligence) |
| `POST /api/audit/client-event` | Sesión | Eventos de la interfaz (lista cerrada de acciones) |
| `GET /api/audit` · `/api/audit/verify` | Admin / auditor | Consulta (últimos 500) y verificación de la cadena |

La firma directa recibe `worker`, `filename` y `data` (Base64) y valida `worker` contra una lista cerrada (evita SSRF y abuso de
workers); la validación valida `format` contra otra (`pdf`, `cms`, `xml`, `jar`, `deb`, `crl`).

## 12. Procesamiento y validación

| Formato | Herramienta | Observaciones |
|---|---|---|
| PDF | `pdfsig` (Poppler) | Revisar cadena de confianza y estado del certificado, no solo integridad |
| JAR | `jarsigner -verify -verbose -certs` | Requiere JDK (el Dockerfile instala `openjdk-17-jdk-headless`) |
| CMS | `openssl cms -verify` | Usa archivo CA de confianza (`TRUST_CA_FILE`) |
| XML | `xmlsec1 --verify --trusted-pem` | Usa CA de confianza |
| DEB | `dpkg-sig` o respaldo `ar` + `gpg --verify` | En Debian bookworm no existe el paquete `dpkg-sig`: se usa el respaldo |
| CRL | — | Anunciado en la interfaz pero **sin handler** en el servicio |

La lista de workers del API es una *allow-list de nombres*, no garantiza que cada worker esté desplegado con keystore correcto.
No debe comunicarse «firma confiable» sin configurar y probar cadena de confianza y revocación por formato.

## 13. Operación y mantenimiento

- **Observabilidad:** `docker compose ps` (healthchecks en API, validador y bases de datos), `docker compose logs --tail=150 <servicio>`; revisar primero `init-certs` e `init-workers`. Vigilar crecimiento de `business_documents`, expiración de certificados y fallos de worker.
- **Respaldo:** `scripts/ops/backup_pg.sh` (volcado comprimido con retención) y `restore_pg_test.sh` (restauración de prueba); temporizador `systemd` incluido. Los scripts funcionan con `docker` o `podman` (variable `CONTAINER_CLI`). Debe completarse con respaldo de MariaDB, documentos y keystores.
- **Recuperación:** aislar y conservar logs → restaurar bases y documentos de un conjunto consistente → restaurar keystores/certificados → restaurar secretos desde el gestor (nunca desde el repositorio) → levantar → ejecutar `smoke_test.sh` y pruebas de firma con documentos no productivos → habilitar usuarios.
- **Cambios de esquema:** probar con una copia restaurable; introducir migraciones versionadas antes de cambios complejos; fijar versiones de imágenes y revisar CVE.

## 14. Modelo de servicio y despliegue en la nube

- **Modelo de servicio:** la aplicación se ofrece a sus usuarios como **SaaS** (navegador). Quien la despliega la ejecuta sobre **IaaS** (una VM con Docker/Podman); el mismo `compose.yaml` podría migrarse a un **PaaS de contenedores** sin cambiar la aplicación.
- **Modelo de despliegue:** nube **privada/institucional**: servidor Rocky Linux propio, con acceso opcional por túnel Ngrok y OAuth de Microsoft restringido a dominios institucionales. Se eligió así porque las llaves de firma no deben salir del control de la institución.
- **Servidor y entrega continua:** un *runner self-hosted* de GitHub Actions (etiquetas `self-hosted, linux, x64, signserver`) corre en la VM Rocky. Cada push a `main` que pasa las pruebas ejecuta `scripts/ops/deploy.sh`: sincroniza el código a `/home/thelma/signserver`, valida con `compose config`, hace `up -d --build`, espera a que API y validador estén *healthy* y corre `smoke_test.sh`. El `.env` real (con `AUTH_MODE=ngrok` y secretos propios) existe **solo en el servidor** y se excluye de la sincronización.
- **Responsabilidad compartida:** en IaaS el proveedor (o el centro de datos) gestiona hardware y virtualización; nosotros el SO, el motor de contenedores, parches, secretos, usuarios y datos.
- **Camino a producción:** volúmenes respaldados y restauración probada, secretos en un gestor, TLS con certificado válido, logs/métricas/alertas, réplicas del API tras un balanceador, imágenes inmutables versionadas por SHA (ya se publican en GHCR) y migraciones con patrón expandir/contraer.

## 15. Decisiones de diseño

1. **Un único punto de entrada** (nginx con TLS): reduce la superficie de ataque; API, validador, bases de datos y ClamAV no se publican.
2. **Certificados generados al arrancar** en un contenedor de un solo uso e idempotente: no hay llaves en Git ni en imágenes, y el arranque es reproducible en cualquier equipo.
3. **Autenticación dual** (`AUTH_MODE`): `local` para que cualquier evaluador entre sin depender de Microsoft/Ngrok; `ngrok` para el despliegue institucional.
4. **Bitácora encadenada por hash**: detecta alteraciones posteriores.
5. **Defensa en profundidad en cargas y firma:** ClamAV, validación de firma de archivo, límites de tamaño y de tasa, CSRF y listas cerradas de workers/formatos.
6. **Imágenes mínimas y sin root** en los servicios propios (`python:3.12-slim`, usuario sin privilegios, `HEALTHCHECK`); frontend en construcción multi-etapa (Node solo en la etapa de build).
7. **Arranque ordenado con healthchecks** (`depends_on` con condiciones) para evitar condiciones de carrera entre bases de datos, inicializadores y servicios.
8. **Dependencias fijadas** a versión exacta e imágenes con etiqueta explícita.
9. **CI/CD con separación de responsabilidades:** pruebas y construcción en GitHub; despliegue en el servidor con un runner propio, sin que el workflow maneje secretos de la aplicación.

## 16. Historial de commits, tablero de tareas y pipeline

- **Historial de commits:** <https://github.com/ElAlecs69/SignServer/commits/main>. Los cambios de esta entrega se hicieron en commits pequeños por tema (seguridad y limpieza, Dockerfiles, Compose, autenticación local, CI/CD, documentación), con mensajes `chore:`, `build:`, `feat:`, `ci:` y `docs:` y referencias a las tarjetas del tablero.
- **Tablero de tareas:** <!-- TODO: enlace al GitHub Project (Kanban: Por hacer / En curso / Hecho) -->. Una tarjeta (issue) por tarea; capturas en `docs/img/`.
- **Pipeline:** `.github/workflows/ci.yml`; resultados en <https://github.com/ElAlecs69/SignServer/actions>.

```mermaid
flowchart LR
  A[push / pull request] --> B[test<br/>pytest + build frontend]
  B --> C[build<br/>compose config + compose build]
  C -->|solo main| D[publish<br/>imágenes a GHCR con SHA]
  C -->|solo main| E[deploy<br/>runner Rocky Linux]
  E --> F[compose up -d --build]
  F --> G[healthchecks + smoke_test.sh]
```

| Etapa | Dónde corre | Qué comprueba |
|---|---|---|
| `test` | GitHub (ubuntu-latest) | 6 pruebas unitarias del API; `tsc` + `vite build` |
| `build` | GitHub (ubuntu-latest) | que `compose.yaml` resuelve con `.env.example` y que las imágenes se construyen |
| `publish` | GitHub (ubuntu-latest) | imágenes versionadas por commit en GHCR |
| `deploy` | runner self-hosted (Rocky Linux) | despliegue real, healthchecks y prueba de humo |

<!-- TODO: capturas de una ejecución en verde de Actions, del tablero y de `git log --oneline --graph`. -->

## 17. Hallazgos de seguridad y estado

Revisión estática del repositorio original (manual v1.0, 28-nov-2026) y su estado en esta entrega:

| Prioridad | Hallazgo | Estado |
|---|---|---|
| Crítica | `Datos.env`, llaves, `.p12` y `certs.zip` versionados | **Corregido en el árbol** (`.gitignore`, `.env.example`, certificados generados al arrancar). Pendiente/ejecutado: purga del historial con `git filter-repo` y **rotación** de credenciales expuestas |
| Crítica | Rol *admin* para cualquier correo `@uaemex.mx` (modo `ngrok`) | **Pendiente, regla conocida** (regla institucional original). Mitigación prevista: lista exacta en `ADMIN_EMAILS` y pruebas de RBAC. No afecta el modo `local` |
| Alta | Identidad tomada de un encabezado del proxy | Mitigado en parte: el modo `local` no usa encabezados; en `ngrok` el API solo es alcanzable por nginx |
| Alta | `ALLOW_ANY=true` en SignServer | Pendiente. Mitigado por aislamiento: 8080 no se publica y 8443 queda en `127.0.0.1` con certificado de cliente |
| Alta | Cadena de confianza del validador no montada | Pendiente: el validador comprueba integridad, no confianza |
| Alta | Llaves y `certs.zip` en el repositorio | **Corregido en el árbol** (ver primera fila) |
| Media-alta | Verificación TLS deshabilitada en llamadas internas del API | Pendiente; el tráfico es interno a la red de Compose |
| Media-alta | CORS comodín en `validate-service` | Mitigado: ya **no se publica** en el host |
| Media-alta | `--forwarded-allow-ips *` | Pendiente; mitigado por no exponer el API fuera de nginx |
| Media | CRL sin handler | Pendiente |
| Media | nginx 999 MB vs 25 MB del API | **Corregido:** nginx en 64 MB (cubre la expansión Base64 ≈33 %) |
| Media | Documentación OIDC/Demo desalineada | **Corregido:** README y este reporte describen los modos `local` y `ngrok` |

**Orden de remediación sugerido antes de producción:** rotar secretos y purgar historial → corregir autorización de administrador → cerrar la confianza del proxy y de la red → completar la cadena de confianza de validación → endurecer SignServer, TLS interno y CORS → corregir diferencias funcionales (CRL, plantillas) y automatizar pruebas.

## 18. Pruebas

| Prueba | Cómo ejecutarla | Criterio de aceptación | Evidencia |
|---|---|---|---|
| Unitarias del API | `pytest services/document-api/tests -q` | 6 pruebas: política de correos y PBKDF2 | 6 pasadas (CI) |
| Compilación del frontend | `cd services/web && npm ci && npm run build` | `tsc` y Vite sin errores | build correcto (CI) |
| Arranque limpio | `docker compose up --build` | Contenedores *running/healthy*; `init-certs` e `init-workers` terminan sin error | ☐ captura |
| TLS y entrada | `curl -k https://localhost:9443/` | nginx entrega la SPA por HTTPS | ☐ captura |
| Login y roles | Entrar con los 3 usuarios de prueba | Cada rol solo ve y ejecuta sus operaciones; credenciales erróneas se rechazan | ☐ captura |
| Carga de PDF | Subir un PDF | Pasa ClamAV, se almacena y se calcula SHA-256 | ☐ captura |
| Carga no PDF / EICAR | Subir un archivo no PDF o el patrón EICAR | Se rechaza y se registra evento | ☐ captura |
| Asignación y firma | admin asigna → firmante firma → descarga | La firma genera copia individual y es descargable | ☐ captura |
| Firma directa | Firmar con cada worker | Cada worker procesa un archivo válido | ☐ captura |
| Auditoría | Consultar y verificar | La verificación pasa sin alteraciones | ☐ captura |
| Persistencia | `down` y luego `up` | Documentos y usuarios se conservan | ☐ captura |
| Humo del stack | `bash scripts/ops/smoke_test.sh` | API y validador sanos, ClamAV detecta EICAR, 8080 no publicado y 8443 solo en loopback | ☐ salida |

## 19. Lista de control para producción

- ☐ Secretos rotados y fuera del repositorio **y de su historial**.
- ☐ Certificados y keystores generados/renovados, protegidos y respaldados cifrados.
- ☐ Regla de administrador corregida con lista exacta y pruebas negativas de privilegios.
- ☐ Proxy de identidad autentica y sobrescribe el encabezado; el API no es alcanzable por rutas alternativas.
- ☐ HTTPS con certificado válido; verificación TLS activada entre servicios.
- ☐ `ALLOW_ANY` revisado y restringido.
- ☐ Cadena de confianza y revocación configuradas y probadas por formato; CRL implementada o retirada.
- ☐ Límites de carga y de tasa alineados; antivirus operativo.
- ☐ Workers probados individualmente y certificados vigentes.
- ☐ Respaldos, restauración, monitoreo y runbooks probados.

## 20. Referencias

- Keyfactor, *SignServer Community Edition* — <https://www.signserver.org/>
- Docker, *Compose file reference* — <https://docs.docker.com/reference/compose-file/>
- Podman, *podman compose* — <https://docs.podman.io/>
- FastAPI — <https://fastapi.tiangolo.com/> · React — <https://react.dev/> · Vite — <https://vite.dev/>
- GitHub Actions, *self-hosted runners* — <https://docs.github.com/actions/hosting-your-own-runners>
- NIST SP 800-92 (gestión de bitácoras) · ISO/IEC 27001, control A.8.15
- Material de la materia LINC49 (guía de estudio y presentaciones)

## 21. Código de terceros

| Componente | Uso | Licencia |
|---|---|---|
| SignServer CE 7.3.2 | Motor de firma (imagen oficial) | LGPL |
| nginx, PostgreSQL, MariaDB, ClamAV, Alpine | Imágenes oficiales | BSD-like / PostgreSQL / GPL / MIT |
| React, Vite, Tailwind, pdf-lib, pdf.js | Frontend | MIT / Apache-2.0 |
| FastAPI, SQLAlchemy, pypdf, slowapi, httpx, clamd, itsdangerous | API | MIT / BSD |
| Poppler, OpenSSL, GnuPG, binutils, xmlsec1, OpenJDK 17 | Herramientas de validación del contenedor | GPL / Apache / GPL con excepción |
| Formatos PDF institucionales (`services/web/public/`) | Plantillas de la UAEMéx usadas por la interfaz | Uso institucional |

### 21.1 Declaración sobre herramientas de IA

**El proyecto fue desarrollado con asistencia de Claude (Anthropic)**: código de la aplicación (frontend React, API FastAPI,
servicio de validación), configuración de Docker, scripts, pruebas, CI/CD, documentación, este reporte y la guía de estudio
contestada. El trabajo se hizo en dos etapas:

1. **Sesiones de agente de Claude** sobre el repositorio, reflejadas en el historial de commits (mensajes «Agent host session…»), donde se construyó la aplicación y su despliegue original con Podman. De ahí proviene también el *Manual técnico v1.0* que sirve de base a este reporte.
2. **Una sesión de conversación con Claude** para preparar la entrega: reorganización del repositorio, `compose.yaml`, `.env.example`, Dockerfiles y `.dockerignore`, scripts `deploy/` y `scripts/ops/`, autenticación local con usuarios de prueba, pruebas, CI/CD y la integración y actualización de este reporte.

Mi participación consistió en dirigir el trabajo, definir los requisitos (los de la rúbrica), ejecutar y probar el sistema
(`podman compose up --build`, login, flujo de firma), reportar los errores encontrados y revisar los resultados.
**Guía de estudio:** las respuestas fueron generadas con Claude; la aritmética de los ejercicios numéricos se verificó en esa sesión.
**Límites y correcciones:** Claude no pudo ejecutar Docker en su entorno, por lo que las pruebas del stack las ejecuté yo. Un error suyo
(el paquete `dpkg-sig`, inexistente en Debian bookworm) se detectó al construir las imágenes y se corrigió.

## 22. Preparación de la defensa oral

Puntos que debo poder explicar: el recorrido de `compose.yaml` (dependencias, healthchecks y por qué `init-certs` e `init-workers` son
contenedores de un solo uso); por qué los certificados se generan al arrancar; flujo de login, sesión y CSRF; cómo se encadena la
bitácora con hashes; qué hace cada Dockerfile y por qué; el pipeline y el despliegue con el runner; y los hallazgos pendientes con su mitigación.
