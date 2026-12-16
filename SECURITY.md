# Política de seguretat

## Versions compatibles

Només l'última etiqueta d'imatge publicada rep correccions. Actualitza a l'etiqueta més recent abans de comunicar un problema.

## Comunicar una vulnerabilitat

Fes servir l'informe privat de vulnerabilitats de GitHub ("Report a vulnerability") en aquest repositori en lloc d'una incidència pública. Indica l'etiqueta de la imatge, la configuració emprada (sense secrets) i els passos per reproduir el problema.

## Notes de desplegament

El servidor HTTP de LanguageTool del projecte original **no té cap autenticació**. Els valors per defecte d'aquesta imatge prioritzen la facilitat d'ús per davant de la seguretat:

- `LT_PUBLIC=true` — escolta a totes les interfícies del contenidor.
- `LT_ALLOW_ORIGIN=*` — CORS permissiu.
- HTTP simple al port `9876`.

Això és acceptable per a ús local o en LAN amb `docker run`. Per a qualsevol desplegament accessible des de l'exterior, fes servir el `docker-compose.yml` inclòs: posa Caddy davant de LanguageTool, exposa només els ports 80/443, activa HTTPS automàticament i defineix `LT_ALLOW_ORIGIN=false`.

També es recomana per a qualsevol desplegament no local:

1. Fes servir el perfil de Compose i apunta `LT_DOMAIN` al teu registre DNS públic; mantén els ports 80/443 oberts perquè Let's Encrypt pugui emetre i renovar certificats.
2. Restringeix l'accés a la xarxa amb un tallafoc, una VPN o el teu servidor intermediari invers.
3. Si un portal web separat crida l'API, defineix `LT_ALLOW_ORIGIN` amb aquell origen exacte en lloc de `*`.
4. Limita `maxTextLength`, `maxTextHardLength` i `maxCheckTimeMillis` a valors adequats per als teus usuaris per reduir l'abús i l'esgotament de recursos.
5. Si publiques una imatge construïda, revisa `NOTICE.md` per a les obligacions de llicència de tercers (especialment LGPL-2.1+, CC BY-SA 3.0 per al model fastText i Apache-2.0 per a Caddy en el perfil de Compose).
