# VitaVehicle – Cantabria

Proyecto Godot 4.3 para Android ARM64. Rama de desarrollo independiente: `vitavehicle-7gb-world`.

## Funciones integradas en esta rama
- Pantalla de carga con porcentaje, tiempo transcurrido y estimación restante.
- Punto de inicio en Santander.
- Garaje con ocho vehículos genéricos CC0, gratuitos desde el inicio y sin requisitos.
- Diferencias de conducción por potencia, par, peso, relaciones de cambio, tracción, agarre, batalla, frenos y aerodinámica.
- Gestor de paquetes regionales con manifiesto remoto, descarga a almacenamiento privado, SHA-256 y lectura de teselas JPEG directamente desde ZIP.
- Menú `MUNDO / DESCARGAS` con progreso y tamaño instalado.

## Licencias y atribución
- Ortofotografía PNOA: CNIG/IGN; reconocer su origen y propiedad conforme a CC BY 4.0.
- Datos de carreteras y edificios: OpenStreetMap contributors, ODbL 1.0; mantener atribución legible en el mapa y en los créditos.
- Vehículos iniciales: modelos GLB CC0 1.0 de Mint.

## Estado del mapa
La beta todavía usa el área central del generador. El límite administrativo completo, los ZIP regionales, la publicación de assets de Releases y el manifiesto con tamaños y checksums reales siguen pendientes. El objetivo mínimo de 7 GiB de mapa y el objetivo ampliado de hasta 30 GiB **no están alcanzados ni medidos**.

Consulta `MAP_CONTENT_PLAN.md` y `vehicles/README.md` para el diseño y las especificaciones.
