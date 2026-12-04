# Guía de estudio contestada — Tecnologías Computacionales I (LINC49)

Licenciatura en Ingeniería en Computación · Periodo 2026B
**Alumno(s):** <!-- TODO: nombre y cuenta -->

Ejercicios 1.1 a 6.2 (30 en total) con operaciones, unidades y justificaciones. En preguntas abiertas se presenta una propuesta razonada.

---

## 1. Cómputo en la nube

### 1.1 Clasificación de servicios
- (a) **IaaS, nube pública:** se rentan VM y el cliente instala su sistema.
- (b) **IaaS, nube privada:** OpenStack en centro de datos propio.
- (c) **Despliegue comunitario** por compartirlo varias alcaldías; PaaS si reciben plataforma, SaaS si solo consumen la aplicación terminada.
- (d) **FaaS:** código ejecutado por evento al llegar un archivo al bucket.
- (e) **SaaS, nube pública.**
- (f) **Nube híbrida:** BD propia y capacidad pública para picos.

### 1.2 Disponibilidad compuesta
Dos API en paralelo: 1 − (1 − 0.995)² = 0.999975 (99.9975 %). Mes = 43 200 min.
- (a) Una API: 0.999 × 0.995 × 0.9995 = 0.99351249 = **99.351249 %**; caída = (1 − A) × 43 200 = **280.26 min/mes**.
- (b) Dos API: 0.999 × 0.999975 × 0.9995 = 0.99847575 = **99.847575 %**; caída = **65.85 min/mes**.
- (c) La BD (99.95 %) es ahora el componente menos disponible. Mejorar con réplica/failover y redundancia. La BD requiere consistencia, elección de primario y control de fallas comunes; no basta multiplicar probabilidades si no hay independencia.

### 1.3 Volumen IoT y edge
- (a) Original: 5 000 × 200 B / 10 s = 100 000 B/s útiles; con 30 % de sobrecarga = 130 000 B/s. Diario = **11.232 GB**; anual = **4.0997 TB**; ancho de banda = **1.04 Mbps**.
- (b) Agregado: 5 000 × 120 B / min = 10 000 B/s útiles; con sobrecarga = 13 000 B/s. Diario = **1.1232 GB**; reducción = **10×**.
- (c) Riesgos: pérdida de detalle, gateway como punto único de falla/ataque y errores de reloj. No es aceptable si se necesitan muestras crudas para eventos breves o auditoría.

### 1.4 Responsabilidad compartida
- (i) Disco físico: **proveedor** (IaaS).
- (ii) OpenSSL sin parche en el SO de la VM: **cliente**.
- (iii) Bucket público: **cliente**.

En FaaS/SaaS el proveedor administra SO/runtime, pero el cliente conserva la responsabilidad por código/dependencias (FaaS), datos, usuarios y permisos. El bucket sigue siendo responsabilidad del cliente en cualquier modelo.

---

## 2. Contenedores y orquestadores

### 2.1 Dockerfile
- (a) Cambiar `app/main.py` invalida el `COPY` y las capas posteriores: apt-get 90 s + pip 120 s = **210 s**. Copiar `requirements` primero, instalar y después copiar el código; así el cambio solo reconstruye la última capa (< 5 s).
- (b) Borrar en otra capa no reduce la anterior; instalar y limpiar en el mismo `RUN`: `apt-get update && apt-get install -y gcc libpq-dev && rm -rf /var/lib/apt/lists/*`.
- (c) La forma shell puede dejar al shell como PID 1 y no reenviar SIGTERM; usar la forma exec con arreglo `CMD` de uvicorn.
- (d) Multi-stage: el *builder* instala gcc y dependencias; el *runtime* copia solo paquetes y código. `.dockerignore`: `.git`, `.venv`, `__pycache__`, `*.pyc`, `.env`, `tests`.

### 2.2 CPU y cgroups
Pesos totales = 3 584.
- (a) En 2 núcleos: A = 2 × 1024 / 3584 = **0.5714**; B = **1.1429**; C = **0.2857** núcleos.
- (b) Un hilo no supera un núcleo: B = 1; queda un núcleo repartido A:C = 2:1, así A = **0.6667** y C = **0.3333**.
- (c) Si B y C están ociosos, A puede usar 2 núcleos: `shares` no limita. `--cpus 0.5` sí limita a medio núcleo.
- (d) period = 100 000 µs; quota = 1.5 × 100 000 = **150 000 µs**.

