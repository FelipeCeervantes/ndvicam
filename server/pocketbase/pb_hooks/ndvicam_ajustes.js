// Ajustes de la Pi para la app de administracion (solo superusuarios, ver ndvicam.pb.js).
// Todo se ejecuta con argv armado aqui (nunca una linea del usuario pegada a sh) y cada valor se valida.
// Lo privilegiado usa "sudo -n": funciona igual si PocketBase corre como pi (sudo sin clave) o como root.
const CONFIG = $os.getenv("NDVICAM_CONFIG") || "/home/pi/ndvicam_config.json"
const ALMACEN = $os.getenv("NDVICAM_ALMACEN") || "/home/pi/Desktop/NDVIPhotos/capturas"
// La red del hotspot del iPhone: la Pi depende de ella (y del bloque ssid de dhcpcd), nunca se borra.
const RED_PROTEGIDA = "ITTJ"

const CAMARA_DEFECTO = { ancho: 1280, alto: 960, calidad: 90, pares: 1, cada: 5, rotacion: 0, invertir_filtro: false, espera_filtro: 1.5 }
const RESOLUCIONES = [[640, 480], [1280, 960], [1920, 1440], [2592, 1944]]

const correr = (...argv) => toString($os.cmd(...argv).output()).trim()
// Para comandos que pueden fallar: regresa la salida aunque el codigo no sea 0.
const intentar = (...argv) => toString($os.cmd("sh", "-c", '"$@" 2>&1; exit 0', "sh", ...argv).output()).trim()
const rango = (v, min, max, d) => { const n = Number(v); return isFinite(n) ? Math.min(Math.max(n, min), max) : d }

function leerCamara() {
  try { return Object.assign({}, CAMARA_DEFECTO, JSON.parse(toString($os.readFile(CONFIG)))) } catch (_) { return Object.assign({}, CAMARA_DEFECTO) }
}

// "clave=valor" por linea -> objeto (para leer varios datos del sistema con una sola llamada a sh).
function claves(texto) {
  const o = {}
  for (const l of texto.split("\n")) { const i = l.indexOf("="); if (i > 0) o[l.slice(0, i)] = l.slice(i + 1).trim() }
  return o
}

function redes() {
  // list_networks: "id\tssid\tbssid\tflags"; la actual trae [CURRENT].
  return intentar("wpa_cli", "-i", "wlan0", "list_networks").split("\n").slice(1)
    .map((l) => l.split("\t")).filter((c) => /^\d+$/.test(c[0]))
    .map((c) => ({ id: +c[0], ssid: c[1] || "", actual: /CURRENT/.test(c[3] || ""), protegida: c[1] === RED_PROTEGIDA }))
}

