#!/usr/bin/env bash
# Copia admin-client.p12 (certificado para la consola de SignServer) a ./certs/ en el host.
set -Eeuo pipefail
mkdir -p certs
docker run --rm -v signserver_admin_certs:/c:ro -v "$PWD/certs:/out" alpine \
  sh -c 'cp /c/admin-client.p12 /out/ && chmod 600 /out/admin-client.p12'
echo "Listo: certs/admin-client.p12 (contraseña: ADMIN_P12_PASSWORD de su .env). certs/ está en .gitignore."
