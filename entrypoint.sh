#!/usr/bin/env bash
set -euo pipefail

DIST=/opt/languagetool
RUNTIME=/runtime/languagetool
RESOURCES=/opt/lt-resources

export CONFIG_FILE="${LT_CONFIG_FILE:-/languagetool/server.properties}"
PORT="${LT_PORT:-9876}"
XMS="${JAVA_XMS:-256m}"
XMX="${JAVA_XMX:-1g}"
JAVA_OPTS="${JAVA_OPTS:-}"
EXTRA_ARGS="${LT_EXTRA_ARGS:-}"
ALLOW_ORIGIN="${LT_ALLOW_ORIGIN:-*}"
PUBLIC="${LT_PUBLIC:-true}"
LANGUAGES="${LT_LANGUAGES:-es,ca,en,fr,de}"

# ---------------------------------------------------------------------------
# Construeix el server.properties efectiu: fitxer base + overrides d'LT_OPT_*.
# ---------------------------------------------------------------------------
{
  if [ -f "$CONFIG_FILE" ]; then
    cat "$CONFIG_FILE"
  fi

  while IFS= read -r name; do
    if [ "$name" = "CONFIG_FILE" ]; then
      continue
    fi
    value="${!name:-}"
    key="${name#LT_OPT_}"
    if [ -n "$key" ]; then
      echo "${key}=${value}"
    fi
  done < <(compgen -v | grep -E '^(LT_OPT_|CONFIG_FILE$)' | sort) || true
} > /tmp/server.properties.effective

echo >> /tmp/server.properties.effective

# ---------------------------------------------------------------------------
# FastText (opcional). La imatge inclou el model i l'executable, però només es
# fan servir quan LT_FASTTEXT=true o quan s'han definit rutes LT_OPT_* explícites.
# ---------------------------------------------------------------------------
FASTTEXT_DIR=/opt/lt-fasttext
FASTTEXT_ENABLED="${LT_FASTTEXT:-false}"

if [ "$FASTTEXT_ENABLED" = "true" ] || [ "$FASTTEXT_ENABLED" = "1" ] || [ "$FASTTEXT_ENABLED" = "yes" ]; then
  if ! grep -q '^fasttextModel=' /tmp/server.properties.effective; then
    echo "fasttextModel=${FASTTEXT_DIR}/lid.176.bin" >> /tmp/server.properties.effective
  fi
  if ! grep -q '^fasttextBinary=' /tmp/server.properties.effective; then
    echo "fasttextBinary=${FASTTEXT_DIR}/fasttext" >> /tmp/server.properties.effective
  fi
fi

MODEL_SET="$(grep -c '^fasttextModel=' /tmp/server.properties.effective || true)"
BINARY_SET="$(grep -c '^fasttextBinary=' /tmp/server.properties.effective || true)"

if [ "$MODEL_SET" -gt 0 ] || [ "$BINARY_SET" -gt 0 ]; then
  if [ "$MODEL_SET" -eq 0 ] || [ "$BINARY_SET" -eq 0 ]; then
    echo "FastText: s'han de configurar tant fasttextModel com fasttextBinary" >&2
    exit 4
  fi

  MODEL_PATH="$(awk -F= '/^fasttextModel=/{path=$2} END{print path}' /tmp/server.properties.effective)"
  BINARY_PATH="$(awk -F= '/^fasttextBinary=/{path=$2} END{print path}' /tmp/server.properties.effective)"

  if [ ! -f "$MODEL_PATH" ]; then
    echo "FastText: model no trobat a ${MODEL_PATH}. Reconstrueix amb --build-arg INCLUDE_FASTTEXT=true o munta el teu propi model." >&2
    exit 4
  fi
  if [ ! -x "$BINARY_PATH" ]; then
    echo "FastText: executable no trobat a ${BINARY_PATH}. Reconstrueix amb --build-arg INCLUDE_FASTTEXT=true o munta el teu propi executable." >&2
    exit 4
  fi
  echo "FastText: activat (model=${MODEL_PATH}, executable=${BINARY_PATH})"
else
  echo "FastText: desactivat (defineix LT_FASTTEXT=true per activar el model inclòs)"
fi

# ---------------------------------------------------------------------------
# Selecció d'idiomes.
#
# LanguageTool descobreix els idiomes a partir de cada còpia de
# META-INF/org/languagetool/language-module.properties que troba al classpath.
# Aquests fitxers són dins dels fitxers language-*.jar; posar els jars al
# classpath tornaria a registrar tots els idiomes. En canvi, cada jar permès es
# desempaqueta en un directori de recursos privat i només se'n conserva el
# fitxer de propietats filtrat; els jars originals continuen disponibles per a
# les seves regles i diccionaris.
# ---------------------------------------------------------------------------
DYNAMIC_CODES="$(awk -F= '
  /^lang-[A-Za-z-]+=/ {
    key = $1
    if (key !~ /-dictPath$/) {
      sub(/^lang-/, "", key)
      out = out (out ? "," : "") key
    }
  }
  END { print out }
' /tmp/server.properties.effective)"

STATIC_LANGS=""
if [ -n "$LANGUAGES" ] && [ "$LANGUAGES" != "all" ] && [ "$LANGUAGES" != "*" ]; then
  IFS=',' read -r -a requested <<< "$LANGUAGES"
  IFS=',' read -r -a dynamic <<< "${DYNAMIC_CODES:-}"
  for code in "${requested[@]}"; do
    [ -n "$code" ] || continue
    skip=false
    for dyn in "${dynamic[@]}"; do
      if [ "${code,,}" = "${dyn,,}" ]; then
        skip=true
        break
      fi
    done
    if [ "$skip" = false ]; then
      STATIC_LANGS="${STATIC_LANGS:+$STATIC_LANGS,}${code}"
    fi
  done
