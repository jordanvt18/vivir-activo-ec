Evidencia de verificacion en vivo del sitio publicado — 2026-12-26
==================================================================

Sitio: https://jordanvt18.github.io/vivir-activo-ec/
Ramas: main = 1d7c092 | gh-pages = 6a10a92

Archivos:
  verificacion_alojamiento.txt  salida de tools/verificar_alojamiento.R (7/7 PASS, exit 0)
  verificacion_web.txt          salida de tools/verificar_web.js (15/15 PASS)
  sitio_escritorio.png          captura de pagina completa en escritorio (1418 x 7281)
  sitio_movil.png               captura de pagina completa en movil 390 (780 x 24698)
  explorador_iha.png            explorador con el indicador IHA por defecto (mapa Esri)
  origen_publicado.png          seccion "Origen" publicada (bloque nuevo de esta version)
  escritorio_viewport.png       portada en viewport 1440x1000
  movil_viewport.png            portada en viewport movil real 390x844
  prueba_extra.txt              comprobacion adicional: clic en podio/ranking y movil

Cambios verificados en esta publicacion:
  - Nueva seccion "04 — Origen": el proyecto nace de una pregunta de Strava;
    tarjeta "De donde viene la idea" y panel "Strava en este proyecto" con el
    estado real (datos de Strava Metro pendientes de licencia; conector
    implementado y probado; columnas strava_* aparte sin tocar el IHA v1.0;
    sesgo documentado), enlace a Strava Metro y a la guia de acceso.
  - Navegacion: item "Origen" entre "Para quien" y "Metodologia"; Metodologia
    pasa a "05 — Metodologia"; pie con enlace a Strava Metro y a #origen.
  - CSS: bloque /* Origen */ (rejilla 2 columnas que colapsa a 1 en <=1000px,
    panel navy con chip de estado); .nav a con nowrap (corrige el corte de
    "Para quien" en movil).
  - docs/strava_acceso.md: guia de acceso a Strava Metro (Metro Partnership y
    programa academico), que descargar de Metroview y como entra al pipeline.
  - R/lib_strava.R + R/05_strava_adapter.R: convertir_export_metro() convierte
    exportaciones crudas de Metroview (Edge Counts: CSV + shapefile/GeoJSON de
    edges) al esquema cantonal; sin export, el estado sigue siendo
    no_disponible_sin_licencia (strava_estado.json sin cambios, md5 identico).
  - Pruebas: suite R completa 15 tests / 66 expectativas PASS, 0 fallos
    (tests/test_strava_adapter.R incluye 4 pruebas nuevas del convertidor).
