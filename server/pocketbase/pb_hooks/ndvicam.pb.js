/// <reference path="../pb_data/types.d.ts" />
// Tomar fotos desde admin.html (solo superusuarios) y ejecutar las tomas programadas.

routerAdd("POST", "/api/ndvicam/capturar", (e) => {
  const lib = require(`${__hooks}/ndvicam_lib.js`)
  const cfg = require(`${__hooks}/ndvicam_ajustes.js`).leerCamara()  // lo que no venga en la peticion sale de Ajustes
  const b = e.requestInfo().body
  const pares = Math.round(lib.rango(b.pares, 1, 50, cfg.pares))
  const cada = lib.rango(b.cada, 0, 3600, cfg.cada)
  lib.capturar(b.sesion, b.parcela, pares, cada, b.notas)
  return e.json(200, { "iniciada": true, "pares": pares, "cada": cada })
}, $apis.requireSuperuserAuth())

// --- App de administracion: ajustes de la Pi (ver ndvicam_ajustes.js) ---
// Los handlers no ven variables de este archivo: cada ruta arma su respuesta (400 si trae error).
routerAdd("GET", "/api/ndvicam/ajustes", (e) => {
  return e.json(200, require(`${__hooks}/ndvicam_ajustes.js`).leer())
}, $apis.requireSuperuserAuth())

routerAdd("POST", "/api/ndvicam/ajustes/camara", (e) => {
  return e.json(200, require(`${__hooks}/ndvicam_ajustes.js`).guardarCamara(e.requestInfo().body))
}, $apis.requireSuperuserAuth())

routerAdd("POST", "/api/ndvicam/ajustes/zona", (e) => {
  const r = require(`${__hooks}/ndvicam_ajustes.js`).zona(e.requestInfo().body.zona)
  return e.json(r.error ? 400 : 200, r)
}, $apis.requireSuperuserAuth())

routerAdd("POST", "/api/ndvicam/ajustes/nombre", (e) => {
  const r = require(`${__hooks}/ndvicam_ajustes.js`).nombre(e.requestInfo().body.nombre)
  return e.json(r.error ? 400 : 200, r)
}, $apis.requireSuperuserAuth())

routerAdd("GET", "/api/ndvicam/wifi/escanear", (e) => {
  return e.json(200, { redes: require(`${__hooks}/ndvicam_ajustes.js`).escanear() })
}, $apis.requireSuperuserAuth())

routerAdd("POST", "/api/ndvicam/wifi", (e) => {
  const b = e.requestInfo().body
  const r = require(`${__hooks}/ndvicam_ajustes.js`).agregarRed(b.ssid, b.clave)
  return e.json(r.error ? 400 : 200, r)
}, $apis.requireSuperuserAuth())

routerAdd("DELETE", "/api/ndvicam/wifi/{id}", (e) => {
  const r = require(`${__hooks}/ndvicam_ajustes.js`).borrarRed(e.request.pathValue("id"))
  return e.json(r.error ? 400 : 200, r)
}, $apis.requireSuperuserAuth())

routerAdd("POST", "/api/ndvicam/sistema", (e) => {
  const r = require(`${__hooks}/ndvicam_ajustes.js`).sistema(e.requestInfo().body.accion)
  return e.json(r.error ? 400 : 200, r)
}, $apis.requireSuperuserAuth())

routerAdd("DELETE", "/api/ndvicam/almacen/{carpeta}", (e) => {
  const r = require(`${__hooks}/ndvicam_ajustes.js`).borrarCarpeta(e.request.pathValue("carpeta"))
  return e.json(r.error ? 400 : 200, r)
}, $apis.requireSuperuserAuth())

// Para la app de escritorio/movil: lo mismo que muestran las ventanas 2 y 1 de la Pi.
routerAdd("GET", "/api/ndvicam/almacen", (e) => {
  return e.json(200, require(`${__hooks}/ndvicam_lib.js`).almacen())
}, $apis.requireSuperuserAuth())

routerAdd("GET", "/api/ndvicam/log", (e) => {
  const desde = parseInt(e.request.url.query().get("desde")) || 0
  return e.json(200, require(`${__hooks}/ndvicam_lib.js`).log(desde))
}, $apis.requireSuperuserAuth())

// Comandos de la terminal de la Pi enviados desde las apps (lista cerrada, ver ndvicam_comandos.js).
routerAdd("POST", "/api/ndvicam/comando", (e) => {
  const r = require(`${__hooks}/ndvicam_comandos.js`).ejecutar(e.requestInfo().body.linea)
  return e.json(r.ok ? 200 : 400, r)
}, $apis.requireSuperuserAuth())

routerAdd("GET", "/api/ndvicam/ayuda", (e) => {
  return e.json(200, { lineas: require(`${__hooks}/ndvicam_comandos.js`).AYUDA })
}, $apis.requireSuperuserAuth())

// Cada minuto revisa los programas activos y lanza los que ya les toca.
cronAdd("ndvicam_programas", "* * * * *", () => {
  const lib = require(`${__hooks}/ndvicam_lib.js`)
  const ahora = Math.floor(Date.now() / 1000)
  const programas = $app.findRecordsByFilter("programas", "activo = true", "", 0, 0)
  for (const p of programas) {
    // 5 s de margen para que un programa de 1 minuto no se salte un turno por el desfase del cron
    if (ahora - p.getInt("ultima_ts") < p.getInt("cada_min") * 60 - 5) continue
    lib.capturar(p.getString("sesion") || p.getString("nombre"), p.getString("parcela"),
      Math.round(lib.rango(p.get("pares"), 1, 50, 1)), lib.rango(p.get("cada_seg"), 0, 3600, 5))
    p.set("ultima_ts", ahora)
    $app.save(p)
  }
})
