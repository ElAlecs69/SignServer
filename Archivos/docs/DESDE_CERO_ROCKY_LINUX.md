# SignServer desde cero en Rocky Linux

Instalación limpia, sin datos previos. Requiere `sudo` en la máquina
Rocky Linux.

## Variables de esta instalacion

Desde la raíz del proyecto, crea `Datos.env` a partir de la plantilla y
completa los secretos. No los escribas en esta guia ni los subas al
repositorio.

```bash
cp Archivos/Datos.env.example Datos.env
chmod 600 Datos.env
vi Datos.env
```

| Uso | Valor |
|---|---|
| `SIGNSERVER_IP` | IP real de Rocky Linux |
| `APP_PUBLIC_URL` | URL pública, incluyendo `:9443` |
| `SESSION_SECRET` | Secreto generado con `openssl rand -hex 32` |
| `SECRET_KEY` | Secreto generado con `openssl rand -hex 32` |
| `OIDC_CLIENT_ID`, `OIDC_CLIENT_SECRET` | Solo si integras Microsoft Entra ID |
| `BUSINESS_DB_PASSWORD` | Secreto para PostgreSQL |
| `MYSQL_PASSWORD`, `MYSQL_ROOT_PASSWORD` | Secretos para MariaDB |
| `KEYSTORE_PASSWORD` | Secreto para los PKCS#12 de los workers |
| `ADMIN_P12_PASSWORD` | Secreto para el PKCS#12 del administrador |

Reemplaza todos los valores de ejemplo y usa secretos distintos para cada
contraseña y clave.

---

## 0. Preparar el sistema

```bash
sudo dnf update -y
sudo dnf install -y podman podman-compose nodejs git
podman --version
```

No se necesita ninguna máquina virtual intermedia (a diferencia de
Windows) -- Podman corre directo sobre el kernel de Rocky Linux.

Obtén la IP real de tu máquina (la vas a necesitar más adelante):
```bash
hostname -I
```

---

## 1. Levantar la infraestructura con `docker-compose.yml`

La descarga de imágenes, la red, los volúmenes, la base de datos,
SignServer, los keystores, el validador y Nginx están consolidados en
`docker-compose.yml`.

1. Copia el directorio del proyecto a tu máquina Rocky Linux y entra en su
   raíz.
2. Crea y completa `Datos.env` usando las instrucciones anteriores. Define
   `SIGNSERVER_IP` y `APP_PUBLIC_URL` con los datos reales del servidor.
   ```bash
   cd ~/SignServer
   ```
3. Levanta todo:
   ```bash
   podman compose --env-file Datos.env up -d --build
   ```

Esto descarga las imágenes, crea la red y los volúmenes, genera y verifica
los certificados y keystores, instala la configuración de Nginx y levanta
los servicios. `init-workers` espera a que SignServer esté saludable y crea
los workers automáticamente antes de iniciar la API.

Verifica que corrió bien:
```bash
podman logs signserver-init-certs
podman ps -a --format '{{.Names}} {{.Status}}'
```

`signserver-init-certs` y `signserver-init-workers` deben terminar con
código 0. Los servicios persistentes, incluyendo `signserver-document-api`
y `signserver-web`, deben quedar en estado `Up`.

Revisa el estado de SignServer:
```bash
podman exec signserver-app /opt/keyfactor/signserver/bin/signserver getstatus brief all
```

---

## 8. Verificar los 8 workers de firma (necesarios para firmar)

Compose inicializa los workers automáticamente. Confirma que el trabajo de
inicialización terminó y revisa el estado:

```bash
podman logs signserver-init-workers
podman exec signserver-app /opt/keyfactor/signserver/bin/signserver getstatus brief all
```

SignServer 7 requiere un `CRYPTO_WORKER` por keystore. Los workers de firma
(IDs 1-8) referencian esos tokens mediante `CRYPTOTOKEN`; los CryptoWorkers
(IDs 9-16) guardan las rutas y claves PKCS#12. El inicializador también
establece `DISABLEKEYUSAGECOUNTER=true` para los firmantes de esta instalación.
No configures `KEYSTOREPATH` ni la contraseña directamente en un worker de
firma. Para reconciliar la configuración, vuelve a ejecutar desde la raíz:

```bash
podman compose --env-file Datos.env up -d init-workers
podman logs signserver-init-workers
```

---

## 9. Compilar y desplegar el frontend

```bash
cd ~/SignServer/Archivos/signserver-web
npm install
npm run build
```

El directorio `dist` está montado en Nginx; no hace falta copiar archivos al
contenedor ni reiniciar Nginx después de compilar.

---

## 10. Ver la página en el navegador

```
https://<IP_ROCKY>:9443/
```
Certificado autofirmado -> el navegador mostrará advertencia. Acepta
la excepción ("Opciones avanzadas" -> "Continuar de todas formas").

Verificación desde terminal, antes de abrir el navegador:
```bash
curl -k https://localhost:9443/
podman exec -it signserver-app /opt/keyfactor/signserver/bin/signserver getstatus brief all
```

---

## 11. (Opcional) ngrok para acceso desde internet

```bash
curl -o ngrok.tgz https://bin.equinox.io/c/bNyj1mQVY4c/ngrok-v3-stable-linux-amd64.tgz
tar xzf ngrok.tgz
sudo mv ngrok /usr/local/bin/

ngrok config add-authtoken <TU_TOKEN>

ngrok http https://localhost:9443 \
  --oauth=microsoft \
  --oauth-allow-domain=alumno.uaemex.mx \
  --verify-upstream-tls=false
```

Para que sobreviva a reinicios (en Rocky Linux sí funciona el servicio
systemd normal, sin el problema de políticas de dominio de Windows):
```bash
sudo tee /etc/systemd/system/ngrok-signserver.service > /dev/null << 'EOF'
[Unit]
Description=Tunel ngrok para SignServer
After=network.target

[Service]
ExecStart=/usr/local/bin/ngrok http https://localhost:9443 --oauth=microsoft --oauth-allow-domain=alumno.uaemex.mx --verify-upstream-tls=false
Restart=always
User=REEMPLAZA_TU_USUARIO

[Install]
WantedBy=multi-user.target
EOF

sudo systemctl daemon-reload
sudo systemctl enable --now ngrok-signserver
```

---

## Resumen

- Genera valores aleatorios distintos para las contraseñas y secretos del
  despliegue; no reutilices los placeholders de `Datos.env.example`.
- Compose genera certificados autofirmados y keystores de prueba al iniciar.
  Para producción, reemplázalos por certificados y claves emitidos por tu PKI.
