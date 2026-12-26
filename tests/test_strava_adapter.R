# ---------------------------------------------------------------------------
# test_strava_adapter.R  —  Pruebas del adaptador de Strava Metro
#
#   1. el fixture SINTETICO se lee y agrega correctamente,
#   2. esta marcado como sintetico en el propio archivo,
#   3. un archivo con posibles campos personales se RECHAZA,
#   4. sin datos licenciados el estado publicado es explicito,
#   5. una exportacion cruda de Metroview (Edge Counts: CSV + geometria de
#      edges) se convierte al esquema cantonal y suma bien por canton,
#   6. la conversion tambien funciona sin activity_type (ride_count/ebike),
#   7. la conversion rechaza campos personales y da errores claros cuando
#      faltan el edge uid, la geometria o las filas.
#
# Ejecutar:  Rscript -e "testthat::test_dir('tests')"
# ---------------------------------------------------------------------------

library(testthat)

raiz <- raiz_vaec()
Sys.setenv(VAEC_ROOT = raiz)
source(file.path(raiz, "R", "lib_strava.R"))

fixture <- file.path(raiz, "tests", "fixtures", "strava_metro_sintetico.csv")

test_that("el fixture sintetico se lee y cumple el esquema", {
  expect_true(file.exists(fixture))
  d <- readr::read_csv(fixture, show_col_types = FALSE)
  expect_true(all(COLUMNAS_REQUERIDAS %in% names(d)))
  expect_gt(nrow(d), 200)
  expect_true(all(nchar(d$dpa_canton) == 4))
  expect_true(all(d$actividad_total >= 0))
  expect_equal(d$ciclistas + d$peatones, d$actividad_total)
})

test_that("el fixture esta marcado como sintetico en el propio archivo", {
  d <- readr::read_csv(fixture, show_col_types = FALSE)
  expect_true("marca" %in% names(d))
  expect_true(all(d$marca == MARCA_SINTETICA))
  leeme <- file.path(dirname(fixture), "LEEME.txt")
  expect_true(file.exists(leeme))
  expect_true(any(grepl("NO SON DATOS REALES", readLines(leeme, warn = FALSE))))
})

test_that("el lector acepta un directorio valido y agrega por canton", {
  dir_ok <- file.path(tempdir(), "strava_ok")
  unlink(dir_ok, recursive = TRUE)
  dir.create(dir_ok, recursive = TRUE, showWarnings = FALSE)
  file.copy(fixture, file.path(dir_ok, "periodo.csv"), overwrite = TRUE)
  r <- leer_strava_dir(dir_ok)
  expect_equal(nrow(r$rechazos), 0)
  expect_true(!is.null(r$datos))
  expect_gt(nrow(r$datos), 200)

  pob <- readr::read_csv(file.path(raiz, "data", "processed", "iha_cantones.csv"),
                         show_col_types = FALSE, progress = FALSE)[, c("dpa_canton", "poblacion")]
  agg <- agregar_strava(r$datos, pob)
  expect_true(all(c("strava_actividad_total", "strava_actividad_por_1000", "strava_percentil") %in% names(agg)))
  expect_gt(nrow(agg), 150)
  expect_true(all(agg$strava_percentil <= 100, na.rm = TRUE))
})

test_that("se RECHAZA un archivo con posibles campos personales", {
  dir_malo <- file.path(tempdir(), "strava_malo")
  unlink(dir_malo, recursive = TRUE)
  dir.create(dir_malo, recursive = TRUE, showWarnings = FALSE)
  writeLines(c("dpa_canton,actividad_total,ciclistas,peatones,periodo,athlete_id",
               "0101,100,50,50,2025-Q4,atleta-12345"),
             file.path(dir_malo, "malo.csv"))
  r <- leer_strava_dir(dir_malo)
  expect_null(r$datos)
  expect_equal(nrow(r$rechazos), 1)
  expect_true(grepl("athlete_id", r$rechazos$motivo[1], fixed = TRUE))
})

test_that("se RECHAZA un archivo al que le faltan columnas del esquema", {
  dir_inc <- file.path(tempdir(), "strava_incompleto")
  unlink(dir_inc, recursive = TRUE)
  dir.create(dir_inc, recursive = TRUE, showWarnings = FALSE)
  writeLines(c("dpa_canton,actividad_total", "0101,100"), file.path(dir_inc, "corto.csv"))
  r <- leer_strava_dir(dir_inc)
  expect_null(r$datos)
  expect_equal(nrow(r$rechazos), 1)
  expect_true(grepl("faltan columnas", r$rechazos$motivo[1]))
})

test_that("el estado publicado es explicito y coherente", {
  ruta <- file.path(raiz, "data", "processed", "strava_estado.json")
  skip_if_not(file.exists(ruta))
  estado <- jsonlite::fromJSON(ruta, simplifyVector = FALSE)
  expect_true(estado$estado %in% c("no_disponible_sin_licencia", "integrado"))
  expect_true(nzchar(estado$motivo))
  if (estado$estado == "no_disponible_sin_licencia") expect_false(isTRUE(estado$datos_integrados))
})

# ---------------------------------------------------------------------------
# Conversion de exportaciones crudas de Metroview (Edge Counts)
# ---------------------------------------------------------------------------

