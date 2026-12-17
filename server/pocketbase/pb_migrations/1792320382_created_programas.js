/// <reference path="../pb_data/types.d.ts" />
// Tomas programadas: cada `cada_min` minutos se toman `pares` pares, separados `cada_seg` segundos.
// Las reglas en null = solo superusuarios (la pagina admin.html).
migrate((app) => {
  const collection = new Collection({
    "type": "base",
    "name": "programas",
    "listRule": null,
    "viewRule": null,
    "createRule": null,
    "updateRule": null,
    "deleteRule": null,
    "fields": [
      { "name": "nombre", "type": "text", "required": true },
      { "name": "cada_min", "type": "number", "required": true, "min": 1, "onlyInt": true },
      { "name": "pares", "type": "number", "min": 1, "max": 50, "onlyInt": true },
      { "name": "cada_seg", "type": "number", "min": 0, "max": 3600 },
      { "name": "sesion", "type": "text" },
      { "name": "parcela", "type": "text" },
      { "name": "activo", "type": "bool" },
      { "name": "ultima_ts", "type": "number", "onlyInt": true },
      { "name": "created", "type": "autodate", "onCreate": true, "onUpdate": false },
      { "name": "updated", "type": "autodate", "onCreate": true, "onUpdate": true }
    ]
  });

  return app.save(collection);
}, (app) => {
  return app.delete(app.findCollectionByNameOrId("programas"));
})
