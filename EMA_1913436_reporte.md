# Reporte técnico — SignServer: firma y validación digital de documentos

**Materia:** Tecnologías Computacionales I (LINC49) · **Ciclo:** 2026B
**Integrante(s):** Alejandro Estrada Malvaez · cuenta 1913436
**Repositorio / commit evaluado:** https://github.com/ElAlecs69/SignServer · commit base de la entrega: `325c50673cab2761ef1063050f3e13dfbc36208c` (el commit exacto que se evalúa es el indicado en el correo de entrega; este reporte se añadió en un commit posterior)

## 1. Descripción del proyecto

Aplicación web para que un administrador cargue documentos, los asigne a firmantes y estos los firmen
con **SignServer CE**; un auditor revisa una bitácora con eventos encadenados por hash. Incluye firma
y validación directas de PDF, CMS, XML, JAR y DEB. Se levanta completa con `docker compose up --build`.

## 2. Arquitectura

```mermaid
flowchart LR
  U[Navegador] -- HTTPS 9443 --> W[signserver-web<br/>nginx + React]
  W -- /api, /auth --> A[document-api<br/>FastAPI]
  W -- /validate --> V[signserver-validate<br/>FastAPI + herramientas]
  W -- /signserver --> S[signserver-app<br/>SignServer CE]
  A --> P[(business-db<br/>PostgreSQL)]
  A --> C[clamav]
  A -- firma --> S
  S --> M[(signserver-db<br/>MariaDB)]
  I1[init-certs] -.genera TLS, CA y keystores.-> W
  I1 -.-> S
  I2[init-workers] -.crea 8 workers.-> S
```

Un único punto de entrada (nginx, TLS) y una red interna `signserver-net`. Las bases de datos, ClamAV,
el validador y SignServer no se publican en el host (salvo la consola de SignServer en `127.0.0.1:18443`,
protegida con certificado de cliente).

| Servicio | Dockerfile | Volumen persistente |
|---|---|---|
| `signserver-web` | multi-stage: `node:22-alpine` (build) → `nginx:stable-alpine` | `nginx_certs` (solo lectura) |
| `document-api` | `python:3.12-slim`, usuario no root, `HEALTHCHECK` | `business_documents` |
| `signserver-validate` | `python:3.12-slim-bookworm` + poppler, JDK, openssl, xmlsec1 | — |
| `business-db` | imagen oficial `postgres:16-alpine` | `business_db_data` |
| `signserver-app`/`-db` | imágenes oficiales Keyfactor / MariaDB | `signserver_db_data`, `signserver_keystores` |

## 3. Modelo de servicio y de despliegue en la nube

- **Modelo de servicio:** la aplicación se ofrece como **SaaS** a sus usuarios (navegador). Quien la despliega
  la ejecuta sobre **IaaS** (una VM con Docker) o **PaaS de contenedores**; en esta entrega se usa la VM + Compose.
- **Modelo de despliegue:** nube **privada/institucional** (servidor propio con acceso opcional por túnel Ngrok y
  OAuth de Microsoft restringido a `@alumno.uaemex.mx`/`@uaemex.mx`). Porque las llaves de firma no deben salir
  del control de la institución.
- **Responsabilidad compartida:** con IaaS el proveedor gestiona hardware y virtualización; nosotros el SO,
  Docker, parches, secretos, usuarios y datos (ver ejercicio 1.4 de la guía).
- **Camino a producción** (ejercicio 6.2): volúmenes respaldados (`scripts/ops/backup_pg.sh`), secretos en un
  gestor, TLS con certificado real, logs/métricas, réplicas del API tras un balanceador y migraciones expand/contract.

## 4. Decisiones de diseño

1. **Compose con un solo punto de entrada.** Reduce superficie de ataque y simplifica TLS.
2. **Certificados generados en el arranque** (`deploy/init-certs.sh`, idempotente): no hay llaves en Git ni en imágenes.
3. **Autenticación dual** (`AUTH_MODE`): `local` (PBKDF2 + sesión firmada + CSRF) para evaluar sin depender de
   Microsoft/Ngrok; `ngrok` para el despliegue institucional.
4. **Bitácora encadenada por hash** (`prev_hash`/`event_hash`): una alteración posterior es detectable (`/api/audit/verify`).
5. **ClamAV** revisa cada archivo subido; **slowapi** limita tasas; el API valida listas blancas de workers/formatos
   (evita SSRF y abuso de workers).
