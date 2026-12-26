# ---------------------------------------------------------------------------
# lib_strava.R  —  Logica reutilizable del adaptador de Strava Metro
#
# La usan 05_strava_adapter.R (calculo oficial) y tests/test_strava_adapter.R
# (pruebas), de modo que lo que se prueba es exactamente lo que se publica.
#
# REGLAS DE PRIVACIDAD (no negociables):
#   - Solo agregados por unidad geografica. Nunca registros individuales.
#   - Si un archivo trae cualquier campo que pueda identificar a una persona
#     (id de atleta, correo, coordenadas puntuales, id de dispositivo), se
#     RECHAZA completo y se registra el motivo.
# ---------------------------------------------------------------------------

COLUMNAS_REQUERIDAS <- c("dpa_canton", "actividad_total", "ciclistas", "peatones", "periodo", "marca")
MARCA_SINTETICA <- "SINTETICO_NO_SON_DATOS_REALES"
MARCA_METRO <- "STRAVA_METRO"

COLUMNAS_PROHIBIDAS <- c("athlete_id", "atleta_id", "usuario", "user_id", "email", "correo",
                         "lat", "lon", "latitude", "longitude", "gps", "device_id",
                         "nombre", "telefono", "cedula")

# Lee y valida todos los CSV de un directorio. Devuelve una lista con
#   $datos    data.frame combinado (o NULL si no hay nada valido)
#   $rechazos data.frame con archivo y motivo
leer_strava_dir <- function(dir) {
  rechazos <- data.frame(archivo = character(0), motivo = character(0), stringsAsFactors = FALSE)
  if (!dir.exists(dir)) return(list(datos = NULL, rechazos = rechazos, archivos = 0))
  archivos <- list.files(dir, pattern = "\\.csv$", full.names = TRUE)
  if (!length(archivos)) return(list(datos = NULL, rechazos = rechazos, archivos = 0))
  partes <- list()
  for (a in archivos) {
    d <- tryCatch(readr::read_csv(a, show_col_types = FALSE, progress = FALSE),
                  error = function(e) NULL)
    if (is.null(d) || !ncol(d)) {
      rechazos <- rbind(rechazos, data.frame(archivo = basename(a),
                                             motivo = "no se pudo leer como CSV", stringsAsFactors = FALSE))
      next
    }
    nombres <- tolower(names(d))
    viola <- intersect(nombres, COLUMNAS_PROHIBIDAS)
    if (length(viola)) {
      rechazos <- rbind(rechazos, data.frame(archivo = basename(a),
                        motivo = paste("posibles campos personales:", paste(viola, collapse = ", ")),
                        stringsAsFactors = FALSE))
      next
    }
    faltan <- setdiff(COLUMNAS_REQUERIDAS, nombres)
    if (length(faltan)) {
      rechazos <- rbind(rechazos, data.frame(archivo = basename(a),
                        motivo = paste("faltan columnas:", paste(faltan, collapse = ", ")),
                        stringsAsFactors = FALSE))
      next
    }
    names(d) <- nombres
    d$dpa_canton <- gsub("[^0-9]", "", as.character(d$dpa_canton))
    d <- d[nchar(d$dpa_canton) == 4, ]
    partes[[basename(a)]] <- d
  }
  datos <- if (length(partes)) dplyr::bind_rows(partes) else NULL
  list(datos = datos, rechazos = rechazos, archivos = length(archivos))
}

# Agrega por canton y calcula intensidad relativa y percentil.
agregar_strava <- function(strava, poblacion_df) {
  agg <- strava |>
    dplyr::group_by(dpa_canton) |>
    dplyr::summarise(strava_actividad_total = sum(actividad_total, na.rm = TRUE),
                     strava_ciclistas = sum(ciclistas, na.rm = TRUE),
                     strava_peatones = sum(peatones, na.rm = TRUE),
                     strava_periodos = paste(sort(unique(periodo)), collapse = "; "),
                     .groups = "drop")
  agg <- dplyr::left_join(agg, poblacion_df[, c("dpa_canton", "poblacion")], by = "dpa_canton")
  agg$strava_actividad_por_1000 <- with(agg, round(1000 * strava_actividad_total / poblacion, 2))
  x <- agg$strava_actividad_por_1000
  ok <- !is.na(x)
  agg$strava_percentil <- NA_real_
  if (sum(ok) >= 2) agg$strava_percentil[ok] <- round(rank(x[ok], ties.method = "average") / (sum(ok) + 1) * 100, 2)
  agg
}

