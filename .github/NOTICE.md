# AVÍS — components de tercers

Aquest repositori conté fitxers Docker i de configuració amb llicència MIT (vegeu `LICENSE`). La imatge que se'n construeix inclou o descarrega components de tercers. Les llicències i les atribucions s'indiquen a continuació. Revisa-les abans de redistribuir una imatge construïda.

## LanguageTool 6.6

- Projecte original: https://github.com/languagetool-org/languagetool
- Distribució: https://languagetool.org/download/
- Llicència: **GNU Lesser General Public License v2.1 or later** (fitxer `COPYING.txt` al repositori original: https://github.com/languagetool-org/languagetool/blob/v6.6/COPYING.txt)
- Ús: es descarrega en temps de construcció des de `languagetool.org`; els fitxers JAR del servidor i les seves biblioteques es copien a la imatge d'execució. Alguns diccionaris i regles poden tenir llicències o avisos d'atribució addicionals; es mantenen intactes a la distribució.

Si publices una imatge construïda, assegura't que els destinataris poden obtenir el codi font corresponent de LanguageTool, per exemple indicant l'etiqueta exacta del projecte original emprada a la construcció (`LT_VERSION`).

## fastText 0.9.2

- Projecte original: https://github.com/facebookresearch/fastText
- Llicència: **MIT**
- Ús: l'executable `fasttext` es compila des del codi font en temps de construcció i es copia a `/opt/lt-fasttext/fasttext` quan `INCLUDE_FASTTEXT=true`.

## Model d'identificació d'idioma de fastText `lid.176.bin`

- Projecte original: https://fasttext.cc/docs/en/language-identification.html
- Descàrrega: https://dl.fbaipublicfiles.com/fasttext/supervised-models/lid.176.bin
- Llicència: **Creative Commons Attribution-ShareAlike 3.0 (CC BY-SA 3.0)**
- Dades: entrenat amb dades de Wikipedia, Tatoeba i SETimes, emprades sota CC BY-SA.
- Ús: es copia a `/opt/lt-fasttext/lid.176.bin` quan `INCLUDE_FASTTEXT=true`.

CC BY-SA és una llicència de compartir igual. Si redistribueixes una imatge que conté aquest model, compleix les condicions d'atribució i de compartir igual, o construeix amb `--build-arg INCLUDE_FASTTEXT=false` i aporta el teu propi model en temps d'execució.

## Caddy 2 (només en mode HTTPS)

- Projecte original: https://caddyserver.com/ — https://github.com/caddyserver/caddy
- Llicència: **Apache License 2.0**
- Ús: el perfil de `docker-compose.yml` fa servir `caddy:2.10-alpine` com a servidor intermediari invers amb certificats automàtics de Let's Encrypt. Caddy no forma part de la imatge `languagetool-server` en si.

## Eclipse Temurin 17 i Alpine Linux

- Imatges base: `eclipse-temurin:17-jdk-alpine` (construcció) i `eclipse-temurin:17-jre-alpine` (execució), https://adoptium.net/
- Java: GPL-2.0 amb Classpath Exception; els paquets d'Alpine (`bash`, `curl`, `libstdc++`, `libc6-compat`, `build-base`, `tar`, `unzip`) tenen les seves llicències originals respectives.

## Preguntes

Obre una incidència en aquest repositori si falta alguna atribució o és incorrecta.