6. **Imágenes ligeras y sin root** en los servicios propios; dependencias fijadas a versión exacta.
7. **CI/CD en GitHub Actions:** pruebas → compilación del frontend → `compose config` + `compose build` →
   publicación de imágenes en GHCR etiquetadas con el SHA del commit (solo desde `main`).

## 5. Pruebas

| Prueba | Cómo ejecutarla | Qué verifica |
|---|---|---|
| Unitarias del API | `pytest services/document-api/tests -q` | política de correos institucionales; hash/verificación PBKDF2 |
| Compilación del frontend | `cd services/web && npm ci && npm run build` | tipos TypeScript y build de Vite |
| Humo del stack | `bash scripts/ops/smoke_test.sh` | `/health`, validador, detección de EICAR en ClamAV, puertos no expuestos |
| Manual (rúbrica) | seguir el README | login con los 3 roles, subir → asignar → firmar → validar; datos tras `down`/`up` |

<!-- TODO: pegue aquí capturas/salida real de sus ejecuciones (pytest, smoke_test, interfaz). -->

## 6. Referencias

- Keyfactor, *SignServer Community Edition* — https://www.signserver.org/
- Docker, *Compose file reference* — https://docs.docker.com/reference/compose-file/
- FastAPI — https://fastapi.tiangolo.com/ · React — https://react.dev/ · Vite — https://vite.dev/
- NIST SP 800-92 (gestión de bitácoras) · ISO/IEC 27001 A.8.15
- Material de la materia LINC49 (guía de estudio y presentaciones)

## 7. Código de terceros y herramientas de apoyo

| Componente | Uso | Licencia |
|---|---|---|
| SignServer CE 7.3.2 | motor de firma (imagen oficial) | LGPL |
| nginx, PostgreSQL, MariaDB, ClamAV | imágenes oficiales | BSD-like / PostgreSQL / GPL |
| React, Vite, Tailwind, pdf-lib, pdf.js | frontend | MIT / Apache-2.0 |
| FastAPI, SQLAlchemy, pypdf, slowapi, httpx, clamd | API | MIT / BSD |
| Formatos PDF institucionales (`services/web/public/`) | plantillas de la UAEMéx usadas por la interfaz | uso institucional |


## 7.1 Declaración sobre herramientas de IA

**El proyecto fue desarrollado con asistencia de Claude (Anthropic)**, incluyendo el código de la aplicación (frontend React,
API FastAPI, servicio de validación), la configuración de Docker, los scripts, las pruebas, el CI/CD, la documentación,
este reporte y la guía de estudio contestada. El trabajo se hizo en dos etapas:

1. **Sesiones de agente de Claude** sobre el repositorio, reflejadas en el historial de commits (mensajes «Agent host session…»),
   en las que se construyó la aplicación y su despliegue original con Podman.
2. **Esta sesión de conversación con Claude**, en la que se reorganizó el repositorio para la entrega: `compose.yaml`,
   `.env.example`, Dockerfiles y `.dockerignore` por servicio, scripts `deploy/init-*.sh`, autenticación local con usuarios de
   prueba (`local_auth.py`, `/auth/login`, formulario en `App.tsx`), pruebas, CI/CD, README y borradores del reporte y la guía.

Mi participación consistió en dirigir el trabajo, definir los requisitos (los de la rúbrica), ejecutar y probar el sistema
(`podman compose up --build`, login, flujo de firma), reportar los errores encontrados y revisar los resultados.
Los componentes de terceros (SignServer CE, nginx, PostgreSQL, MariaDB, ClamAV y las bibliotecas de la tabla anterior)
se declaran en esta misma sección.

**Guía de estudio:** las respuestas fueron generadas con Claude; la aritmética de los ejercicios numéricos fue verificada
en esa misma sesión. Las respuestas abiertas son propuestas razonadas, no la única solución posible.

**Límites y correcciones:** Claude no pudo ejecutar Docker en su entorno, por lo que las pruebas del stack las ejecuté yo.
Un error suyo (el paquete `dpkg-sig`, inexistente en Debian bookworm) se detectó al construir las imágenes y se corrigió.

## 8. Defensa oral

Prepare: recorrido de `compose.yaml` (dependencias y healthchecks), por qué el cert se genera en un contenedor `init`,
flujo de sesión/CSRF, cadena de hash de la bitácora y diferencias IaaS/PaaS/SaaS aplicadas a este proyecto.