### 2.3 Memoria y *bin packing*
- (a) 4 × 150 + 60 = 660 MB; con margen de 25 % = **825 MB**; límite operativo 850–900 MB. Al excederlo puede actuar el OOM killer.
- (b) Nodo disponible = 3.5 GB; caben floor(3.5 / 0.825) = **4 réplicas**. Para 14 réplicas: **4 nodos**; tolerando perder uno y conservar capacidad: **5 nodos**.
- (c) Con 1 GB caben 3 por nodo; saturación, OOM, reprogramación y concentración de carga producen una cascada.

### 2.4 UID/GID y volúmenes
- (a) UID 1000 no puede escribir en `root:root 755`: solo root tiene escritura.
- (b) Cambiar el dueño en el host al UID/GID de la app o usar un grupo compartido con permisos controlados. `chmod 777` expone escritura a todos.
- (c) Un volumen nombrado vacío se inicializa desde el directorio de la imagen con dueño *app*; un bind mount oculta ese contenido y usa los permisos del host.

### 2.5 Kubernetes Deployment/Service
1. El selector `app: api` no coincide con la etiqueta `app: api-web`: igualarlos.
2. `targetPort=80` pero la app escucha en 8000: cambiar a 8000.
3. La *liveness* consulta la BD: una caída de BD reinicia Pods y agrava la cascada; la liveness debe revisar el proceso local.
4. Falta `readinessProbe`: añadirla para enviar tráfico solo a Pods listos.
5. `latest` es mutable: fijar versión/digest.

Los 502 surgen por falta de endpoints sanos o por puerto incorrecto.

### 2.6 Rolling updates
- (a) surge = ceil(2.5) = **3**; máximo = **13 Pods**. unavailable = floor(2.5) = **2**; mínimo = **8 disponibles**.
- (b) 12 / 3 = 4 lotes; 4 × 20 + 3 × 15 = **125 s** (sin *delay* final).
- (c) Un JSON incompatible rompe consumidores durante la convivencia. Usar expansión/contracción: añadir el campo conservando el viejo, migrar consumidores/datos y retirar después. *Blue/green* conmuta a un entorno validado; no elimina la necesidad de compatibilidad.

### 2.7 Quórum

| n | 1 | 2 | 3 | 4 | 5 | 6 | 7 |
|---|---|---|---|---|---|---|---|
| Mayoría | 1 | 2 | 2 | 3 | 3 | 4 | 4 |
| Tolera | 0 | 0 | 1 | 1 | 2 | 2 | 3 |

- (a) 4 no mejora a 3: ambos toleran una falla.
- (b) Reparto 3+2: perder la zona de 3 deja 2/5, sin quórum. Reparto 2+2+1: perder una zona de 2 deja 3/5, conserva quórum.
- (c) Sin quórum Swarm no administra ni reconcilia; las tareas activas pueden seguir.

### 2.8 Puertos efímeros
- (a) 60999 − 32768 + 1 = **28 232** puertos; / 60 = **470.53 conexiones/s**.
- (b) 65000 − 25000 + 1 = 40 001; / 60 = **666.68/s**, margen pequeño para 600/s. Verificar puertos reservados/servicios locales.
- (c) Solución de fondo: *pool* y *keep-alive* para reutilizar conexiones; evita `TIME_WAIT` repetido.

### 2.9 Descubrimiento de servicios
- **Lado cliente:** el cliente consulta el registro y balancea; menos saltos, pero se acopla al registro y reintenta si una instancia muere.
- **Lado servidor:** un proxy enruta desde un endpoint estable; añade un salto, centraliza el balanceo y desacopla al cliente.
- Kubernetes `ClusterIP`: lado servidor. DNS de Compose con varias réplicas: entrega IP al cliente, patrón cliente.

### 2.10 Endurecimiento
Montar `docker.sock` permite controlar el daemon, crear contenedores privilegiados y montar `/` del host: equivale prácticamente a root. Ataque ilustrativo: crear un contenedor con volumen `/:/host` y abrir una shell con `chroot /host`. No montar el socket; usar un proxy de solo lectura con endpoints permitidos. Ejecutar con `--cap-drop=ALL`, `--read-only` y `--tmpfs /tmp`; agregar *capabilities* solo si son necesarias.

---

