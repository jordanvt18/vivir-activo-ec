Evidencia de verificacion en vivo del sitio publicado — 2026-12-26
==================================================================

Sitio: https://jordanvt18.github.io/vivir-activo-ec/
Ramas: main = 15dcb88 | gh-pages = 5d57260

Archivos:
  verificacion_alojamiento.txt  salida de tools/verificar_alojamiento.R (7/7 PASS, exit 0)
  verificacion_web.txt          salida de tools/verificar_web.js (15/15 PASS)
  sitio_escritorio.png          captura escritorio de la app publicada
  sitio_movil.png               captura movil de la app publicada
  explorador_iha.png            explorador con el indicador IHA por defecto (mapa Esri)
  escritorio_viewport.png       portada en viewport 1440x1000
  movil_viewport.png            portada en viewport movil real 390x844
  prueba_extra.txt              comprobacion adicional: clic en podio/ranking y movil

Cambios verificados en esta publicacion:
  - Mapa base Esri World Light Gray Base + etiquetas Reference (sin API key).
    Se retiro CARTO light_all, que devolvia el mosaico "API KEY REQUIRED".
  - Rediseno editorial: portada con podio del IHA, cifras clave, seccion
    "Para quien" (deporte / vivir / inversion inmobiliaria), ranking (top 10
    IHA, movilidad activa, deporte y poblacion con su IHA) y pie renovado.
  - Workaround del segfault de cli (r-lib/cli#375) en R/00_setup.R:
    verificar_alojamiento.R termina con exit 0 (antes 139).