else
  STATIC_LANGS="$LANGUAGES"
fi

echo "=== Selecció d'idiomes ==="
echo "Idiomes sol·licitats: ${LANGUAGES:-<buit>}"
[ -z "$DYNAMIC_CODES" ] || echo "Idiomes dinàmics de la configuració: ${DYNAMIC_CODES}"

rm -rf "$RUNTIME"
# L'usuari del servei no pot escriure a /opt, per això buidem el directori de
# recursos en lloc de suprimir-lo i tornar-lo a crear.
find "$RESOURCES" -mindepth 1 -exec rm -rf {} + 2>/dev/null || true
mkdir -p "$RUNTIME" "$RESOURCES/META-INF/org/languagetool" "$RUNTIME/libs"

# Enllaça els fitxers de la distribució en temps d'execució; no es dupliquen fitxers grans.
for entry in "$DIST"/* "$DIST"/.[!.]*; do
  [ -e "$entry" ] || continue
  base="$(basename "$entry")"
  case "$base" in
    META-INF|libs) continue ;;
  esac
  if [ "$base" = "languagetool-server.jar" ]; then
    # Copia, no enllaça: el manifest del jar conté Class-Path: ./ i Java el
    # resol a partir de la ubicació real del jar. Un enllaç simbòlic deixaria
    # visible el language-module.properties sense filtrar de la distribució immutable.
    cp "$entry" "$RUNTIME/$base"
    continue
  fi
  ln -s "$entry" "$RUNTIME/$base"
done

for jar in "$DIST"/libs/*; do
  [ -e "$jar" ] || continue
  base="$(basename "$jar")"
  ln -s "$jar" "$RUNTIME/libs/$base"
done

if [ -z "$LANGUAGES" ] || [ "$LANGUAGES" = "all" ] || [ "$LANGUAGES" = "*" ]; then
  echo "Tots els idiomes estàtics activats (LT_LANGUAGES=${LANGUAGES:-<buit>})"
  cat "$DIST/META-INF/org/languagetool/language-module.properties" \
    > "$RESOURCES/META-INF/org/languagetool/language-module.properties"
else
  # L'identificador d'idioma predeterminat de LanguageTool depèn fermament del
  # portuguès (CommonWordsDetector fa servir Languages.getLanguageForShortCode("pt")
  # durant la inicialització estàtica). El mantenim registrat encara que no es demani.
  case ",${STATIC_LANGS// /}," in
    *,pt,*) ;;
    *) STATIC_LANGS="${STATIC_LANGS:+$STATIC_LANGS,}pt" ;;
  esac
  FILTER_VALUE="$STATIC_LANGS"
  [ -n "$FILTER_VALUE" ] || FILTER_VALUE="none"
  java -cp "/opt/lt-filter:/opt/languagetool/languagetool-server.jar:/opt/languagetool/libs/*" \
    LanguageFilter "$FILTER_VALUE" \
    "$DIST/META-INF/org/languagetool/language-module.properties" \
    "$RESOURCES/META-INF/org/languagetool/language-module.properties"
fi

# ---------------------------------------------------------------------------
# Mostra la configuració efectiva (els secrets s'enmascaren)
# ---------------------------------------------------------------------------
echo "=== Configuració del servidor de LanguageTool ==="
echo "Port: ${PORT}"
echo "Java: -Xms${XMS} -Xmx${XMX} ${JAVA_OPTS}"
echo "Públic: ${PUBLIC}"
echo "Origen permès: ${ALLOW_ORIGIN}"
echo "Fitxer de configuració: ${CONFIG_FILE} (configuració efectiva a continuació)"
echo "-----------------------------------------"
awk -F= '
  BEGIN { OFS="=" }
  /^[^#=]*=.*/ {
    key = tolower($1)
    if (key ~ /(password|token|secret|apikey)/) {
      $2 = "****"
      for (i = 3; i <= NF; i++) $i = ""
    }
    print
    next
  }
  { print }
' /tmp/server.properties.effective
echo "========================================="

ARGS=(
  -Xms"${XMS}"
  -Xmx"${XMX}"
)

read -r -a JAVA_EXTRA <<< "${JAVA_OPTS}"
if [ ${#JAVA_EXTRA[@]} -gt 0 ]; then
  ARGS+=("${JAVA_EXTRA[@]}")
fi

CLASSPATH="languagetool-server.jar:${RESOURCES}:libs/*"

LT_ARGS=(
  -cp "${CLASSPATH}"
  org.languagetool.server.HTTPServer
  --config /tmp/server.properties.effective
  --port "${PORT}"
)

if [ -n "${ALLOW_ORIGIN}" ] && [ "${ALLOW_ORIGIN}" != "false" ] && [ "${ALLOW_ORIGIN}" != "0" ]; then
  LT_ARGS+=(--allow-origin "${ALLOW_ORIGIN}")
fi

if [ "${PUBLIC}" = "true" ] || [ "${PUBLIC}" = "1" ] || [ "${PUBLIC}" = "yes" ]; then
  LT_ARGS+=(--public)
fi

read -r -a EXTRA <<< "${EXTRA_ARGS}"
if [ ${#EXTRA[@]} -gt 0 ]; then
  LT_ARGS+=("${EXTRA[@]}")
fi

cd "$RUNTIME"
exec java "${ARGS[@]}" "${LT_ARGS[@]}"