## 3. Cómputo sin servidor

### 3.1 Punto de equilibrio
512 MB = 0.5 GB; 0.2 s. Cómputo = 0.0000166667 × 0.5 × 0.2 = $0.00000166667; invocación = $0.0000002; total = **$0.00000186667**.
- (a) 70 / costo = **37.5 millones/mes**; / 2 592 000 s = **14.47 pet/s**.
- (b) 1 GB × 0.11 × 0.0000166667 + 0.0000002 = $0.00000203334; equilibrio ≈ **34.43 millones/mes (13.28/s)**. Más memoria puede mejorar latencia/*throughput*.
- (c) FaaS omite operación y capacidad ociosa; la VM se favorece con carga constante.

### 3.2 Concurrencia y *cold start*
- (a) L = λW = 300 × 0.25 = **75 concurrentes**; con límite de 50, rendimiento máximo ≈ **200 pet/s**.
- (b) Media = 0.98 × 80 + 0.02 × 980 = **98 ms**; el p99 ronda 980 ms. El promedio oculta la cola alta.
- (c) Concurrencia aprovisionada (costo ocioso) y reducir paquetes (requiere refactor; no elimina todo arranque frío).

### 3.3 Eventos e idempotencia
- (a) Miniaturas en el bucket disparador producen recursión y costos; separar bucket o filtrar por prefijo.
- (b) La entrega *al menos una vez* duplica invocaciones/escrituras; clave idempotente `bucket+key+version/ETag`, escritura determinista, *upsert* y registro único.
- (c) Solo `s3:GetObject` sobre originales y `s3:PutObject` sobre miniaturas; permisos mínimos de tabla, nunca `s3:*` con `Resource *`.
- (d) El nombre de objeto puede inyectar SQL; usar consultas parametrizadas y validación.

### 3.4 ¿FaaS o contenedores?
- (a) Webhook de 200/día: **FaaS** (tráfico esporádico e idempotencia).
- (b) Juego por WebSocket de 40 min: **contenedores** (conexión larga y estado).
- (c) Video de 2 h: FaaS recibe y encola; *workers* contenedorizados/administrados transcodifican.
- (d) API constante de 800/s con p99 50 ms: **contenedores/PaaS** calientes por latencia predecible y costo sostenido.

---

## 4. Agilidad y DevOps

### 4.1 Métricas DORA
- Frecuencia = 10 / 10 = **1 despliegue/día hábil**.
- Lead time: suma 88 h / 10 = **8.8 h** (media); ordenados 1, 2, 3, 3, 4, 5, 6, 8, 26, 30 → **mediana = 4.5 h**. Reportar ambas; la mediana representa mejor el caso típico.
- Tasa de fallas = 3 / 10 = **30 %**.
- Restauración = (40 + 120 + 20) / 3 = **60 min**.

Los cambios de 26 y 30 h sugieren cambios grandes, no prueban causalidad; integrar cambios pequeños. Mejorar la tasa con pruebas, *canary* y *rollback*.

### 4.2 GitHub Actions
Problemas: token en logs; contraseña como argumento; permisos no mínimos; `latest` mutable; `pytest || true` oculta fallas; despliegue en cualquier push sin aprobación.
Corrección: `permissions: contents: read`; `pytest` sin ignorar errores; etiqueta de imagen con el SHA; login por stdin con el secreto en variable de entorno; publicar solo tras las pruebas; desplegar solo desde `main` con *environment* protegido y credenciales mínimas; fijar acciones a un SHA verificado.

### 4.3 Ruta crítica
- Secuencial = 0.5 + 1 + 6 + 4 + 8 + 3 + 1 + 2 + 2 = **27.5 min**.
- Paralelo: checkout 0.5; lint, unitarias y build simultáneos; integración y escaneo tras el build; publicar espera todo.
- Ruta crítica: checkout → build → integración → publicar → staging → smoke = 0.5 + 4 + 8 + 1 + 2 + 2 = **17.5 min**.
- Optimizar integración/build; reducir unitarias a la mitad no reduce la duración.

### 4.4 Ansible idempotente
- (a) Diez ejecuciones agregan diez líneas; la idempotencia es repetir sin cambiar el estado final.
- (b) Usar el módulo `sysctl` con `name=vm.max_map_count`, `value=262144`, `state=present`, `reload=true`.
- (c) Bootstrap con *runner* externo/temporal crea la infraestructura inicial; después la administra el CI.

### 4.5 Pronóstico y Little
- (a) Velocidad 18–34 puntos; 160 / 34 = 4.71 y 160 / 18 = 8.89: **5–9 sprints**. Un solo número oculta la variabilidad.
- (b) WIP / *throughput* = 12 / 3 = **4 días**; para 2 días, WIP = 3 × 2 = **6 tarjetas**.

---

## 5. Desarrollo para móviles

### 5.1 *Event loop* de Dart
Salida: **A, C, D, B, E**. A es síncrona; C y D son microtareas y se ejecutan antes de los eventos. B se agenda como evento `Future`; el retardo cero agenda la continuación posterior y finalmente E.

### 5.2 Bloqueo de la UI en Android
- (a) Red síncrona en la UI produce `NetworkOnMainThreadException` en Android moderno; si se desactiva y tarda 8 s, puede provocar un ANR.
- (b) En el `ViewModel` usar `viewModelScope.launch`; hacer la petición con `withContext(Dispatchers.IO)`, capturar `IOException`/timeout y publicar un estado observable en Main.
- (c) El código original queda ligado a una `Activity` destruida; el `ViewModel` sobrevive a la rotación y cancela el trabajo al destruirse definitivamente.

### 5.3 Reintentos
- (a) Esperas 0.2, 0.4, 0.8, 1.6, 3.2 s: total = **6.2 s**; con tope de 1 s: **3.4 s**.
- (b) *Full jitter*, espera promedio la mitad: 0.1 + 0.2 + 0.4 + 0.8 + 1.6 = **3.1 s**; evita la estampida de clientes.
- (c) No reintentar `POST` no idempotente salvo con clave de idempotencia/deduplicación. `GET`, `PUT` y `DELETE` son idempotentes semánticamente.

### 5.4 Caché HTTP
- (a) Sin ETag: 20 × 400 = **8 000 KB/día**. Con ETag: 2 × 400 + 18 × 0.5 = **809 KB/día**, ahorro ≈ **89.9 %**.
- (b) Guardar JSON, ETag, imágenes y datos; sin conexión mostrar la última versión como desactualizada. El préstamo queda pendiente; el servidor valida al reconectar y comunica conflictos.

### 5.5 Secretos en móviles
La ofuscación no impide extraer la llave del binario o de la ejecución. La app usa un token corto en Keystore/Keychain y el *backend* guarda la llave privada en un gestor de secretos; el *backend* llama al proveedor de pagos. HTTPS, rotación y mínimo privilegio.

---

## 6. Integradores

### 6.1 Monitoreo de invernaderos
- (a) 1 000 sensores → broker MQTT/HTTPS administrado; cola durable; FaaS evalúa mensajes y alerta por push/SMS si temperatura > 35 °C; almacenamiento administrado para históricos; API/autenticación administradas; app Flutter consulta gráficas. Priorizar servicios administrados por ser un equipo pequeño.
- (b) 1 000 / 30 = **33.33 mensajes/s**. Diario = 1 000 × 2 880 × 150 = 432 000 000 B = **0.432 GB**; anual = **157.68 GB**; dos años ≈ **315.36 GB**.
- (c) CI: PR, lint, pruebas, análisis de dependencias, imagen versionada, escaneo, staging, smoke, *canary*/rolling y *rollback*.
- (d) Riesgos: pérdida/retardo/duplicación de eventos (cola, reintentos, idempotencia); costo/exposición de históricos (retención, IAM, cifrado y respaldos).

### 6.2 De Compose a producción
- (a) Persistencia durable; secretos gestionados/rotados; logs, métricas, trazas y alertas; *backups* cifrados con restauración probada; réplicas/health checks/límites; BD privada, TLS, firewall y mínimo privilegio. Añadir imágenes inmutables, parches y *rollback*.
- (b) Recomiendo **PaaS de contenedores** inicialmente: menos operación para un equipo sin experiencia; Kubernetes administrado da control pero exige competencia; Swarm es simple pero con ecosistema menor. Validar costos, límites, red y región.
- (c) Expand/contract: columna *nullable*; la versión escribe ambos campos; *backfill* por lotes; validar; leer el nuevo; imponer `NOT NULL`; retirar el antiguo después.

---

*En ejercicios de diseño pueden existir alternativas válidas si se justifican.*
