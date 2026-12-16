# Servidor de LanguageTool a Docker

Imatge Docker lleugera i configurable per desplegar el **servidor HTTP de LanguageTool** a qualsevol servidor.

> [!WARNING]
> El servidor de LanguageTool **no implementa autenticació**. El mode `docker run` està pensat per a ús local o xarxes de confiança: escolta en totes les interfícies (`LT_PUBLIC=true`), permet CORS des de qualsevol origen (`LT_ALLOW_ORIGIN=*`) i serveix **HTTP sense xifrar**. Per a un desplegament protegit, fes servir el mode Compose amb HTTPS automàtic. Vegeu [Notes per al desplegament](#notes-per-al-desplegament).

## Dues maneres de fer-ho servir

| Mode | Ordre | Quan fer-lo servir |
|---|---|---|
| **Ràpid (HTTP)** | `docker run ... -p 9876:9876 languagetool-server:6.6` | Proves, LAN de confiança, integracions internes. Sense certificats. |
| **Recomanat (HTTPS)** | `docker compose up -d` | Servidor accessible des d'Internet o d'una xarxa corporativa. Caddy obté i renova el certificat automàticament. |

En el mode HTTPS, **no cal generar, copiar ni renovar certificats**: només indiques el teu domini i obres els ports 80/443. El port 9876 queda amagat; només s'exposa HTTPS.

## Resum de la investigació

LanguageTool inclou un servidor HTTP integrat. La manera oficial d'arrencar-lo és:

```bash
java -cp languagetool-server.jar org.languagetool.server.HTTPServer \
  --config server.properties --port 8081 --public --allow-origin '*'
```

- `--port` defineix el port d'escolta (per defecte 8081; aquí fem servir **9876**).
- `--public` és necessari per escoltar en totes les interfícies i acceptar peticions des d'altres equips.
- `--allow-origin` controla el CORS; `*` permet crides des de qualsevol lloc web.
- `server.properties` permet ajustar memòries cau, límits, n-grams, fastText, regles desactivades, etc.
- Es recomana exposar-lo darrere d'un servidor intermediari invers amb HTTPS.

Fonts: [dev.languagetool.org/http-server](https://dev.languagetool.org/http-server) i [API HTTP](https://languagetool.org/http-api/swagger-ui/#/default).

## Què inclou aquesta imatge

- LanguageTool 6.6 oficial (configurable amb `LT_VERSION` / `LT_DOWNLOAD_URL`).
- Java 17 JRE sobre Alpine (`eclipse-temurin:17-jre-alpine`).
- **Port 9876 per defecte**, configurable amb `LT_PORT`.
- **Selecció d'idiomes en calent** mitjançant `LT_LANGUAGES` (no cal reconstruir la imatge).
- Configuració molt flexible:
  - `server.properties` que es pot muntar des de l'amfitrió.
  - Variables `LT_OPT_<propietat>` que s'afegeixen a la configuració en temps d'arrencada.
  - Opcions de JVM (`JAVA_XMS`, `JAVA_XMX`, `JAVA_OPTS`) i arguments extra (`LT_EXTRA_ARGS`).
- Comprovació d'estat a `/v2/languages` (independent de l'idioma configurat).
- Biblioteques natives mínimes per a Hunspell (`libstdc++`, `libc6-compat`), necessàries per a la correcció ortogràfica de l'alemany i d'altres idiomes.
- Procés executat amb un usuari sense privilegis.
- **FastText inclòs però desactivat per defecte**: s'activa amb una variable d'entorn, sense reconstruir.
- **Perfil HTTPS opcional**: `docker-compose.yml` afegeix Caddy amb certificats automàtics; la imatge sola continua sent HTTP pur.
- Sense n-grams inclosos: es poden muntar com a volums si cal.

## Construcció

```bash
docker build --build-arg LT_VERSION=6.6 -t languagetool-server:6.6 .
```

La imatge inclou el model `lid.176.bin` (~125 MB) i l'executable `fasttext` compilat des del codi font oficial. Si no necessites fastText, pots excloure'l per reduir la imatge a ~937 MB:

```bash
docker build --build-arg LT_VERSION=6.6 --build-arg INCLUDE_FASTTEXT=false \
  -t languagetool-server:6.6-min .
```

Opcionalment, fixa les sumes SHA-256 de les descàrregues perquè la construcció falli si el contingut canvia:

```bash
docker build \
  --build-arg LT_VERSION=6.6 \
  --build-arg LT_SHA256=<sha256-del-zip> \
  --build-arg FASTTEXT_SOURCE_SHA256=<sha256-del-tar.gz> \
  --build-arg FASTTEXT_MODEL_SHA256=<sha256-de-lid.176.bin> \
  -t languagetool-server:6.6 .
```

Els tres arguments són buits per defecte: calcula el valor amb `sha256sum` (o `Get-FileHash` a PowerShell) sobre la URL corresponent. Comprova sempre que la URL és l'oficial abans d'acceptar un hash.

O amb Docker Compose (mode HTTPS; abans copia `.env.example` a `.env` i ajusta `LT_DOMAIN`):

```bash
docker compose up -d --build
```

## Execució

```bash
docker run --rm -p 9876:9876 --name languagetool languagetool-server:6.6
```

Per provar-ho:

```bash
# Idiomes registrats
curl http://localhost:9876/v2/languages

# Comprovació (es recomana POST)
curl --data "language=es&text=Este es un testt." http://localhost:9876/v2/check
curl --data "language=ca&text=Aquesta és una provva." http://localhost:9876/v2/check
curl --data "language=en-US&text=This is a testt." http://localhost:9876/v2/check
curl --data "language=fr&text=Ceci est un testt." http://localhost:9876/v2/check
curl --data "language=de-DE&text=Das Wetter ist shön." http://localhost:9876/v2/check
```

## Variables d'entorn

| Variable | Valor per defecte | Descripció |
|---|---:|---|
| `LT_PORT` | `9876` | Port HTTP dins del contenidor (i de la comprovació d'estat). |
| `LT_LANGUAGES` | `es,ca,en,fr,de` | Idiomes registrats. Vegeu la secció següent. |
| `LT_FASTTEXT` | `false` | Activa el model fastText inclòs per millorar la detecció d'idioma. Vegeu la secció següent. |
| `JAVA_XMS` | `256m` | Memòria inicial de la JVM. |
| `JAVA_XMX` | `1g` | Memòria màxima de la JVM. Puja a `2g`/`4g` si fas servir n-grams o textos llargs. |
| `JAVA_OPTS` | *(buit)* | Opcions extra de la JVM, p. ex. `-XX:+UseG1GC`. |
| `LT_PUBLIC` | `true` | Afegeix `--public` per escoltar fora del contenidor. |
| `LT_ALLOW_ORIGIN` | `*` | Valor de `--allow-origin`. Fes servir `false` per no enviar-lo, o el teu domini per restringir el CORS. |
| `LT_CONFIG_FILE` | `/languagetool/server.properties` | Ruta del fitxer de configuració base dins del contenidor. |
| `LT_EXTRA_ARGS` | *(buit)* | Arguments extra del servidor, p. ex. `--verbose`. |
| `LT_OPT_<propietat>` | *(cap)* | Injecta una propietat a `server.properties`. |

### Idiomes (`LT_LANGUAGES`)

La distribució oficial inclou tots els idiomes, però aquesta imatge **només registra** els que indiques. Això redueix la feina d'arrencada i el consum de memòria, i fa explícit quins idiomes ofereix el servidor.

- Per defecte: `es,ca,en,fr,de`.
- S'accepten codis curts, codis complets o noms de classe Java:
  - `es` → castellà (inclou la variant voseo).
  - `ca` → català (inclou el valencià i el balear).
  - `en` → totes les variants de l'anglès (`en-US`, `en-GB`, etc.). També pots demanar `en-US` concret.
  - `fr` → francès.
  - `de` → alemany i variants (Àustria, Suïssa, alemany simple).
  - Exemple amb l'italià afegit: `LT_LANGUAGES=es,ca,en,fr,de,it`.
- `LT_LANGUAGES=all` desactiva el filtre i registra tots els idiomes de la distribució.
- **El portuguès (`pt`) es registra sempre**: el detector d'idioma de LanguageTool el necessita internament (`CommonWordsDetector`). Per això `/v2/languages` mostrarà també `pt` encara que no sigui a `LT_LANGUAGES`. No és un error de configuració.
- El filtre s'aplica en arrencar. Si indiques un codi no admès, el contenidor **falla immediatament** i mostra els codis disponibles als registres (`docker logs languagetool`).
- No cal reconstruir la imatge per afegir o treure idiomes: canvia la variable i reinicia el contenidor.
- Si necessites un idioma **no inclòs** a la distribució, pots afegir-lo com a idioma dinàmic amb un diccionari propi mitjançant `LT_OPT_lang-xx=Nom` i `LT_OPT_lang-xx-dictPath=/ruta/diccionari.dict`. Aquests codis s'exclouen automàticament de la validació estàtica del filtre.

> Nota: el filtre limita els idiomes que LanguageTool registra internament. Les peticions fan servir el paràmetre estàndard `language=...` (per exemple `ca-ES-valencia`) i només funcionaran per als idiomes activats.

### Configuració de LanguageTool amb `LT_OPT_*`

Qualsevol propietat admesa per `server.properties` es pot passar com a variable:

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

El nom després de `LT_OPT_` ha de coincidir exactament amb la propietat de LanguageTool. Els registres del contenidor mostren la configuració efectiva en arrencar (els valors de password/token/secret es mostren com a `****`).

### Muntar un `server.properties` propi

```bash
docker run --rm -p 9876:9876 \
  -v "$PWD/server.properties:/languagetool/server.properties:ro" \
  languagetool-server:6.6
```

També pots fer servir una altra ruta:

```bash
docker run --rm -p 9876:9876 \
  -v "$PWD/mi-config.properties:/config/server.properties:ro" \
  -e LT_CONFIG_FILE=/config/server.properties \
  languagetool-server:6.6
```

## N-grams (opcional)

Els n-grams milloren algunes suggerències, però ocupen disc i memòria. No s'inclouen a la imatge.

```bash
docker run --rm -p 9876:9876 \
  -v "$PWD/ngrams:/ngrams:ro" \
  -e LT_OPT_languageModel=/ngrams \
  -e JAVA_XMX=4g \
  languagetool-server:6.6
```

Pots descarregar només els n-grams dels idiomes que facis servir.

## FastText (opcional)

Millora la detecció automàtica d'idioma. La imatge inclou el model i l'executable, però **no s'activen per defecte** (LanguageTool mostra un avís als registres si no està configurat).

Per activar el model inclòs:

```bash
docker run --rm -p 9876:9876 \
  -e LT_FASTTEXT=true \
  -e JAVA_XMX=2g \
  languagetool-server:6.6
```

El punt d'entrada afegeix automàticament `fasttextModel=/opt/lt-fasttext/lid.176.bin` i `fasttextBinary=/opt/lt-fasttext/fasttext` a la configuració efectiva. Pots sobrescriure qualsevol de les dues rutes amb `LT_OPT_fasttextModel` / `LT_OPT_fasttextBinary`, o desactivar-ho amb `LT_FASTTEXT=false`.

Si has construït amb `INCLUDE_FASTTEXT=false`, munta els teus fitxers:

```bash
docker run --rm -p 9876:9876 \
  -v "$PWD/fasttext:/fasttext:ro" \
  -e LT_OPT_fasttextModel=/fasttext/lid.176.bin \
  -e LT_OPT_fasttextBinary=/fasttext/fasttext \
  -e JAVA_XMX=2g \
  languagetool-server:6.6-min
```

LanguageTool exigeix que **ambdues** propietats estiguin definides i que els fitxers existeixin; si falta alguna cosa, el contenidor falla en arrencar amb un missatge explicatiu. Amb `LT_FASTTEXT=false` i sense propietats `fasttext*`, fastText queda desactivat i l'avís de detecció és només informatiu.

> Nota: el model `lid.176.bin` es descarrega de `https://dl.fbaipublicfiles.com/fasttext/supervised-models/lid.176.bin` durant la construcció i es distribueix sota **CC BY-SA 3.0**. La ruta es pot canviar amb `--build-arg FASTTEXT_MODEL_URL=...`. Si redistribueixes la imatge amb el model inclòs, compleix aquesta llicència o construeix amb `INCLUDE_FASTTEXT=false`.

## Mode HTTPS recomanat (Docker Compose + Caddy)

El `docker-compose.yml` inclòs aixeca dos contenidors:

- `languagetool` — el servidor, **sense cap port publicat** a l'amfitrió (només visible a la xarxa interna de Compose).
- `caddy` — servidor intermediari invers que publica **80/443**, redirigeix HTTP→HTTPS i gestiona el certificat de Let's Encrypt **automàticament** (emissió i renovació).

### Posada en marxa en 4 passos

1. Copia la plantilla de configuració:

   ```bash
   cp .env.example .env
   ```

2. Edita **una sola línia** a `.env`:

   ```ini
   LT_DOMAIN=corrector.exemple.org
   ```

   Fes servir el domini real que la gent escriurà al navegador, sense `https://`, sense port i sense barra final.

3. Al teu proveïdor de DNS, crea un registre **A** (i **AAAA** si fas servir IPv6) que apunti aquest domini a la IP pública del servidor. Obre els ports **80** i **443** TCP al tallafoc i a l'encaminador (el 80 cal per verificar el domini i renovar el certificat).

   Comprova que el domini ja resol al teu servidor abans de continuar:

   ```bash
   # Linux / macOS
   getent hosts "$LT_DOMAIN"
   # Windows (PowerShell)
   Resolve-DnsName $env:LT_DOMAIN
   ```

4. Arrenca i espera que Caddy obtingui el certificat:

   ```bash
   docker compose up -d --build
   docker compose logs -f caddy
   ```

   Quan vegis `certificate obtained successfully` (o directament en obrir `https://corrector.exemple.org/v2/languages`), ja està. **No hi ha cap fitxer `.pem`, `.key` ni contrasenya que calgui crear.**

### Verificació

```bash
curl -i https://corrector.exemple.org/v2/languages
curl --data "language=es&text=Este es un testt." \
  https://corrector.exemple.org/v2/check
```

Si `curl` mostra `HTTP/2 200` i un JSON amb idiomes, la cadena DNS → Caddy → LanguageTool funciona. La renovació del certificat és automàtica i els certificats es guarden al volum `caddy_data`, així que sobreviuen a reinicis i actualitzacions.

### Ajustos habituals

- **Idiomes**: canvia `LT_LANGUAGES` a `docker-compose.yml` i executa `docker compose up -d`.
- **FastText**: posa `LT_FASTTEXT: "false"` o canvia `INCLUDE_FASTTEXT` a `"false"` a `build.args` per a una imatge més petita.
- **Portal en un altre domini**: descomenta `LT_ALLOW_ORIGIN` a `.env` amb l'origen exacte (per exemple `https://portal.exemple.org`). Si la web i l'API són al mateix domini, deixa-ho com a `false`.
- **Certificats**: si vols rebre avisos de caducitat de Let's Encrypt, afegeix `email el-teu-correu@exemple.org` dins del bloc `{$DOMAIN}` de `Caddyfile` i executa `docker compose restart caddy`. No cal perquè funcioni.
- **Només LAN / sense domini públic**: Caddy no pot emetre certificats per a un nom que Let's Encrypt no pot verificar. Per a proves internes, canvia l'adreça del lloc a `Caddyfile` per `tls internal` (certificat autofirmat) i fes servir `curl -k`; els navegadors mostraran un avís fins que importis la CA de Caddy.

### Ordres útils

```bash
docker compose ps
docker compose logs -f languagetool
docker compose logs -f caddy
docker compose restart caddy
docker compose down          # conserva els certificats a caddy_data
docker compose down -v       # esborra també els certificats (cal confirmar-ho)
```

## Notes per al desplegament

- **HTTP ràpid**: 9876 per defecte; canvia'l amb `LT_PORT` i ajusta l'assignació del port `-p`. Fes-lo servir només en xarxes de confiança.
- **HTTPS recomanat**: `docker compose` publica 80/443 amb Caddy; el port 9876 no s'exposa. No hi ha certificats que gestionar a mà.
- **DNS i tallafoc**: `LT_DOMAIN` ha de resoldre a la IP del servidor i els ports 80/443 han d'estar oberts. És l'únic que Caddy no pot fer per tu des del contenidor.
- **CORS**: a Compose està desactivat (`LT_ALLOW_ORIGIN=false`) perquè la web i l'API comparteixen domini. Si crides des d'un altre domini, posa el seu origen exacte a `.env`. A `docker run` el valor per defecte continua sent `*`.
- **Autenticació**: el servidor de codi obert no inclou cap autenticació. Tot i anar per HTTPS, restringeix l'accés per xarxa, servidor intermediari o VPN si no vols que sigui públic.
- **Rendiment**: `cacheSize`, `pipelineCaching`, `maxPipelinePoolSize` i `pipelinePrewarming` són a `server.properties`. A Compose s'activa a més `trustXForwardForHeader` perquè els límits per IP usin la IP real del visitant.
- **Persistència**: LanguageTool no té estat. En mode HTTPS, Caddy desa els certificats i la configuració als volums `caddy_data` i `caddy_config`.
- **Registres**: `docker logs -f languagetool` (o `docker compose logs -f languagetool`) mostra els idiomes, la configuració efectiva i les peticions. `docker compose logs -f caddy` mostra l'emissió i la renovació de certificats.

## Solució de problemes

- `LanguageFilter: cap classe d'idioma coincident per a: ...` → el codi indicat a `LT_LANGUAGES` no existeix; els registres mostren els codis admesos.
- La comprovació d'estat surt `unhealthy` → comprova que `LT_PORT` coincideix amb el port publicat i que `/v2/languages` respon.
- Error 500 a `/v2/check` amb un idioma → probablement no és a `LT_LANGUAGES`; afegeix-lo i reinicia.
- `Address already in use` → un altre procés fa servir 9876; canvia `LT_PORT` o el port de l'amfitrió.
- `FastText: s'han de configurar tant fasttextModel com fasttextBinary` → defineix les dues propietats amb `LT_OPT_*` o activa `LT_FASTTEXT=true`.
- `FastText: model no trobat a ...` → construeix amb `INCLUDE_FASTTEXT=true` (per defecte) o munta el teu propi model. El missatge també apareix si has fet servir `INCLUDE_FASTTEXT=false` i has demanat `LT_FASTTEXT=true`.
- `Defineix LT_DOMAIN al fitxer .env` → copia `.env.example` com a `.env` i omple el teu domini.
- Caddy no aconsegueix el certificat → comprova que `LT_DOMAIN` resol a la IP pública del servidor (`Resolve-DnsName` / `getent hosts`) i que els ports 80 i 443 TCP estan oberts. Revisa `docker compose logs caddy`; si el domini és nou, espera uns minuts per a la propagació del DNS.
- `502 Bad Gateway` des de Caddy → `docker compose ps`; si `languagetool` no està `healthy`, mira `docker compose logs languagetool`.
- El navegador mostra un avís de certificat → només hauria de passar si has fet servir `tls internal` per a LAN o si el domini no coincideix amb `LT_DOMAIN`. Per a un domini públic, Caddy fa servir Let's Encrypt i no hauria de mostrar cap avís.

## Estructura del repositori

| Fitxer | Ús |
|---|---|
| `Dockerfile` | Definició de la imatge (construcció en diverses etapes, arguments de construcció). |
| `entrypoint.sh` | Configuració efectiva, filtre d'idiomes, opcions de FastText i arrencada. |
| `LanguageFilter.java` | Ajudant compilat durant la construcció per registrar només els idiomes sol·licitats. |
| `server.properties` | Configuració base del servidor (es pot muntar des de l'amfitrió). |
| `docker-compose.yml` | Desplegament HTTPS: LanguageTool + Caddy, sense publicar el 9876. |
| `Caddyfile` | Servidor intermediari invers, HTTPS automàtic i capçaleres de seguretat. |
| `.env.example` | Plantilla amb l'únic valor obligatori: `LT_DOMAIN`. |
| `LICENSE` / `NOTICE.md` | Llicència del codi d'aquest repositori i atribucions de tercers. |
| `SECURITY.md` | Recomanacions de seguretat i com comunicar vulnerabilitats. |
| `.dockerignore` / `.gitignore` | Exclouen dades locals del context de construcció i de Git. |

## Llicències

El codi d'aquest repositori (Dockerfile, scripts i documentació) es publica sota llicència **MIT** (`LICENSE`). Els components de tercers tenen les seves pròpies llicències, resumides a `NOTICE.md`: LanguageTool (LGPL-2.1-or-later), fastText (MIT), model `lid.176.bin` (CC BY-SA 3.0), Caddy (Apache-2.0) i les imatges base Eclipse Temurin / Alpine. El text de `LICENSE` es manté en anglès perquè és la forma canònica i vàlida legalment.

## Referències

- Servidor HTTP oficial: https://dev.languagetool.org/http-server
- API HTTP: https://languagetool.org/http-api/swagger-ui/#/default
- Descàrregues: https://languagetool.org/download/