# Crea una carpeta de export sintetica: dos cantones cuadrados (0001 y 0002)
# y tres edges horizontales (e1 y e2 en 0001; e3 en 0002).
crear_export_metro_prueba <- function(dir, csv = NULL, con_geo = TRUE) {
  unlink(dir, recursive = TRUE)
  dir.create(dir, recursive = TRUE, showWarnings = FALSE)
  if (con_geo) {
    linea <- function(x0, x1, y) sf::st_linestring(rbind(c(x0, y), c(x1, y)))
    edges <- sf::st_sf(
      edge_uid = c("e1", "e2", "e3"),
      geometry = sf::st_sfc(linea(0.1, 0.4, 0.5), linea(0.6, 0.9, 0.5),
                            linea(1.2, 1.8, 0.5), crs = 4326))
    sf::st_write(edges, file.path(dir, "edges.geojson"), driver = "GeoJSON", quiet = TRUE)
  }
  if (!is.null(csv)) writeLines(csv, file.path(dir, "conteos.csv"), useBytes = TRUE)
  dir
}

cantones_metro_prueba <- function() {
  cuad <- function(x0, x1) {
    sf::st_polygon(list(rbind(c(x0, 0), c(x1, 0), c(x1, 1), c(x0, 1), c(x0, 0))))
  }
  sf::st_sf(dpa_canton = c("0001", "0002"),
            geometry = sf::st_sfc(cuad(0, 1), cuad(1, 2), crs = 4326))
}

test_that("convertir_export_metro agrega Edge Counts por canton y calcula el periodo", {
  csv <- c("edge_uid,activity_type,period,total_trip_count",
           "e1,ride,2025-01-01-08,10",
           "e1,pedestrian,2025-02-01-08,4",
           "e2,pedestrian,2025-01-15-08,6",
           "e3,ride,2025-02-10-08,20")
  dir_exp <- crear_export_metro_prueba(file.path(tempdir(), "export_metro_ok"), csv)
  res <- convertir_export_metro(dir_exp, cantones_metro_prueba())

  expect_equal(names(res), COLUMNAS_REQUERIDAS)
  expect_equal(nrow(res), 2)
  expect_true(all(res$marca == MARCA_METRO))
  expect_equal(res$dpa_canton, c("0001", "0002"))
  expect_equal(unique(res$periodo), "2025-01 a 2025-02")
  expect_equal(res$actividad_total, res$ciclistas + res$peatones)
  expect_false(any(c("athlete_id", "lat", "lon", "email") %in% names(res)))

  c1 <- res[res$dpa_canton == "0001", ]
  c2 <- res[res$dpa_canton == "0002", ]
  expect_equal(c1$actividad_total, 20)
  expect_equal(c1$ciclistas, 10)
  expect_equal(c1$peatones, 10)
  expect_equal(c2$actividad_total, 20)
  expect_equal(c2$ciclistas, 20)
  expect_equal(c2$peatones, 0)

  # periodo_etiqueta sustituye la etiqueta calculada
  res2 <- convertir_export_metro(dir_exp, cantones_metro_prueba(), periodo_etiqueta = "2025")
  expect_true(all(res2$periodo == "2025"))

  # El resultado se puede dejar tal cual en la carpeta que lee leer_strava_dir()
  dir_listo <- file.path(tempdir(), "strava_listo")
  unlink(dir_listo, recursive = TRUE)
  dir.create(dir_listo, recursive = TRUE, showWarnings = FALSE)
  readr::write_csv(res, file.path(dir_listo, "strava_metro_cantones.csv"))
  r <- leer_strava_dir(dir_listo)
  expect_equal(nrow(r$rechazos), 0)
  expect_equal(nrow(r$datos), 2)
})

test_that("convertir_export_metro sin activity_type usa ride_count y ebike_ride_count", {
  csv <- c("edge_uid,period,total_trip_count,ride_count,ebike_ride_count",
           "e1,2025-01-01,20,6,4",
           "e3,2025-01-01,30,10,5")
  dir_exp <- crear_export_metro_prueba(file.path(tempdir(), "export_metro_sintipo"), csv)
  res <- convertir_export_metro(dir_exp, cantones_metro_prueba())
  c1 <- res[res$dpa_canton == "0001", ]
  c2 <- res[res$dpa_canton == "0002", ]
  expect_equal(c1$ciclistas, 10)
  expect_equal(c1$peatones, 10)
  expect_equal(c2$ciclistas, 15)
  expect_equal(c2$peatones, 15)
  expect_equal(res$actividad_total, res$ciclistas + res$peatones)
})

test_that("convertir_export_metro RECHAZA un CSV con posibles campos personales", {
  csv <- c("edge_uid,activity_type,period,total_trip_count,athlete_id",
           "e1,ride,2025-01-01-08,10,atleta-123")
  dir_exp <- crear_export_metro_prueba(file.path(tempdir(), "export_metro_personal"), csv)
  expect_error(convertir_export_metro(dir_exp, cantones_metro_prueba()), "athlete_id")
})

test_that("convertir_export_metro da errores claros si faltan columnas, geometria o filas", {
  csv_sin_uid <- c("foo,activity_type,period,total_trip_count", "x1,ride,2025-01,10")
  dir_sin_uid <- crear_export_metro_prueba(file.path(tempdir(), "export_metro_sin_uid"), csv_sin_uid)
  expect_error(convertir_export_metro(dir_sin_uid, cantones_metro_prueba()), "identificadora de edge")

  csv_ok <- c("edge_uid,activity_type,period,total_trip_count", "e1,ride,2025-01-01-08,10")
  dir_sin_geo <- crear_export_metro_prueba(file.path(tempdir(), "export_metro_sin_geo"), csv_ok, con_geo = FALSE)
  expect_error(convertir_export_metro(dir_sin_geo, cantones_metro_prueba()), "archivo geografico de edges")

  # CSV con solo cabecera (sin filas)
  dir_vacio <- crear_export_metro_prueba(file.path(tempdir(), "export_metro_vacio"),
                                         "edge_uid,activity_type,period,total_trip_count")
  expect_error(convertir_export_metro(dir_vacio, cantones_metro_prueba()), "filas validas")
})
