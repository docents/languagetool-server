# Servidor LanguageTool en Docker

Imagen Docker ligera y configurable para desplegar el **servidor HTTP de LanguageTool** en cualquier servidor.

> [!WARNING]
> El servidor de LanguageTool **no implementa autenticación**. El modo `docker run` está pensado para uso local o redes de confianza: escucha en todas las interfaces (`LT_PUBLIC=true`), permite CORS desde cualquier origen (`LT_ALLOW_ORIGIN=*`) y sirve **HTTP sin cifrar**. Para un despliegue protegido usa el modo Compose con HTTPS automático. Ver [Notas para el despliegue](#notas-para-el-despliegue).

## Dos formas de usarlo

| Modo | Comando | Cuándo usarlo |
|---|---|---|
| **Rápido (HTTP)** | `docker run ... -p 9876:9876 languagetool-server:6.6` | Pruebas, LAN de confianza, integraciones internas. Sin certificados. |
| **Recomendado (HTTPS)** | `docker compose up -d` | Servidor accesible desde Internet o red corporativa. Caddy obtiene y renueva el certificado automáticamente. |

En el modo HTTPS, **no tienes que generar, copiar ni renovar certificados**: solo indicas tu dominio y abres los puertos 80/443. El puerto 9876 queda oculto; solo se expone HTTPS.

## Resumen de la investigación

LanguageTool incluye un servidor HTTP embebido. La forma oficial de arrancarlo es:

```bash
java -cp languagetool-server.jar org.languagetool.server.HTTPServer \
  --config server.properties --port 8081 --public --allow-origin '*'
```

- `--port` define el puerto de escucha (por defecto 8081; aquí se usa **9876**).
- `--public` es necesario para escuchar en todas las interfaces y aceptar peticiones desde otros equipos.
- `--allow-origin` controla CORS; `*` permite llamadas desde cualquier web.
- `server.properties` permite ajustar cachés, límites, n-grams, fastText, reglas desactivadas, etc.
- Se recomienda exponerlo detrás de un proxy inverso con HTTPS.

Fuentes: [dev.languagetool.org/http-server](https://dev.languagetool.org/http-server) y [API HTTP](https://languagetool.org/http-api/swagger-ui/#/default).

## Qué incluye esta imagen

- LanguageTool 6.6 oficial (configurable con `LT_VERSION` / `LT_DOWNLOAD_URL`).
- Java 17 JRE sobre Alpine (`eclipse-temurin:17-jre-alpine`).
- **Puerto 9876 por defecto**, configurable con `LT_PORT`.
- **Selección de idiomas en caliente** mediante `LT_LANGUAGES` (no hace falta reconstruir la imagen).
- Configuración muy flexible:
  - `server.properties` montable desde el host.
  - Variables `LT_OPT_<propiedad>` que se añaden al config en tiempo de arranque.
  - Opciones JVM (`JAVA_XMS`, `JAVA_XMX`, `JAVA_OPTS`) y argumentos extra (`LT_EXTRA_ARGS`).
- Healthcheck en `/v2/languages` (independiente del idioma configurado).
- Librerías nativas mínimas para Hunspell (`libstdc++`, `libc6-compat`), necesarias para la corrección ortográfica de alemán y otros idiomas.
- Proceso no-root.
- **FastText incluido pero desactivado por defecto**: se activa con una variable de entorno, sin reconstruir.
- **Perfil HTTPS opcional**: `docker-compose.yml` añade Caddy con certificados automáticos; la imagen sola sigue siendo HTTP puro.
- Sin n-grams incluidos: se pueden montar como volúmenes si se necesitan.

## Construir

```bash
docker build --build-arg LT_VERSION=6.6 -t languagetool-server:6.6 .
```

La imagen incluye el modelo `lid.176.bin` (~125 MB) y el binario `fasttext` compilado desde el código fuente oficial. Si no necesitas FastText, puedes excluirlo para reducir la imagen a ~937 MB:

```bash
docker build --build-arg LT_VERSION=6.6 --build-arg INCLUDE_FASTTEXT=false \
  -t languagetool-server:6.6-min .
```

Opcionalmente, fija los hashes SHA-256 de las descargas para que el build falle si el contenido cambia:

```bash
docker build \
  --build-arg LT_VERSION=6.6 \
  --build-arg LT_SHA256=<sha256-del-zip> \
  --build-arg FASTTEXT_SOURCE_SHA256=<sha256-del-tar.gz> \
  --build-arg FASTTEXT_MODEL_SHA256=<sha256-de-lid.176.bin> \
  -t languagetool-server:6.6 .
```

Los tres argumentos están vacíos por defecto: calcula el valor con `sha256sum` (o `Get-FileHash` en PowerShell) sobre la URL correspondiente. Comprueba siempre que la URL es la oficial antes de aceptar un hash.

O con Docker Compose (modo HTTPS; antes copia `.env.example` a `.env` y ajusta `LT_DOMAIN`):

```bash
docker compose up -d --build
```

## Ejecutar

```bash
docker run --rm -p 9876:9876 --name languagetool languagetool-server:6.6
```

Probar:

```bash
# Idiomas registrados
curl http://localhost:9876/v2/languages

# Comprobación (POST recomendado)
curl --data "language=es&text=Este es un testt." http://localhost:9876/v2/check
curl --data "language=ca&text=Aquesta és una provva." http://localhost:9876/v2/check
curl --data "language=en-US&text=This is a testt." http://localhost:9876/v2/check
curl --data "language=fr&text=Ceci est un testt." http://localhost:9876/v2/check
curl --data "language=de-DE&text=Das Wetter ist shön." http://localhost:9876/v2/check
```

## Variables de entorno

| Variable | Valor por defecto | Descripción |
|---|---:|---|
| `LT_PORT` | `9876` | Puerto HTTP dentro del contenedor (y del healthcheck). |
| `LT_LANGUAGES` | `es,ca,en,fr,de` | Idiomas registrados. Ver sección siguiente. |
| `LT_FASTTEXT` | `false` | Activa el modelo FastText incluido para mejorar la detección de idioma. Ver sección siguiente. |
| `JAVA_XMS` | `256m` | Memoria inicial JVM. |
| `JAVA_XMX` | `1g` | Memoria máxima JVM. Subir a `2g`/`4g` si usas n-grams o textos largos. |
| `JAVA_OPTS` | *(vacío)* | Opciones JVM extra, p. ej. `-XX:+UseG1GC`. |
| `LT_PUBLIC` | `true` | Añade `--public` para escuchar fuera del contenedor. |
| `LT_ALLOW_ORIGIN` | `*` | Valor de `--allow-origin`. Usa `false` para no enviarlo, o tu dominio para restringir CORS. |
| `LT_CONFIG_FILE` | `/languagetool/server.properties` | Ruta del config base dentro del contenedor. |
| `LT_EXTRA_ARGS` | *(vacío)* | Argumentos extra del servidor, p. ej. `--verbose`. |
| `LT_OPT_<prop>` | *(ninguna)* | Inyecta una propiedad en `server.properties`. |

### Idiomas (`LT_LANGUAGES`)

La distribución oficial incluye todos los idiomas, pero esta imagen **solo registra** los que indiques. Eso reduce trabajo de arranque/memoria y hace explícito qué idiomas ofrece el servidor.

- Por defecto: `es,ca,en,fr,de`.
- Se aceptan códigos cortos, códigos completos o nombres de clase Java:
  - `es` → español (incluye variante voseo).
  - `ca` → catalán (incluye valenciano y balear).
  - `en` → todas las variantes de inglés (`en-US`, `en-GB`, etc.). También puedes pedir `en-US` concreto.
  - `fr` → francés.
  - `de` → alemán y variantes (Austria, Suiza, alemán simple).
  - Ejemplo con italiano añadido: `LT_LANGUAGES=es,ca,en,fr,de,it`.
- `LT_LANGUAGES=all` desactiva el filtro y registra todos los idiomas de la distribución.
- **Portugués (`pt`) se registra siempre**: el detector de idioma de LanguageTool lo necesita internamente (`CommonWordsDetector`). Por eso `/v2/languages` mostrará también `pt` aunque no esté en `LT_LANGUAGES`. No es un error de configuración.
- El filtro se aplica al arrancar. Si indicas un código no soportado, el contenedor **falla rápido** y muestra los códigos disponibles en los logs (`docker logs languagetool`).
- No hace falta reconstruir la imagen para añadir/quitar idiomas: cambia la variable y reinicia el contenedor.
- Si necesitas un idioma **no incluido** en la distribución, puedes añadirlo como idioma dinámico con un diccionario propio mediante `LT_OPT_lang-xx=Nombre` y `LT_OPT_lang-xx-dictPath=/ruta/diccionario.dict`. Esos códigos se excluyen automáticamente de la validación estática del filtro.

> Nota: el filtro limita los idiomas que LanguageTool registra internamente. Las peticiones usan el parámetro estándar `language=...` (por ejemplo `ca-ES-valencia`) y solo funcionarán para los idiomas habilitados.

### Configuración LanguageTool con `LT_OPT_*`

Cualquier propiedad soportada por `server.properties` se puede pasar como variable:

```bash
docker run --rm -p 9876:9876 \
  -e LT_LANGUAGES="es,ca,en,fr,de" \
  -e JAVA_XMX=2g \
  -e LT_OPT_maxTextLength=100000 \
  -e LT_OPT_maxTextHardLength=150000 \
  -e LT_OPT_maxCheckTimeMillis=60000 \
  -e LT_OPT_cacheSize=20000 \
  -e LT_OPT_pipelineCaching=true \
  languagetool-server:6.6
```

El nombre detrás de `LT_OPT_` debe coincidir exactamente con la propiedad de LanguageTool. Los logs del contenedor muestran la configuración efectiva al arrancar (los valores de password/token/secret se enmascaran).

### Montar un `server.properties` propio

```bash
docker run --rm -p 9876:9876 \
  -v "$PWD/server.properties:/languagetool/server.properties:ro" \
  languagetool-server:6.6
```

También puedes usar otra ruta:

```bash
docker run --rm -p 9876:9876 \
  -v "$PWD/mi-config.properties:/config/server.properties:ro" \
  -e LT_CONFIG_FILE=/config/server.properties \
  languagetool-server:6.6
```

## N-grams (opcional)

Los n-grams mejoran algunas sugerencias, pero ocupan disco y memoria. No se incluyen en la imagen.

```bash
docker run --rm -p 9876:9876 \
  -v "$PWD/ngrams:/ngrams:ro" \
  -e LT_OPT_languageModel=/ngrams \
  -e JAVA_XMX=4g \
  languagetool-server:6.6
```

Puedes descargar solo los n-grams de los idiomas que uses.

## FastText (opcional)

Mejora la detección automática de idioma. La imagen incluye el modelo y el binario, pero **no se activan por defecto** (LanguageTool muestra un aviso en los logs si no está configurado).

Para activar el modelo incluido:

```bash
docker run --rm -p 9876:9876 \
  -e LT_FASTTEXT=true \
  -e JAVA_XMX=2g \
  languagetool-server:6.6
```

El entrypoint añade automáticamente `fasttextModel=/opt/lt-fasttext/lid.176.bin` y `fasttextBinary=/opt/lt-fasttext/fasttext` a la configuración efectiva. Puedes sobrescribir cualquiera de las dos rutas con `LT_OPT_fasttextModel` / `LT_OPT_fasttextBinary`, o desactivarlo con `LT_FASTTEXT=false`.

Si construiste con `INCLUDE_FASTTEXT=false`, monta tus propios archivos:

```bash
docker run --rm -p 9876:9876 \
  -v "$PWD/fasttext:/fasttext:ro" \
  -e LT_OPT_fasttextModel=/fasttext/lid.176.bin \
  -e LT_OPT_fasttextBinary=/fasttext/fasttext \
  -e JAVA_XMX=2g \
  languagetool-server:6.6-min
```

LanguageTool exige que **ambas** propiedades estén definidas y que los archivos existan; si falta alguno, el contenedor falla al arrancar con un mensaje explicativo. Con `LT_FASTTEXT=false` y sin propiedades `fasttext*`, FastText queda desactivado y el aviso de detección es solo informativo.

> Nota: el modelo `lid.176.bin` se descarga de `https://dl.fbaipublicfiles.com/fasttext/supervised-models/lid.176.bin` durante el build y se distribuye bajo **CC BY-SA 3.0**. La ruta se puede cambiar con `--build-arg FASTTEXT_MODEL_URL=...`. Si redistribuyes la imagen con el modelo incluido, cumple con esa licencia o construye con `INCLUDE_FASTTEXT=false`.

## Modo HTTPS recomendado (Docker Compose + Caddy)

El `docker-compose.yml` incluido levanta dos contenedores:

- `languagetool` — el servidor, **sin puerto publicado** en el host (solo visible en la red interna de Compose).
- `caddy` — proxy inverso que publica **80/443**, redirige HTTP→HTTPS y gestiona el certificado de Let's Encrypt **automáticamente** (emisión y renovación).

### Puesta en marcha en 4 pasos

1. Copia la plantilla de configuración:

   ```bash
   cp .env.example .env
   ```

2. Edita **una sola línea** en `.env`:

   ```ini
   LT_DOMAIN=corrector.tu-dominio.es
   ```

   Usa el dominio real que la gente escribirá en el navegador, sin `https://`, sin puerto y sin barra final.

3. En tu proveedor de DNS, crea un registro **A** (y **AAAA** si usas IPv6) que apunte ese dominio a la IP pública del servidor. Abre los puertos **80** y **443** TCP en el firewall y en el router (el 80 es necesario para verificar el dominio y renovar el certificado).

   Comprueba que el dominio ya resuelve a tu servidor antes de continuar:

   ```bash
   # Linux / macOS
   getent hosts "$LT_DOMAIN"
   # Windows (PowerShell)
   Resolve-DnsName $env:LT_DOMAIN
   ```

4. Arranca y espera a que Caddy obtenga el certificado:

   ```bash
   docker compose up -d --build
   docker compose logs -f caddy
   ```

   Cuando veas `certificate obtained successfully` (o directamente al abrir `https://corrector.tu-dominio.es/v2/languages`), ya está. **No hay ningún archivo `.pem`, `.key` ni contraseña que crear.**

### Verificación

```bash
curl -i https://corrector.tu-dominio.es/v2/languages
curl --data "language=es&text=Este es un testt." \
  https://corrector.tu-dominio.es/v2/check
```

Si `curl` muestra `HTTP/2 200` y un JSON con idiomas, la cadena DNS → Caddy → LanguageTool funciona. La renovación del certificado es automática y los certificados se guardan en el volumen `caddy_data`, así que sobreviven a reinicios y actualizaciones.

### Ajustes habituales

- **Idiomas**: cambia `LT_LANGUAGES` en `docker-compose.yml` y ejecuta `docker compose up -d`.
- **FastText**: pon `LT_FASTTEXT: "false"` o cambia `INCLUDE_FASTTEXT` a `"false"` en `build.args` para una imagen más pequeña.
- **Portal en otro dominio**: descomenta `LT_ALLOW_ORIGIN` en `.env` con el origen exacto (por ejemplo `https://portal.tu-dominio.es`). Si la web y la API están en el mismo dominio, déjalo como `false`.
- **Certificados**: si quieres recibir avisos de caducidad de Let's Encrypt, añade `email tu@correo.es` dentro del bloque `{$DOMAIN}` de `Caddyfile` y ejecuta `docker compose restart caddy`. No es necesario para que funcione.
- **Solo LAN / sin dominio público**: Caddy no puede emitir certificados para un nombre que Let's Encrypt no puede verificar. Para pruebas internas, cambia la site address de `Caddyfile` por `tls internal` (certificado autofirmado) y usa `curl -k`; los navegadores mostrarán una advertencia hasta que importes la CA de Caddy.

### Comandos útiles

```bash
docker compose ps
docker compose logs -f languagetool
docker compose logs -f caddy
docker compose restart caddy
docker compose down          # conserva los certificados en caddy_data
docker compose down -v       # borra también los certificados (PP confirmación)
```

## Notas para el despliegue

- **HTTP rápido**: 9876 por defecto; cámbialo con `LT_PORT` y ajusta el mapeo `-p`. Úsalo solo en redes de confianza.
- **HTTPS recomendado**: `docker compose` publica 80/443 con Caddy; el puerto 9876 no se expone. No hay certificados que gestionar a mano.
- **DNS y firewall**: (`LT_DOMAIN`) debe resolver a la IP del servidor y los puertos 80/443 deben estar abiertos. Es lo único que Caddy no puede hacer por ti.
- **CORS**: en Compose está desactivado (`LT_ALLOW_ORIGIN=false`) porque web y API comparten dominio. Si llamas desde otro dominio, pon su origen exacto en `.env`. En `docker run` el valor por defecto sigue siendo `*`.
- **Autenticación**: el servidor open-source no trae login. Aunque vaya por HTTPS, restringe el acceso por red, proxy o VPN si no quieres que sea público.
- **Rendimiento**: `cacheSize`, `pipelineCaching`, `maxPipelinePoolSize` y `pipelinePrewarming` están en `server.properties`. En Compose se activa además `trustXForwardForHeader` para que los límites por IP usen la IP real del visitante.
- **Persistencia**: LanguageTool es stateless. En modo HTTPS, Caddy guarda certificados y configuración en los volúmenes `caddy_data` y `caddy_config`.
- **Logs**: `docker logs -f languagetool` (o `docker compose logs -f languagetool`) muestra idiomas, configuración efectiva y peticiones. `docker compose logs -f caddy` muestra emisión/renovación de certificados.

## Solución de problemas

- `LanguageFilter: no language class matched for: ...` → el código indicado en `LT_LANGUAGES` no existe; los logs listan los códigos soportados.
- El healthcheck sale `unhealthy` → comprueba que `LT_PORT` coincide con el puerto mapeado y que `/v2/languages` responde.
- Era 500 en `/v2/check` con un idioma → probablemente no está en `LT_LANGUAGES`; añádelo y reinicia.
- `Address already in use` → otro proceso usa 9876; cambia `LT_PORT` o el puerto host.
- `FastText: both fasttextModel and fasttextBinary must be configured` → define ambas propiedades con `LT_OPT_*` o activa `LT_FASTTEXT=true`.
- `FastText: model not found at ...` → construye con `INCLUDE_FASTTEXT=true` (por defecto) o monta tu propio modelo. El mensaje también aparece si usaste `INCLUDE_FASTTEXT=false` y pediste `LT_FASTTEXT=true`.
- `Define LT_DOMAIN en el archivo .env` → copia `.env.example` como `.env` y rellena tu dominio.
- Caddy no consigue el certificado → comprueba que `LT_DOMAIN` resuelve a la IP pública del servidor (`Resolve-DnsName` / `getent hosts`) y que los puertos 80 y 443 TCP están abiertos. Revisa `docker compose logs caddy`; si el dominio es nuevo, espera unos minutos por la propagación DNS.
- `502 Bad Gateway` desde Caddy → `docker compose ps`; si `languagetool` no está `healthy`, mira `docker compose logs languagetool`.
- El navegador muestra aviso de certificado → solo debería pasar si usaste `tls internal` para LAN o si el dominio no coincide con `LT_DOMAIN`. Para un dominio público, Caddy usa Let's Encrypt y no debería haber aviso.

## Estructura del repositorio

| Archivo | Uso |
|---|---|
| `Dockerfile` | Definición de la imagen (multi-stage, argumentos de build). |
| `entrypoint.sh` | Configuración efectiva, filtro de idiomas, opciones FastText y arranque. |
| `LanguageFilter.java` | Ayudante compilado en el build para registrar solo los idiomas solicitados. |
| `server.properties` | Configuración base del servidor (se puede montar desde el host). |
| `docker-compose.yml` | Despliegue HTTPS: LanguageTool + Caddy, sin publicar el 9876. |
| `Caddyfile` | Proxy inverso, HTTPS automático y cabeceras de seguridad. |
| `.env.example` | Plantilla con el único valor obligatorio: `LT_DOMAIN`. |
| `LICENSE` / `NOTICE.md` | Licencia del código de este repo y atribuciones de terceros. |
| `SECURITY.md` | Recomendaciones de seguridad y cómo reportar vulnerabilidades. |
| `.dockerignore` / `.gitignore` | Excluyen datos locales del contexto de build y de Git. |

## Licencias

El código de este repositorio (Dockerfile, scripts y documentación) se publica bajo **MIT** (`LICENSE`). Los componentes de terceros tienen sus propias licencias, resumidas en `NOTICE.md`: LanguageTool (LGPL-2.1-or-later), fastText (MIT), modelo `lid.176.bin` (CC BY-SA 3.0), Caddy (Apache-2.0) y las imágenes base Eclipse Temurin / Alpine.

## Referencias

- Servidor HTTP oficial: https://dev.languagetool.org/http-server
- API HTTP: https://languagetool.org/http-api/swagger-ui/#/default
- Descargas: https://languagetool.org/download/
