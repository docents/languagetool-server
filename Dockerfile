# Imatge Docker del servidor de LanguageTool
# Imatge lleugera i configurable per desplegar el servidor HTTP de LanguageTool.

ARG JAVA_BUILD_IMAGE=eclipse-temurin:17-jdk-alpine
ARG JAVA_RUNTIME_IMAGE=eclipse-temurin:17-jre-alpine
ARG LT_VERSION=6.6
ARG LT_DOWNLOAD_URL=https://languagetool.org/download/LanguageTool-${LT_VERSION}.zip
# Sumes de verificació SHA-256 opcionals. Buites per defecte perquè canviar
# LT_VERSION o les URL no requereixi editar el Dockerfile. Defineix-les per a
# construccions reproduïbles i a prova de manipulacions (vegeu README).
ARG LT_SHA256=""
ARG INCLUDE_FASTTEXT=true
ARG FASTTEXT_VERSION=0.9.2
ARG FASTTEXT_MODEL_URL=https://dl.fbaipublicfiles.com/fasttext/supervised-models/lid.176.bin
ARG FASTTEXT_SOURCE_SHA256=""
ARG FASTTEXT_MODEL_SHA256=""

# ---------- etapa de construcció: descarregar LanguageTool i compilar el filtre d'idiomes ----------
FROM ${JAVA_BUILD_IMAGE} AS build

ARG LT_DOWNLOAD_URL
ARG LT_SHA256

RUN apk add --no-cache curl unzip

WORKDIR /opt
RUN set -eux; \
    curl -fsSL "${LT_DOWNLOAD_URL}" -o /tmp/LanguageTool.zip; \
    if [ -n "${LT_SHA256}" ]; then echo "${LT_SHA256}  /tmp/LanguageTool.zip" | sha256sum -c -; fi; \
    unzip -q /tmp/LanguageTool.zip -d /tmp/lt; \
    LT_DIR="$(find /tmp/lt -maxdepth 1 -type d -name 'LanguageTool-*' | head -n 1)"; \
    mv "${LT_DIR}" /opt/languagetool; \
    rm -rf /tmp/LanguageTool.zip /tmp/lt; \
    rm -f /opt/languagetool/languagetool.jar /opt/languagetool/CHANGES.md /opt/languagetool/CHANGES.txt /opt/languagetool/README.md

COPY LanguageFilter.java /tmp/LanguageFilter.java
RUN mkdir -p /out && javac -encoding UTF-8 -cp '/opt/languagetool:/opt/languagetool/libs/*' -d /out /tmp/LanguageFilter.java

# ---------- etapa de construcció: model i executable opcionals de fastText ----------
# Defineix INCLUDE_FASTTEXT=false per mantenir la imatge més petita. FastText
# continua desactivat en temps d'execució llevat que LT_FASTTEXT=true (o rutes
# explícites LT_OPT_*).
FROM ${JAVA_BUILD_IMAGE} AS fasttext-build

ARG INCLUDE_FASTTEXT
ARG FASTTEXT_VERSION
ARG FASTTEXT_MODEL_URL
ARG FASTTEXT_SOURCE_SHA256
ARG FASTTEXT_MODEL_SHA256

RUN mkdir -p /opt/lt-fasttext
RUN set -eux; \
    if [ "${INCLUDE_FASTTEXT}" = "true" ]; then \
      apk add --no-cache build-base curl tar; \
      cd /tmp; \
      curl -fsSL "https://github.com/facebookresearch/fastText/archive/refs/tags/v${FASTTEXT_VERSION}.tar.gz" -o fasttext.tar.gz; \
      if [ -n "${FASTTEXT_SOURCE_SHA256}" ]; then echo "${FASTTEXT_SOURCE_SHA256}  fasttext.tar.gz" | sha256sum -c -; fi; \
      tar xzf fasttext.tar.gz; \
      cd "fastText-${FASTTEXT_VERSION}"; \
      sed -i '/#include <vector>/a #include <cstdint>' src/args.h; \
      make -j2; \
      cp fasttext /opt/lt-fasttext/fasttext; \
      chmod +x /opt/lt-fasttext/fasttext; \
      curl -fsSL "${FASTTEXT_MODEL_URL}" -o /opt/lt-fasttext/lid.176.bin; \
      if [ -n "${FASTTEXT_MODEL_SHA256}" ]; then echo "${FASTTEXT_MODEL_SHA256}  /opt/lt-fasttext/lid.176.bin" | sha256sum -c -; fi; \
      rm -rf /tmp/fasttext.tar.gz "/tmp/fastText-${FASTTEXT_VERSION}"; \
    fi

# ---------- etapa d'execució ----------
FROM ${JAVA_RUNTIME_IMAGE}

ARG LT_VERSION

LABEL org.opencontainers.image.title="LanguageTool Server" \
      org.opencontainers.image.description="Servidor HTTP de LanguageTool lleuger i configurable amb fastText opcional" \
      org.opencontainers.image.version="${LT_VERSION}" \
      org.opencontainers.image.licenses="LGPL-2.1-or-later AND MIT AND CC-BY-SA-3.0"

ENV LT_PORT=9876 \
    JAVA_XMS=256m \
    JAVA_XMX=1g \
    JAVA_OPTS="" \
    LT_ALLOW_ORIGIN="*" \
    LT_PUBLIC=true \
    LT_CONFIG_FILE=/languagetool/server.properties \
    LT_EXTRA_ARGS="" \
    LT_LANGUAGES="es,ca,en,fr,de" \
    LT_FASTTEXT=false \
    LANG=C.UTF-8

# Dependències només en temps d'execució: bash per al punt d'entrada, curl per a
# la comprovació d'estat, i libstdc++ i libc6-compat per a la biblioteca nativa
# Hunspell de LanguageTool (correcció ortogràfica de l'alemany).
RUN apk add --no-cache bash curl libstdc++ libc6-compat

# Distribució original immutable, ajudant petit del filtre d'idiomes i recursos de fastText
COPY --from=build /opt/languagetool /opt/languagetool
COPY --from=build /out /opt/lt-filter
COPY --from=fasttext-build /opt/lt-fasttext /opt/lt-fasttext

# Configuració i punt d'entrada; /runtime es reconstrueix a cada arrencada a
# partir de la distribució immutable
COPY --chown=languagetool:languagetool server.properties /languagetool/server.properties
COPY --chown=languagetool:languagetool entrypoint.sh /languagetool/entrypoint.sh

RUN set -eux; \
    addgroup -S languagetool && adduser -S languagetool -G languagetool; \
    mkdir -p /languagetool/logs /runtime /ngrams /fasttext /opt/lt-resources; \
    chown -R languagetool:languagetool /languagetool /runtime /ngrams /fasttext /opt/lt-resources; \
    chmod +x /languagetool/entrypoint.sh

USER languagetool

EXPOSE 9876

# /v2/languages és independent de l'idioma, així que la comprovació d'estat
# continua funcionant quan canvia la llista d'idiomes configurada.
HEALTHCHECK --interval=30s --timeout=10s --start-period=30s --retries=3 \
  CMD curl -fsS "http://127.0.0.1:${LT_PORT}/v2/languages" > /dev/null || exit 1

ENTRYPOINT ["/languagetool/entrypoint.sh"]