# ===========================================================================
# CONVERSION DE EXPORTACIONES CRUDAS DE STRAVA METRO (Metroview -> Edge Counts)
# ===========================================================================
# Una exportacion "Edge Counts" de Metroview es un ZIP con:
#   - un CSV de conteos por edge (una fila por edge y periodo), y
#   - un shapefile / GeoJSON / GPKG con la geometria de los edges.
# La llave para unir ambos es edge_uid (edgeUID); osmId es solo referencia.
#
# Este bloque convierte esa exportacion al esquema cantonal que consume el
# adaptador (COLUMNAS_REQUERIDAS):
#   CSV -> conteos por edge -> geometria -> canton -> suma por canton.
#
# Privacidad: el CSV se rechaza completo antes de procesar si trae algun
# campo de COLUMNAS_PROHIBIDAS. El resultado solo tiene agregados por canton.
# ===========================================================================

# Nombres normalizados (minusculas, sin acentos ni signos) de las columnas que
# pueden aparecer en el CSV de conteos, en orden de preferencia.
COLS_METRO_EDGE <- c("edge_uid", "edgeuid", "edge_id", "edgeid", "edge")
COLS_METRO_TOTAL <- c("total_trip_count", "trip_count", "total_trips", "trips",
                      "total_count", "count", "total")
COLS_METRO_TIPO <- c("activity_type", "activitytype", "activity", "mode", "tipo")
COLS_METRO_PERIODO <- c("period", "periodo", "datetime", "date", "fecha", "hour", "timestamp")
COLS_METRO_RIDE <- c("ride_count", "rides", "bike_ride_count")
COLS_METRO_EBIKE <- c("ebike_ride_count", "ebike_count", "e_bike_ride_count", "ebike_rides")

# Normaliza un nombre de columna: minusculas, sin espacios ni signos.
normalizar_columna_metro <- function(x) {
  x <- tolower(trimws(as.character(x)))
  x <- gsub("[^a-z0-9]+", "_", x)
  x <- gsub("^_+|_+$", "", x)
  x
}

# Busca una columna: primero por nombre exacto normalizado (en orden de
# preferencia) y, si no aparece, por expresion regular sobre los nombres.
indice_columna_metro <- function(nombres_norm, candidatos, patron = NULL) {
  for (cand in candidatos) {
    i <- match(cand, nombres_norm)
    if (!is.na(i)) return(i)
  }
  if (!is.null(patron)) {
    i <- grep(patron, nombres_norm, perl = TRUE)
    if (length(i)) return(i[1L])
  }
  NA_integer_
}

# Detecta las columnas utiles de una exportacion Edge Counts. Devuelve una
# lista de indices (NA_integer_ cuando la columna no existe).
detectar_columnas_metro <- function(nombres) {
  n <- normalizar_columna_metro(nombres)
  list(
    edge = indice_columna_metro(n, COLS_METRO_EDGE, "^edge.*(uid|id)$|^edge$"),
    total = indice_columna_metro(n, COLS_METRO_TOTAL,
              "^(total_)?trip_?count$|^total_?count$|^count$|^trips?$|^total_?trips$"),
    tipo = indice_columna_metro(n, COLS_METRO_TIPO, "^activity(_?type)?$|^mode$|^tipo$"),
    periodo = indice_columna_metro(n, COLS_METRO_PERIODO,
              "(^|_)(period|periodo|date|fecha|datetime|timestamp|hour)($|_)"),
    ride = indice_columna_metro(n, COLS_METRO_RIDE, "^ride_?count$|^rides$|^bike_?rides?$"),
    ebike = indice_columna_metro(n, COLS_METRO_EBIKE, "e_?bike")
  )
}

# Columnas de un archivo que coinciden con la lista de campos personales.
columnas_personales_metro <- function(nombres) {
  intersect(normalizar_columna_metro(nombres), normalizar_columna_metro(COLUMNAS_PROHIBIDAS))
}

