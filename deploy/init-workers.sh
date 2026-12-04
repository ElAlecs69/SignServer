#!/bin/bash
set -u

SS=/opt/keyfactor/signserver/bin/signserver
KS_DIR=/opt/keyfactor/signserver/res/test
FAILED=0

: "${KEYSTORE_PASSWORD:?ERROR: KEYSTORE_PASSWORD no definido}"

echo ""
echo "=================================================="
echo " SignServer CE - Creación de workers"
echo "=================================================="

echo "Esperando a que SignServer termine de iniciar..."
TRIES=0
until $SS getstatus brief all >/dev/null 2>&1; do
  TRIES=$((TRIES + 1))
  if [ "$TRIES" -ge 120 ]; then
    echo "ERROR: SignServer no respondió después de 10 minutos."
    exit 1
  fi
  sleep 5
done
echo "SignServer listo."
echo ""

# create_worker ID NOMBRE CLASE KEYSTORE [PROPIEDAD VALOR ...]
#   KEYSTORE es el nombre del .p12 (sin extensión) y también DEFAULTKEY.
create_worker() {
  WID="$1"; WNAME="$2"; WCLASS="$3"; WKS="$4"
  shift 4

  if $SS getconfig "$WID" 2>/dev/null | grep -q "IMPLEMENTATION_CLASS"; then
    echo "[$WID] $WNAME ya existe. No se modifica."
    return 0
  fi

  echo "[$WID] Creando $WNAME..."

  $SS setproperty "$WID" NAME "$WNAME" \
    && $SS setproperty "$WID" IMPLEMENTATION_CLASS "$WCLASS" \
    && $SS setproperty "$WID" AUTHTYPE NOAUTH \
    && $SS setproperty "$WID" KEYSTOREPATH "$KS_DIR/$WKS.p12" \
    && $SS setproperty "$WID" KEYSTOREPASSWORD "$KEYSTORE_PASSWORD" \
    && $SS setproperty "$WID" KEYSTORETYPE PKCS12 \
    && $SS setproperty "$WID" DEFAULTKEY "$WKS" \
    || { echo "[$WID] ERROR configurando $WNAME"; FAILED=$((FAILED + 1)); return 1; }

  # Propiedades extra opcionales (pares PROPIEDAD VALOR)
  while [ "$#" -ge 2 ]; do
    $SS setproperty "$WID" "$1" "$2" \
      || { echo "[$WID] ERROR en propiedad $1"; FAILED=$((FAILED + 1)); return 1; }
    shift 2
  done

  $SS reload "$WID" \
    || { echo "[$WID] ERROR en reload de $WNAME"; FAILED=$((FAILED + 1)); return 1; }
}

create_worker 1 PDFSigner org.signserver.module.pdfsigner.PDFSigner pdfsigner

create_worker 2 TimeStampSigner org.signserver.module.tsa.TimeStampSigner timestamp1 \
  DEFAULTTSAPOLICYOID 1.3.6.1.4.1.22408.1.2.3.45 \
  ACCEPTANYPOLICY true

# Clase de los workers 3 y 7: inferida, no confirmada (ver sección 8 del doc).
create_worker 3 CMSSigner org.signserver.module.cmssigner.CMSSigner newcodesigner

create_worker 4 JArchiveSigner org.signserver.module.jarchive.signer.JArchiveSigner jarsigner

create_worker 5 DebianDpkgSigSigner org.signserver.module.debiandpkgsig.signer.DebianDpkgSigSigner debsigner

create_worker 6 XMLSigner org.signserver.module.xmlsigner.XMLSigner xmlsigner

create_worker 7 MRTDSigner org.signserver.module.mrtdsigner.MRTDSigner mrtdsigner

create_worker 8 MRTDSODSigner org.signserver.module.mrtdsodsigner.MRTDSODSigner mrtdsodsigner

echo ""
echo "Estado de los workers:"
$SS getstatus brief all

echo ""
if [ "$FAILED" -gt 0 ]; then
  echo "TERMINADO CON $FAILED ERROR(ES). Revisa los mensajes anteriores."
  exit 1
fi
echo "Workers listos."
