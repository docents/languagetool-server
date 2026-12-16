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
# Build effective server.properties: base file + LT_OPT_* env overrides.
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
# FastText (optional). The image bundles the model and binary, but they are
# only used when LT_FASTTEXT=true or when explicit LT_OPT_* paths are set.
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
    echo "FastText: both fasttextModel and fasttextBinary must be configured" >&2
    exit 4
  fi

  MODEL_PATH="$(awk -F= '/^fasttextModel=/{path=$2} END{print path}' /tmp/server.properties.effective)"
  BINARY_PATH="$(awk -F= '/^fasttextBinary=/{path=$2} END{print path}' /tmp/server.properties.effective)"

  if [ ! -f "$MODEL_PATH" ]; then
    echo "FastText: model not found at ${MODEL_PATH}. Rebuild with --build-arg INCLUDE_FASTTEXT=true or mount your own model." >&2
    exit 4
  fi
  if [ ! -x "$BINARY_PATH" ]; then
    echo "FastText: executable not found at ${BINARY_PATH}. Rebuild with --build-arg INCLUDE_FASTTEXT=true or mount your own binary." >&2
    exit 4
  fi
  echo "FastText: enabled (model=${MODEL_PATH}, binary=${BINARY_PATH})"
else
  echo "FastText: disabled (set LT_FASTTEXT=true to enable the bundled model)"
fi

# ---------------------------------------------------------------------------
# Language selection.
#
# LanguageTool discovers languages from every copy of
# META-INF/org/languagetool/language-module.properties on the classpath. Those
# files are inside language-*.jar files, so copying the jars onto the classpath
# would re-register all languages. Instead, each allowed jar is unpacked into a
# private resources directory and only its filtered properties file is kept;
# the original jars stay available for their rules/dictionaries.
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

echo "=== Language selection ==="
echo "Requested languages: ${LANGUAGES:-<empty>}"
[ -z "$DYNAMIC_CODES" ] || echo "Dynamic languages from config: ${DYNAMIC_CODES}"

rm -rf "$RUNTIME"
# /opt is not writable by the service user, so clear the resources directory
# instead of removing/recreating it.
find "$RESOURCES" -mindepth 1 -exec rm -rf {} + 2>/dev/null || true
mkdir -p "$RUNTIME" "$RESOURCES/META-INF/org/languagetool" "$RUNTIME/libs"

# Link distribution files at runtime; no large files are duplicated.
for entry in "$DIST"/* "$DIST"/.[!.]*; do
  [ -e "$entry" ] || continue
  base="$(basename "$entry")"
  case "$base" in
    META-INF|libs) continue ;;
  esac
  if [ "$base" = "languagetool-server.jar" ]; then
    # Copy, do not symlink: the jar manifest has Class-Path: ./ which Java
    # resolves against the real jar location. A symlink would expose the
    # immutable distribution's unfiltered META-INF/language-module.properties.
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
  echo "All static languages enabled (LT_LANGUAGES=${LANGUAGES:-<empty>})"
  cat "$DIST/META-INF/org/languagetool/language-module.properties" \
    > "$RESOURCES/META-INF/org/languagetool/language-module.properties"
else
  # LanguageTool's default language identifier has a hard dependency on
  # Portuguese (CommonWordsDetector uses Languages.getLanguageForShortCode("pt")
  # during static initialization). Keep it registered even when not requested.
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
# Show effective configuration (mask secrets)
# ---------------------------------------------------------------------------
echo "=== LanguageTool server configuration ==="
echo "Port: ${PORT}"
echo "Java: -Xms${XMS} -Xmx${XMX} ${JAVA_OPTS}"
echo "Public: ${PUBLIC}"
echo "Allow origin: ${ALLOW_ORIGIN}"
echo "Config file: ${CONFIG_FILE} (effective config below)"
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