# Convierte a numero tolerando espacios y separadores de miles (1,234 / 1.234).
a_numero_metro <- function(x) {
  x <- trimws(as.character(x))
  x[x %in% c("", "NA", "na", "N/A", "null", "NULL")] <- NA_character_
  con_coma <- grepl("^[0-9]{1,3}(,[0-9]{3})+$", x)
  x[con_coma] <- gsub(",", "", x[con_coma], fixed = TRUE)
  con_punto <- grepl("^[0-9]{1,3}(\\.[0-9]{3})+$", x)
  x[con_punto] <- gsub(".", "", x[con_punto], fixed = TRUE)
  suppressWarnings(as.numeric(x))
}

# Codigo DPA de canton siempre con 4 digitos ("101" -> "0101").
normalizar_dpa_metro <- function(x) {
  x <- gsub("[^0-9]", "", as.character(x))
  n <- suppressWarnings(as.integer(x))
  out <- rep(NA_character_, length(n))
  ok <- !is.na(n)
  out[ok] <- sprintf("%04d", n[ok])
  out
}

min_chr_metro <- function(x) {
  x <- x[!is.na(x) & nzchar(x)]
  if (!length(x)) NA_character_ else min(x)
}
max_chr_metro <- function(x) {
  x <- x[!is.na(x) & nzchar(x)]
  if (!length(x)) NA_character_ else max(x)
}

# Etiqueta legible del periodo a partir del minimo y maximo de las fechas del
# export (p. ej. "2025-01-01-08" .. "2025-12-31-18" -> "2025-01 a 2025-12").
etiqueta_periodo_metro <- function(pmin, pmax) {
  vacio <- function(s) is.na(s) || !nzchar(s)
  if (vacio(pmin) && vacio(pmax)) return("no_especificado")
  if (vacio(pmax)) pmax <- pmin
  if (vacio(pmin)) pmin <- pmax
  extraer <- function(s) {
    m <- regmatches(s, regexpr("[0-9]{4}-[0-9]{2}", s))
    if (length(m) && nzchar(m)) return(m)
    a <- regmatches(s, regexpr("[0-9]{4}", s))
    if (length(a) && nzchar(a)) return(a)
    s
  }
  a <- extraer(pmin)
  b <- extraer(pmax)
  if (identical(a, b)) a else paste(a, "a", b)
}

# Cabecera de un CSV como vector de nombres (sin leer las filas).
cabecera_csv_metro <- function(ruta) {
  tryCatch(names(readr::read_csv(ruta, n_max = 0, show_col_types = FALSE, progress = FALSE)),
           error = function(e) stop(sprintf("No se pudo leer el CSV %s: %s", basename(ruta), conditionMessage(e))))
}

# Lee todo el CSV como texto; reintenta en latin1 si falla la decodificacion.
leer_csv_metro <- function(ruta) {
  leer <- function(encoding) {
    readr::read_csv(ruta,
                    col_types = readr::cols(.default = readr::col_character()),
                    show_col_types = FALSE, progress = FALSE,
                    locale = readr::locale(encoding = encoding))
  }
  tryCatch(leer("UTF-8"), error = function(e) {
    tryCatch(leer("latin1"), error = function(e2) {
      stop(sprintf("No se pudo leer el CSV %s: %s", basename(ruta), conditionMessage(e2)))
    })
  })
}

