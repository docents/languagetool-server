# NOTICE — third-party components

This repository contains Docker/configuration files licensed under MIT (see `LICENSE`).
The image built from it bundles or downloads third-party components. Their licenses
and attribution are listed below. Review them before redistributing a built image.

## LanguageTool 6.6

- Upstream: https://github.com/languagetool-org/languagetool
- Distribution: https://languagetool.org/download/
- License: **GNU Lesser General Public License v2.1 or later** (file `COPYING.txt`
  in the upstream repository: https://github.com/languagetool-org/languagetool/blob/v6.6/COPYING.txt)
- Use: downloaded at build time from `languagetool.org`; the server JAR and its
  libraries are copied into the runtime image. Some dictionaries and rules may
  carry additional licenses/attribution notices; they are kept intact in the
  distribution.

If you publish a built image, make sure recipients can obtain the corresponding
LanguageTool source code, for example by pointing to the exact upstream tag used
in the build (`LT_VERSION`).

## fastText 0.9.2

- Upstream: https://github.com/facebookresearch/fastText
- License: **MIT**
- Use: the `fasttext` CLI is compiled from source during the build and copied to
  `/opt/lt-fasttext/fasttext` when `INCLUDE_FASTTEXT=true`.

## fastText language-identification model `lid.176.bin`

- Upstream: https://fasttext.cc/docs/en/language-identification.html
- Download: https://dl.fbaipublicfiles.com/fasttext/supervised-models/lid.176.bin
- License: **Creative Commons Attribution-ShareAlike 3.0 (CC BY-SA 3.0)**
- Data: trained on Wikipedia, Tatoeba and SETimes data, used under CC BY-SA.
- Use: copied to `/opt/lt-fasttext/lid.176.bin` when `INCLUDE_FASTTEXT=true`.

CC BY-SA is a share-alike license. If you redistribute an image that contains
this model, comply with its attribution and share-alike terms, or build with
`--build-arg INCLUDE_FASTTEXT=false` and supply your own model at runtime.

## Caddy 2 (HTTPS mode only)

- Upstream: https://caddyserver.com/ — https://github.com/caddyserver/caddy
- License: **Apache License 2.0**
- Use: the `docker-compose.yml` profile runs `caddy:2.10-alpine` as a reverse
  proxy with automatic Let's Encrypt certificates. Caddy is not part of the
  `languagetool-server` image itself.

## Eclipse Temurin 17 and Alpine Linux

- Base images: `eclipse-temurin:17-jdk-alpine` (build) and
  `eclipse-temurin:17-jre-alpine` (runtime), https://adoptium.net/
- Java: GPL-2.0 with Classpath Exception; Alpine packages (`bash`, `curl`,
  `libstdc++`, `libc6-compat`, `build-base`, `tar`, `unzip`) carry their
  respective upstream licenses.

## Questions

Open an issue in this repository if an attribution is missing or incorrect.