const SSID = /^[^"\\\u0000-\u001f]{1,32}$/
const CLAVE = /^[^"\\\u0000-\u001f]{8,63}$/

module.exports = {
  RESOLUCIONES, RED_PROTEGIDA, leerCamara, claves,

  leer: () => {
    const s = claves(intentar("sh", "-c", [
      'echo "nombre=$(hostname)"', 'echo "ip=$(hostname -I)"', 'echo "red=$(iwgetid -r)"',
      'echo "rssi=$(wpa_cli -i wlan0 signal_poll | sed -n s/^RSSI=//p)"',
      'echo "temp=$(vcgencmd measure_temp | cut -d= -f2)"', 'echo "camara=$(vcgencmd get_camera)"',
      'echo "disco=$(df -h / | awk \'NR==2{print $3" de "$2" ("$5")"}\')"',
      'echo "memoria=$(free -m | awk \'NR==2{print $3" MB de "$2" MB"}\')"',
      'echo "encendida=$(uptime -p)"', 'echo "zona=$(timedatectl show -p Timezone --value 2>/dev/null || cat /etc/timezone)"',
      'echo "hora=$(date "+%d/%m/%Y %H:%M:%S")"',
    ].join("; ")))
    return { camara: leerCamara(), sistema: s, redes: redes(), resoluciones: RESOLUCIONES }
  },

  guardarCamara: (b) => {
    const res = RESOLUCIONES.find((r) => r[0] === +b.ancho && r[1] === +b.alto) || [CAMARA_DEFECTO.ancho, CAMARA_DEFECTO.alto]
    const c = {
      ancho: res[0], alto: res[1],
      calidad: Math.round(rango(b.calidad, 10, 100, 90)),
      pares: Math.round(rango(b.pares, 1, 50, 1)),
      cada: rango(b.cada, 0, 3600, 5),
      rotacion: [0, 90, 180, 270].includes(+b.rotacion) ? +b.rotacion : 0,
      invertir_filtro: b.invertir_filtro === true,
      espera_filtro: rango(b.espera_filtro, 0.3, 5, 1.5),
    }
    $os.writeFile(CONFIG, JSON.stringify(c, null, 2), 0o644)
    return c
  },

  zona: (zona) => {
    if (!/^[A-Za-z_]+(\/[A-Za-z_\-]+){0,2}$/.test(zona || "") || !correr("timedatectl", "list-timezones").split("\n").includes(zona))
      return { error: "Zona horaria no valida" }
    const r = intentar("sudo", "-n", "timedatectl", "set-timezone", zona)
    return r ? { error: r } : { ok: true }
  },

  nombre: (nombre) => {
    if (!/^[a-z0-9]([a-z0-9-]{0,28}[a-z0-9])?$/.test(nombre || "")) return { error: "Usa minusculas, numeros y guiones (max. 30)" }
    const r = intentar("sudo", "-n", "hostnamectl", "set-hostname", nombre)
    if (r) return { error: r }
    // Sin esto sudo tarda y avisa "unable to resolve host" con el nombre nuevo.
    intentar("sudo", "-n", "sed", "-i", `s/^127\\.0\\.1\\.1.*/127.0.1.1\t${nombre}/`, "/etc/hosts")
    return { ok: true }
  },

  escanear: () => {
    const salida = intentar("sh", "-c", "wpa_cli -i wlan0 scan >/dev/null; sleep 4; wpa_cli -i wlan0 scan_results")
    const vistas = {}
    for (const l of salida.split("\n").slice(1)) {
      const c = l.split("\t")  // bssid  frecuencia  senal  flags  ssid
      if (c.length < 5 || !c[4] || c[4].startsWith("\\x00")) continue
      const senal = +c[2]
      if (!vistas[c[4]] || vistas[c[4]].senal < senal) vistas[c[4]] = { ssid: c[4], senal, segura: /WPA|WEP/.test(c[3]) }
    }
    return Object.values(vistas).sort((a, b) => b.senal - a.senal)
  },

  // Solo agrega (enable_network, no select_network): la Pi sigue en la red actual y usa la nueva cuando la encuentre.
  agregarRed: (ssid, clave) => {
    if (!SSID.test(ssid || "")) return { error: "Nombre de red no valido" }
    if (clave && !CLAVE.test(clave)) return { error: "La contraseña debe tener 8 a 63 caracteres, sin comillas ni \\" }
    if (redes().some((r) => r.ssid === ssid)) return { error: "Esa red ya esta guardada" }
    const id = intentar("wpa_cli", "-i", "wlan0", "add_network")
    if (!/^\d+$/.test(id)) return { error: id || "wpa_cli no respondio" }
    const pasos = [["set_network", id, "ssid", `"${ssid}"`],
      clave ? ["set_network", id, "psk", `"${clave}"`] : ["set_network", id, "key_mgmt", "NONE"],
      ["enable_network", id], ["save_config"]]
    for (const p of pasos) {
      const r = intentar("wpa_cli", "-i", "wlan0", ...p)
      if (r !== "OK") { intentar("wpa_cli", "-i", "wlan0", "remove_network", id); return { error: `wpa_cli ${p[0]}: ${r}` } }
    }
    return { ok: true, id: +id }
  },

  borrarRed: (id) => {
    const red = redes().find((r) => r.id === +id)
    if (!red) return { error: "No existe esa red" }
    if (red.protegida) return { error: `${RED_PROTEGIDA} es la red del hotspot del iPhone, no se puede borrar` }
    if (red.actual) return { error: "La Pi esta conectada a esa red ahorita, no se puede borrar" }
    const r = intentar("sh", "-c", 'wpa_cli -i wlan0 remove_network "$0" && wpa_cli -i wlan0 save_config', String(red.id))
    return /FAIL/.test(r) ? { error: r } : { ok: true }
  },

  // Corre 2 s despues para que la respuesta HTTP alcance a salir antes de reiniciar/apagar.
  sistema: (accion) => {
    const cmd = { reiniciar_pocketbase: "systemctl restart pocketbase", reiniciar: "reboot", apagar: "poweroff" }[accion]
    if (!cmd) return { error: "Accion no valida" }
    $os.cmd("sh", "-c", `nohup sh -c 'sleep 2; sudo -n ${cmd}' >/dev/null 2>&1 &`).run()
    return { ok: true }
  },

  // Borra la copia local de un par (carpeta del almacen), no el registro de PocketBase.
  borrarCarpeta: (carpeta) => {
    if (!/^\d{8}-\d{6}(-\d{3})?$/.test(carpeta || "")) return { error: "Carpeta no valida" }
    $os.removeAll(`${ALMACEN}/${carpeta}`)
    return { ok: true }
  },
}