# Convierte una exportacion cruda de Metroview ("Edge Counts") al esquema
# cantonal del adaptador.
#
# Argumentos:
#   dir_export       carpeta con el CSV de conteos y el .shp/.geojson/.gpkg
#                    de edges (p. ej. data/external/strava_metro/export/)
#   cantones         objeto sf con la columna dpa_canton (cantons.geojson)
#   periodo_etiqueta texto opcional que sustituye la etiqueta calculada
#                    (p. ej. "2025")
#
# Devuelve un data.frame con exactamente las columnas COLUMNAS_REQUERIDAS:
#   dpa_canton, actividad_total, ciclistas, peatones, periodo, marca
# Solo hay agregados por canton: nunca se devuelven campos personales.
convertir_export_metro <- function(dir_export, cantones, periodo_etiqueta = NULL) {
  if (!dir.exists(dir_export)) {
    stop(sprintf("No existe el directorio de exportacion de Strava Metro: %s", dir_export))
  }
  if (missing(cantones) || is.null(cantones) || !inherits(cantones, "sf") ||
      !"dpa_canton" %in% names(cantones)) {
    stop("convertir_export_metro necesita 'cantones' como objeto sf con la columna dpa_canton (p. ej. data/processed/cantons.geojson).")
  }

  # --- 1. Archivos del export ---------------------------------------------
  csvs <- list.files(dir_export, pattern = "\\.csv$", ignore.case = TRUE, full.names = TRUE)
  if (!length(csvs)) {
    stop(sprintf(paste("No se encontro ningun CSV de conteos en %s.",
                       "Descomprime ahi el ZIP de Metroview (Edge Counts): debe quedar un CSV junto al shapefile/GeoJSON de edges."),
                 dir_export))
  }

  # Privacidad y columnas obligatorias: se revisan las cabeceras antes de leer
  # los datos completos, para rechazar cuanto antes un archivo no valido.
  for (ruta in csvs) {
    nombres <- cabecera_csv_metro(ruta)
    viola <- columnas_personales_metro(nombres)
    if (length(viola)) {
      stop(sprintf("Export rechazado (%s): contiene posibles campos personales (%s). Solo se admiten agregados por edge.",
                   basename(ruta), paste(viola, collapse = ", ")))
    }
    map <- detectar_columnas_metro(nombres)
    if (is.na(map$edge)) {
      stop(sprintf("No se encontro la columna identificadora de edge (edge_uid, edgeuid, edge_id o edge) en %s.",
                   basename(ruta)))
    }
    if (is.na(map$total)) {
      stop(sprintf("No se encontro la columna de conteo total (total_trip_count, trip_count, trips, count...) en %s.",
                   basename(ruta)))
    }
  }

  geo <- list.files(dir_export, pattern = "\\.(shp|geojson|gpkg)$", ignore.case = TRUE, full.names = TRUE)
  if (!length(geo)) {
    stop(sprintf(paste("Falta el archivo geografico de edges (.shp, .geojson o .gpkg) en %s.",
                       "El ZIP de Metroview (Edge Counts) lo incluye junto al CSV; descomprimelo en la misma carpeta."),
                 dir_export))
  }

  # --- 2. Geometria de los edges -------------------------------------------
  partes_geo <- lapply(geo, function(g) {
    x <- tryCatch(sf::st_read(g, quiet = TRUE), error = function(e) {
      stop(sprintf("No se pudo leer el archivo geografico %s: %s", basename(g), conditionMessage(e)))
    })
    viola <- columnas_personales_metro(names(x))
    if (length(viola)) {
      stop(sprintf("Archivo geografico rechazado (%s): contiene posibles campos personales (%s).",
                   basename(g), paste(viola, collapse = ", ")))
    }
    idx <- detectar_columnas_metro(names(x))$edge
    if (is.na(idx)) {
      stop(sprintf("El archivo geografico %s no tiene columna identificadora de edge (edge_uid, edgeuid, edge_id o edge).",
                   basename(g)))
    }
    sf::st_sf(edge_uid_export = trimws(as.character(x[[idx]])),
              geometry = sf::st_geometry(x))
  })
  edges <- if (length(partes_geo) == 1L) partes_geo[[1L]] else do.call(rbind, partes_geo)
  if (is.na(sf::st_crs(edges))) {
    stop("El archivo geografico de edges no declara sistema de coordenadas (CRS); no se pueden asignar cantones.")
  }
  edges <- edges[!is.na(edges$edge_uid_export) & nzchar(edges$edge_uid_export), ]
  edges <- sf::st_make_valid(edges)
  edges <- edges[!sf::st_is_empty(edges), ]
  edges <- edges[!duplicated(edges$edge_uid_export), ]
  if (!nrow(edges)) stop("El archivo geografico de edges no tiene edge_uid validos ni geometrias.")

  # Se trabaja en un CRS metrico si el export viene en lon/lat: asi
  # st_point_on_surface no avisa y la interseccion es estable.
  crs_trabajo <- if (isTRUE(sf::st_is_longlat(edges))) 3857 else sf::st_crs(edges)
  edges <- sf::st_transform(edges, crs_trabajo)

  cantones_sf <- cantones
  cantones_sf$dpa_canton <- normalizar_dpa_metro(cantones_sf$dpa_canton)
  geom_col <- attr(cantones_sf, "sf_column")
  cantones_sf <- cantones_sf[!is.na(cantones_sf$dpa_canton), c("dpa_canton", geom_col), drop = FALSE]
  cantones_sf <- sf::st_make_valid(cantones_sf)
  cantones_sf <- cantones_sf[!sf::st_is_empty(cantones_sf), ]
  if (!nrow(cantones_sf)) stop("El objeto 'cantones' no tiene geometrias ni codigos dpa_canton validos.")
  cantones_sf <- sf::st_transform(cantones_sf, crs_trabajo)

  # --- 3. Leer y clasificar los CSV ---------------------------------------
  partes <- list()
  descartadas_tipo <- 0L
  for (ruta in csvs) {
    crudo <- leer_csv_metro(ruta)
    if (is.null(crudo) || !nrow(crudo)) {
      message(sprintf("[strava] CSV sin filas: %s (se omite)", basename(ruta)))
      next
    }
    nombres <- names(crudo)
    viola <- columnas_personales_metro(nombres)
    if (length(viola)) {
      stop(sprintf("Export rechazado (%s): contiene posibles campos personales (%s). Solo se admiten agregados por edge.",
                   basename(ruta), paste(viola, collapse = ", ")))
    }
    map <- detectar_columnas_metro(nombres)
    total <- a_numero_metro(crudo[[map$total]])
    if (all(is.na(total))) {
      stop(sprintf("La columna de conteo '%s' de %s no contiene valores numericos.", nombres[map$total], basename(ruta)))
    }
    uid <- trimws(as.character(crudo[[map$edge]]))
    periodo_val <- if (!is.na(map$periodo)) trimws(as.character(crudo[[map$periodo]])) else rep(NA_character_, nrow(crudo))
    ok <- !is.na(uid) & nzchar(uid) & !is.na(total) & total >= 0
    if (!any(ok)) {
      message(sprintf("[strava] %s no tiene filas con edge_uid y conteo validos (se omite)", basename(ruta)))
      next
    }
    uid <- uid[ok]; total <- total[ok]; periodo_val <- periodo_val[ok]

    cicl <- rep(0, length(total)); peat <- rep(0, length(total))
    if (!is.na(map$tipo)) {
      # Con activity_type cada fila ya es de un solo modo: ride/bike/cycl -> ciclistas;
      # ped/walk/run/hike -> peatones (running viene dentro de pedestrian).
      tipo <- tolower(trimws(as.character(crudo[[map$tipo]])))[ok]
      es_bici <- grepl("ride|bike|cycl|bici|bicycle", tipo)
      es_peat <- grepl("ped|walk|run|hike|peat|foot|jog|sender", tipo)
      cicl[es_bici & !es_peat] <- total[es_bici & !es_peat]
      peat[es_peat & !es_bici] <- total[es_peat & !es_bici]
      sin_clase <- !(es_bici | es_peat)
      if (any(sin_clase)) {
        if (!is.na(map$ride)) {
          # Tipo vacio o desconocido: se intenta el desglose ride_count + ebike.
          ride <- a_numero_metro(crudo[[map$ride]])[ok]; ride[is.na(ride)] <- 0
          ebike <- if (!is.na(map$ebike)) {
            e <- a_numero_metro(crudo[[map$ebike]])[ok]; e[is.na(e)] <- 0; e
          } else rep(0, length(ride))
          bici_fb <- pmin(total, pmax(0, ride + ebike))
          cicl[sin_clase] <- bici_fb[sin_clase]
          peat[sin_clase] <- total[sin_clase] - cicl[sin_clase]
        } else {
          descartadas_tipo <- descartadas_tipo + sum(sin_clase)
          uid <- uid[!sin_clase]; total <- total[!sin_clase]
          cicl <- cicl[!sin_clase]; peat <- peat[!sin_clase]; periodo_val <- periodo_val[!sin_clase]
          if (!length(uid)) next
        }
      }
    } else {
      # Sin activity_type: ciclistas = ride_count + ebike_ride_count;
      # peatones = total - ciclistas.
      if (is.na(map$ride)) {
        stop(sprintf("El CSV %s no trae activity_type ni ride_count: no se puede separar ciclistas de peatones.", basename(ruta)))
      }
      ride <- a_numero_metro(crudo[[map$ride]])[ok]; ride[is.na(ride)] <- 0
      ebike <- if (!is.na(map$ebike)) {
        e <- a_numero_metro(crudo[[map$ebike]])[ok]; e[is.na(e)] <- 0; e
      } else rep(0, length(ride))
      cicl <- pmax(0, ride + ebike)
      if (any(cicl > total + 1e-9)) {
        stop(sprintf("En %s los conteos de bicicleta (ride_count + ebike_ride_count) superan el total en %d fila(s).",
                     basename(ruta), sum(cicl > total + 1e-9)))
      }
      peat <- total - cicl
    }
    partes[[basename(ruta)]] <- data.frame(
      edge_uid = uid,
      actividad_total = total,
      ciclistas = cicl,
      peatones = peat,
      periodo = periodo_val,
      stringsAsFactors = FALSE)
  }
  if (descartadas_tipo > 0) {
    message(sprintf("[strava] %d fila(s) sin activity_type reconocible y sin ride_count: se descartan", descartadas_tipo))
  }
  filas <- if (length(partes)) dplyr::bind_rows(partes) else NULL
  if (is.null(filas) || !nrow(filas)) stop("Los CSV del export no contienen filas validas con edge_uid y conteos.")

  # --- 4. Agregar por edge y unir con la geometria -------------------------
  por_edge <- filas |>
    dplyr::group_by(edge_uid) |>
    dplyr::summarise(actividad_total = sum(actividad_total),
                     ciclistas = sum(ciclistas),
                     peatones = sum(peatones),
                     .groups = "drop")

  faltan_geo <- sum(!por_edge$edge_uid %in% edges$edge_uid_export)
  if (faltan_geo > 0) message(sprintf("[strava] %d edge_uid del CSV sin geometria en el export: se omiten", faltan_geo))

  edges <- edges[edges$edge_uid_export %in% por_edge$edge_uid, ]
  if (!nrow(edges)) stop("Ningun edge_uid del CSV coincide con la geometria de edges del export.")

  pts <- sf::st_point_on_surface(sf::st_geometry(edges))
  toca <- sf::st_intersects(pts, cantones_sf)
  edges$dpa_canton <- vapply(toca, function(i) {
    if (length(i)) cantones_sf$dpa_canton[i[1L]] else NA_character_
  }, character(1))
  fuera <- sum(is.na(edges$dpa_canton))
  if (fuera > 0) message(sprintf("[strava] %d edge(s) no caen en ningun canton de referencia: se descartan", fuera))
  edges <- edges[!is.na(edges$dpa_canton), ]
  if (!nrow(edges)) stop("Ningun edge cae dentro de los cantones de referencia; revisa que el CRS del shapefile sea el correcto.")

  unido <- dplyr::inner_join(
    sf::st_drop_geometry(edges)[, c("edge_uid_export", "dpa_canton")],
    por_edge,
    by = c("edge_uid_export" = "edge_uid"))

  agg <- unido |>
    dplyr::group_by(dpa_canton) |>
    dplyr::summarise(actividad_total = sum(actividad_total),
                     ciclistas = sum(ciclistas),
                     peatones = sum(peatones),
                     .groups = "drop") |>
    dplyr::arrange(dpa_canton)

  # Una exportacion cubre un unico rango de fechas: la etiqueta de periodo es
  # la misma para todos los cantones (minimo y maximo de todo el export).
  etiqueta <- if (!is.null(periodo_etiqueta) && length(periodo_etiqueta) == 1L &&
                  !is.na(periodo_etiqueta) && nzchar(trimws(as.character(periodo_etiqueta)))) {
    trimws(as.character(periodo_etiqueta))
  } else NULL
  periodo_export <- if (!is.null(etiqueta)) etiqueta else
    etiqueta_periodo_metro(min_chr_metro(filas$periodo), max_chr_metro(filas$periodo))
  agg$periodo <- periodo_export

  res <- data.frame(
    dpa_canton = agg$dpa_canton,
    actividad_total = as.numeric(agg$actividad_total),
    ciclistas = as.numeric(agg$ciclistas),
    peatones = as.numeric(agg$peatones),
    periodo = agg$periodo,
    marca = MARCA_METRO,
    stringsAsFactors = FALSE)
  res <- res[, COLUMNAS_REQUERIDAS, drop = FALSE]

  # --- 5. Validaciones finales ---------------------------------------------
  if (any(nchar(res$dpa_canton) != 4)) stop("Hay codigos de canton (dpa_canton) que no tienen 4 digitos.")
  if (any(res$actividad_total != res$ciclistas + res$peatones)) {
    stop("Inconsistencia interna: actividad_total != ciclistas + peatones.")
  }
  if (any(res$actividad_total < 0)) stop("Hay conteos negativos en la exportacion.")
  res
}
