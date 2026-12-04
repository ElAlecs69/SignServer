#!/bin/sh
set -eu

echo ""
echo "=================================================="
echo " SignServer CE - Inicialización automática"
echo "=================================================="
echo ""

apk add --no-cache openssl

mkdir -p \
  /out/admin_certs \
  /out/admin_ca \
  /out/nginx_certs \
  /out/keystores


# ========================================================
# VARIABLES OBLIGATORIAS
# ========================================================

: "${SIGNSERVER_IP:?ERROR: SIGNSERVER_IP no definido}"
: "${KEYSTORE_PASSWORD:?ERROR: KEYSTORE_PASSWORD no definido}"
: "${ADMIN_P12_PASSWORD:?ERROR: ADMIN_P12_PASSWORD no definido}"


# ========================================================
# 1. CERTIFICADO TLS PARA NGINX
# ========================================================

echo "[1/5] Verificando certificado TLS del servidor..."

if [ ! -f /out/nginx_certs/server.key ] || \
   [ ! -f /out/nginx_certs/server.crt ]; then

  echo "      Generando certificado TLS..."
if echo "${SIGNSERVER_IP}" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$'; then
  SAN="subjectAltName=IP:${SIGNSERVER_IP},IP:127.0.0.1,DNS:localhost"
else
  SAN="subjectAltName=DNS:${SIGNSERVER_IP},DNS:localhost,IP:127.0.0.1"
fi

  openssl req \
    -x509 \
    -nodes \
    -newkey rsa:2048 \
    -days 3650 \
    -keyout /out/nginx_certs/server.key \
    -out /out/nginx_certs/server.crt \
    -subj "/C=MX/O=SignServer/CN=${SIGNSERVER_IP}" \
    -addext "$SAN"

  chmod 600 /out/nginx_certs/server.key

else

  echo "      Ya existe. No se regenera."

fi


# ========================================================
# 2. CA DE ADMINISTRACIÓN
# ========================================================

echo "[2/5] Verificando CA de administración..."

if [ ! -f /out/admin_certs/admin-ca.key ] || \
   [ ! -f /out/admin_certs/admin-ca.crt ]; then

  echo "      Generando SignServer Admin CA..."

  openssl genrsa \
    -out /out/admin_certs/admin-ca.key \
    4096

  openssl req \
    -x509 \
    -new \
    -nodes \
    -key /out/admin_certs/admin-ca.key \
    -sha256 \
    -days 3650 \
    -out /out/admin_certs/admin-ca.crt \
    -subj "/C=MX/O=SignServer/CN=SignServer Admin CA"

  chmod 600 /out/admin_certs/admin-ca.key

else

  echo "      Ya existe. No se regenera."

fi


# ========================================================
# 3. CERTIFICADO CLIENTE DEL ADMINISTRADOR
# ========================================================

echo "[3/5] Verificando certificado del administrador..."

if [ ! -f /out/admin_certs/admin-client.key ] || \
   [ ! -f /out/admin_certs/admin-client.crt ]; then

  echo "      Generando certificado de cliente..."

  openssl genrsa \
    -out /out/admin_certs/admin-client.key \
    2048

  cat > /tmp/admin-client.ext <<'EOF'
basicConstraints=CA:FALSE
keyUsage=digitalSignature,keyEncipherment
extendedKeyUsage=clientAuth
subjectKeyIdentifier=hash
authorityKeyIdentifier=keyid,issuer
EOF

  openssl req \
    -new \
    -key /out/admin_certs/admin-client.key \
    -out /tmp/admin-client.csr \
    -subj "/C=MX/O=SignServer/CN=SignServer Administrator"

  openssl x509 \
    -req \
    -in /tmp/admin-client.csr \
    -CA /out/admin_certs/admin-ca.crt \
    -CAkey /out/admin_certs/admin-ca.key \
    -CAcreateserial \
    -out /out/admin_certs/admin-client.crt \
    -days 825 \
    -sha256 \
    -extfile /tmp/admin-client.ext

  chmod 600 /out/admin_certs/admin-client.key

else

  echo "      Ya existe. No se regenera."

fi


# ========================================================
# 4. PKCS#12 DEL ADMINISTRADOR
# ========================================================

echo "[4/5] Verificando admin-client.p12..."

echo "      Generando PKCS#12 con la contraseña configurada..."

openssl pkcs12 \
  -export \
  -out /out/admin_certs/admin-client.p12.tmp \
  -inkey /out/admin_certs/admin-client.key \
  -in /out/admin_certs/admin-client.crt \
  -certfile /out/admin_certs/admin-ca.crt \
  -name "SignServer Administrator" \
  -passout env:ADMIN_P12_PASSWORD

chmod 600 /out/admin_certs/admin-client.p12.tmp
mv /out/admin_certs/admin-client.p12.tmp \
   /out/admin_certs/admin-client.p12


# ========================================================
# 5. CERTIFICADOS DE WORKERS
# ========================================================

echo "[5/5] Verificando keystores de workers..."

for NAME in \
  pdfsigner \
  timestamp1 \
  newcodesigner \
  jarsigner \
  debsigner \
  xmlsigner \
  mrtdsigner \
  mrtdsodsigner
do

  if [ ! -f "/out/keystores/${NAME}.p12" ]; then

    echo "      Generando ${NAME}.p12..."

    openssl genrsa \
      -out "/tmp/${NAME}.key" \
      2048

    openssl req \
      -new \
      -key "/tmp/${NAME}.key" \
      -out "/tmp/${NAME}.csr" \
      -subj "/C=MX/O=SignServer/CN=${NAME}"

    openssl x509 \
      -req \
      -in "/tmp/${NAME}.csr" \
      -signkey "/tmp/${NAME}.key" \
      -out "/tmp/${NAME}.crt" \
      -days 3650 \
      -sha256

    openssl pkcs12 \
      -export \
      -out "/out/keystores/${NAME}.p12" \
      -inkey "/tmp/${NAME}.key" \
      -in "/tmp/${NAME}.crt" \
      -name "${NAME}" \
      -passout env:KEYSTORE_PASSWORD

    rm -f \
      "/tmp/${NAME}.key" \
      "/tmp/${NAME}.csr" \
      "/tmp/${NAME}.crt"

  else

    echo "      ${NAME}.p12 ya existe."

  fi

done


# SignServer corre con otro UID en su contenedor: los keystores
# (protegidos con contraseña) deben ser legibles desde ahí.
chmod 755 /out/keystores
chmod 644 /out/keystores/*.p12




# ========================================================
# CA PÚBLICA PARA SIGNSERVER (nunca se copia la llave)
# ========================================================

cp /out/admin_certs/admin-ca.crt /out/admin_ca/admin-ca.crt
chmod 755 /out/admin_ca
chmod 644 /out/admin_ca/admin-ca.crt


echo ""
echo "=================================================="
echo " Inicialización terminada correctamente"
echo "=================================================="
echo ""
echo "Certificado de administrador: volumen signserver_admin_certs (ver README, scripts/export-admin-cert.sh)"
echo "IMPORTANTE:"
echo "  Las claves privadas NO deben compartirse."
echo "=================================================="
echo ""
