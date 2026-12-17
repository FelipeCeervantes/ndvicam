/// <reference path="../pb_data/types.d.ts" />
// Cuenta del dispositivo (Raspberry) que usa ndvicam_subir.py para subir capturas.
// Si ya existe (por ejemplo en la base de la PC) no hace nada.
migrate((app) => {
  try {
    app.findAuthRecordByEmail("users", "raspberry@ndvicam.local")
    return
  } catch (_) {}

  const r = new Record(app.findCollectionByNameOrId("users"))
  r.set("email", "raspberry@ndvicam.local")
  r.set("name", "Raspberry NDVICam")
  r.setPassword($os.getenv("NDVICAM_CLAVE_DISPOSITIVO") || "cambiar-esta-clave")
  r.setVerified(true)
  app.save(r)
}, (app) => {
  try {
    app.delete(app.findAuthRecordByEmail("users", "raspberry@ndvicam.local"))
  } catch (_) {}
})
